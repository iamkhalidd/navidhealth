package payments

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"
)

// Gateway is the payment provider. Paystack in production; Fake in dev and tests.
type Gateway interface {
	// Initialize opens a Paystack sheet for card or bank transfer.
	Initialize(ctx context.Context, in InitRequest) (*Checkout, error)
	// ChargeUSSD asks the bank for a code the patient dials.
	ChargeUSSD(ctx context.Context, in InitRequest, bankType string) (string, error)
	// Verify asks for a transaction's current state.
	Verify(ctx context.Context, reference string) (*Txn, error)
	// Refund sends money back and returns the provider's refund id.
	Refund(ctx context.Context, reference string, amountKobo int64) (string, error)
	// CheckSignature says whether a webhook body really came from the provider.
	CheckSignature(body []byte, signature string) bool
}

type InitRequest struct {
	Reference   string
	Email       string
	AmountKobo  int64
	Channel     string // card or bank_transfer
	CallbackURL string
	ConsultID   string
}

type Checkout struct {
	AccessCode       string
	AuthorizationURL string
}

// Txn is a transaction as the provider reports it.
type Txn struct {
	ID         string
	Reference  string
	Status     string // success, failed, abandoned, pending, ongoing, pay_offline...
	AmountKobo int64
	Currency   string
	FeesKobo   int64
	Channel    string
	CardType   string
	Last4      string
	Bank       string
	PaidAt     *time.Time
}

// ---------- Paystack ----------

type Paystack struct {
	SecretKey string
	BaseURL   string // https://api.paystack.co
	Client    *http.Client
}

func NewPaystack(secret, baseURL string) *Paystack {
	return &Paystack{SecretKey: secret, BaseURL: strings.TrimRight(baseURL, "/"), Client: &http.Client{Timeout: 20 * time.Second}}
}

// ErrProvider means Paystack refused or couldn't be reached.
type ErrProvider struct{ Msg string }

func (e *ErrProvider) Error() string { return "paystack: " + e.Msg }

func (p *Paystack) call(ctx context.Context, method, path string, body any, out any) error {
	var rd *bytes.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			return err
		}
		rd = bytes.NewReader(b)
	} else {
		rd = bytes.NewReader(nil)
	}
	req, err := http.NewRequestWithContext(ctx, method, p.BaseURL+path, rd)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+p.SecretKey)
	req.Header.Set("Content-Type", "application/json")
	resp, err := p.Client.Do(req)
	if err != nil {
		return &ErrProvider{Msg: err.Error()}
	}
	defer resp.Body.Close()
	var env struct {
		Status  bool            `json:"status"`
		Message string          `json:"message"`
		Data    json.RawMessage `json:"data"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&env); err != nil {
		return &ErrProvider{Msg: fmt.Sprintf("bad reply (HTTP %d)", resp.StatusCode)}
	}
	if !env.Status || resp.StatusCode >= 300 {
		return &ErrProvider{Msg: fmt.Sprintf("%s (HTTP %d)", env.Message, resp.StatusCode)}
	}
	if out != nil {
		return json.Unmarshal(env.Data, out)
	}
	return nil
}

func (p *Paystack) Initialize(ctx context.Context, in InitRequest) (*Checkout, error) {
	body := map[string]any{
		"email": in.Email, "amount": in.AmountKobo, "currency": "NGN", "reference": in.Reference,
		"channels": []string{in.Channel}, "metadata": map[string]string{"consult_id": in.ConsultID},
	}
	if in.CallbackURL != "" {
		body["callback_url"] = in.CallbackURL
	}
	var out struct {
		AccessCode       string `json:"access_code"`
		AuthorizationURL string `json:"authorization_url"`
	}
	if err := p.call(ctx, http.MethodPost, "/transaction/initialize", body, &out); err != nil {
		return nil, err
	}
	return &Checkout{AccessCode: out.AccessCode, AuthorizationURL: out.AuthorizationURL}, nil
}

func (p *Paystack) ChargeUSSD(ctx context.Context, in InitRequest, bankType string) (string, error) {
	var out struct {
		Status   string `json:"status"`
		USSDCode string `json:"ussd_code"`
	}
	err := p.call(ctx, http.MethodPost, "/charge", map[string]any{
		"email": in.Email, "amount": in.AmountKobo, "reference": in.Reference,
		"ussd":     map[string]string{"type": bankType},
		"metadata": map[string]string{"consult_id": in.ConsultID},
	}, &out)
	if err != nil {
		return "", err
	}
	if out.USSDCode == "" {
		return "", &ErrProvider{Msg: "no USSD code in reply (status " + out.Status + ")"}
	}
	return out.USSDCode, nil
}

// paystackTxn is the transaction shape in verify replies and charge webhooks.
type paystackTxn struct {
	ID            json.Number `json:"id"`
	Reference     string      `json:"reference"`
	Status        string      `json:"status"`
	Amount        json.Number `json:"amount"`
	Currency      string      `json:"currency"`
	Fees          json.Number `json:"fees"`
	Channel       string      `json:"channel"`
	PaidAt        *time.Time  `json:"paid_at"`
	Authorization struct {
		CardType string `json:"card_type"`
		Last4    string `json:"last4"`
		Bank     string `json:"bank"`
	} `json:"authorization"`
}

func (t paystackTxn) txn() *Txn {
	amt, _ := t.Amount.Int64()
	fees, _ := t.Fees.Int64()
	return &Txn{
		ID: t.ID.String(), Reference: t.Reference, Status: t.Status, AmountKobo: amt, Currency: t.Currency,
		FeesKobo: fees, Channel: t.Channel, CardType: t.Authorization.CardType, Last4: t.Authorization.Last4,
		Bank: t.Authorization.Bank, PaidAt: t.PaidAt,
	}
}

func (p *Paystack) Verify(ctx context.Context, reference string) (*Txn, error) {
	var out paystackTxn
	if err := p.call(ctx, http.MethodGet, "/transaction/verify/"+url.PathEscape(reference), nil, &out); err != nil {
		return nil, err
	}
	return out.txn(), nil
}

func (p *Paystack) Refund(ctx context.Context, reference string, amountKobo int64) (string, error) {
	var out struct {
		ID json.Number `json:"id"`
	}
	if err := p.call(ctx, http.MethodPost, "/refund", map[string]any{"transaction": reference, "amount": amountKobo}, &out); err != nil {
		return "", err
	}
	if out.ID == "" {
		return "", &ErrProvider{Msg: "no refund id in reply"}
	}
	return out.ID.String(), nil
}

// CheckSignature: Paystack signs the raw body with HMAC-SHA512 of the secret key.
func (p *Paystack) CheckSignature(body []byte, signature string) bool {
	return signatureOK(p.SecretKey, body, signature)
}

func signatureOK(secret string, body []byte, signature string) bool {
	if secret == "" || signature == "" {
		return false
	}
	want, err := hex.DecodeString(signature)
	if err != nil {
		return false
	}
	m := hmac.New(sha512.New, []byte(secret))
	m.Write(body)
	return hmac.Equal(m.Sum(nil), want)
}

// Sign makes a webhook signature, for tests and the fake gateway.
func Sign(secret string, body []byte) string {
	m := hmac.New(sha512.New, []byte(secret))
	m.Write(body)
	return hex.EncodeToString(m.Sum(nil))
}

// ---------- Fake (dev and tests only) ----------

// Fake pretends to be Paystack: every payment succeeds the first time its
// status is checked. Config refuses it in prod.
type Fake struct {
	Secret string // for webhook signatures

	mu      sync.Mutex
	amounts map[string]int64
	refunds []FakeRefund
	Fail    bool // make every call fail, to test outages
	Pending bool // keep payments pending when verified
}

type FakeRefund struct {
	Reference  string
	AmountKobo int64
}

func NewFake(secret string) *Fake { return &Fake{Secret: secret, amounts: map[string]int64{}} }

var errFakeDown = &ErrProvider{Msg: "fake provider is down"}

func (f *Fake) Initialize(_ context.Context, in InitRequest) (*Checkout, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.Fail {
		return nil, errFakeDown
	}
	f.amounts[in.Reference] = in.AmountKobo
	return &Checkout{AccessCode: "fake_" + in.Reference}, nil
}

func (f *Fake) ChargeUSSD(_ context.Context, in InitRequest, bankType string) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.Fail {
		return "", errFakeDown
	}
	f.amounts[in.Reference] = in.AmountKobo
	return fmt.Sprintf("*%s*000*%04d#", bankType, len(f.amounts)%10000), nil
}

func (f *Fake) Verify(_ context.Context, reference string) (*Txn, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.Fail {
		return nil, errFakeDown
	}
	amt, ok := f.amounts[reference]
	if !ok {
		return nil, &ErrProvider{Msg: "transaction not found"}
	}
	if f.Pending {
		return &Txn{Reference: reference, Status: "ongoing", AmountKobo: amt, Currency: "NGN"}, nil
	}
	now := time.Now().UTC()
	return &Txn{ID: "fake-" + reference, Reference: reference, Status: "success", AmountKobo: amt, Currency: "NGN",
		Channel: "card", CardType: "visa ", Last4: "4081", PaidAt: &now}, nil
}

func (f *Fake) Refund(_ context.Context, reference string, amountKobo int64) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.Fail {
		return "", errFakeDown
	}
	f.refunds = append(f.refunds, FakeRefund{reference, amountKobo})
	return fmt.Sprintf("fake-refund-%d", len(f.refunds)), nil
}

func (f *Fake) Refunds() []FakeRefund {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]FakeRefund(nil), f.refunds...)
}

func (f *Fake) CheckSignature(body []byte, signature string) bool {
	return signatureOK(f.Secret, body, signature)
}
