package auth

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/platform/database"
	"github.com/navid/backend/internal/platform/httpx"
)

// These tests need a real Postgres: set TEST_DATABASE_URL. They use random
// phone numbers and folio numbers, so they can run against a shared database.

type fakeSMS struct {
	mu   sync.Mutex
	last map[string]string
	fail bool
}

func (f *fakeSMS) Send(_ context.Context, phone, text string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.fail {
		return errors.New("provider down")
	}
	f.last[phone] = text
	return nil
}

var sixDigits = regexp.MustCompile(`\b\d{6}\b`)

func (f *fakeSMS) code(t *testing.T, phone string) string {
	t.Helper()
	f.mu.Lock()
	defer f.mu.Unlock()
	c := sixDigits.FindString(f.last[phone])
	if c == "" {
		t.Fatalf("no code sent to %s", phone)
	}
	return c
}

type clock struct {
	mu sync.Mutex
	t  time.Time
}

func (c *clock) now() time.Time { c.mu.Lock(); defer c.mu.Unlock(); return c.t }
func (c *clock) add(d time.Duration) {
	c.mu.Lock()
	c.t = c.t.Add(d)
	c.mu.Unlock()
}

var (
	poolOnce sync.Once
	pool     *pgxpool.Pool
	poolErr  error
)

func setup(t *testing.T) (*Service, *fakeSMS, *clock) {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	poolOnce.Do(func() {
		pool, poolErr = database.Open(context.Background(), url, 10)
		if poolErr == nil {
			_, poolErr = database.Migrate(pool)
		}
	})
	if poolErr != nil {
		t.Fatal(poolErr)
	}
	sms := &fakeSMS{last: map[string]string{}}
	clk := &clock{t: time.Now().UTC()}
	s, err := NewService(pool, Config{
		JWTSecret: []byte(strings.Repeat("j", 32)),
		DataKey:   make([]byte, 32),
		SMS:       sms,
		Now:       clk.now,
	})
	if err != nil {
		t.Fatal(err)
	}
	return s, sms, clk
}

func digits(n int) string {
	var b strings.Builder
	for range n {
		d, _ := rand.Int(rand.Reader, big.NewInt(10))
		b.WriteByte(byte('0' + d.Int64()))
	}
	return b.String()
}

func randomPhone() string { return "+23480" + digits(8) }

func wantCode(t *testing.T, err error, code string) {
	t.Helper()
	var he *httpx.Error
	if !errors.As(err, &he) || he.Code != code {
		t.Fatalf("want error %q, got %v", code, err)
	}
}

func signInPatient(t *testing.T, s *Service, sms *fakeSMS, phone string) (*Tokens, bool) {
	t.Helper()
	ctx := context.Background()
	if _, err := s.RequestOTP(ctx, phone); err != nil {
		t.Fatal(err)
	}
	tok, newUser, err := s.VerifyOTP(ctx, phone, sms.code(t, phone), Device{Name: "Test phone", Platform: "android"})
	if err != nil {
		t.Fatal(err)
	}
	return tok, newUser
}

func TestPatientSignIn(t *testing.T) {
	s, sms, clk := setup(t)
	ctx := context.Background()
	phone := randomPhone()

	// Local format in, normalized out.
	sent, err := s.RequestOTP(ctx, "0"+phone[4:])
	if err != nil || sent.Phone != phone {
		t.Fatal(err, sent)
	}
	tok, newUser, err := s.VerifyOTP(ctx, phone, sms.code(t, phone), Device{})
	if err != nil || !newUser {
		t.Fatalf("first sign-in: %v new=%v", err, newUser)
	}
	c, err := s.Authenticate(ctx, tok.AccessToken)
	if err != nil || c.Role != "patient" {
		t.Fatal(err)
	}
	me, err := s.Me(ctx, c.UserID())
	if err != nil || me.Patient == nil || !strings.HasPrefix(me.Patient.NavidID, "NV-") || *me.Phone != phone {
		t.Fatalf("me: %v %+v", err, me)
	}

	// The code can't be used again.
	_, _, err = s.VerifyOTP(ctx, phone, sms.code(t, phone), Device{})
	wantCode(t, err, "code_expired")

	// Returning patient with a name is no longer new, and keeps the same account.
	if _, err := pool.Exec(ctx, `UPDATE patients SET full_name = 'Amaka Obi' WHERE user_id = $1`, c.UserID()); err != nil {
		t.Fatal(err)
	}
	clk.add(31 * time.Second)
	tok2, newUser := signInPatient(t, s, sms, phone)
	c2, _ := s.Authenticate(ctx, tok2.AccessToken)
	if newUser || c2.UserID() != c.UserID() || c2.SessionID == c.SessionID {
		t.Fatalf("returning sign-in: new=%v", newUser)
	}
}

func TestOTPLimits(t *testing.T) {
	s, sms, clk := setup(t)
	ctx := context.Background()
	phone := randomPhone()

	if _, err := s.RequestOTP(ctx, phone); err != nil {
		t.Fatal(err)
	}
	_, err := s.RequestOTP(ctx, phone)
	wantCode(t, err, "resend_too_soon")

	right := sms.code(t, phone)
	wrong := fmt.Sprintf("%06d", (atoi(right)+1)%1_000_000)
	for range maxCodeAttempts {
		_, _, err := s.VerifyOTP(ctx, phone, wrong, Device{})
		wantCode(t, err, "wrong_code")
	}
	_, _, err = s.VerifyOTP(ctx, phone, right, Device{})
	wantCode(t, err, "too_many_tries")

	// A new code expires after 10 minutes.
	clk.add(31 * time.Second)
	if _, err := s.RequestOTP(ctx, phone); err != nil {
		t.Fatal(err)
	}
	clk.add(otpTTL + time.Second)
	_, _, err = s.VerifyOTP(ctx, phone, sms.code(t, phone), Device{})
	wantCode(t, err, "code_expired")

	// At most 5 codes an hour: 2 so far, 3 more allowed.
	for range 3 {
		clk.add(31 * time.Second)
		if _, err := s.RequestOTP(ctx, phone); err != nil {
			t.Fatal(err)
		}
	}
	clk.add(31 * time.Second)
	_, err = s.RequestOTP(ctx, phone)
	wantCode(t, err, "too_many_codes")

	clk.add(time.Hour)
	if _, err := s.RequestOTP(ctx, phone); err != nil {
		t.Fatalf("limit should reset after an hour: %v", err)
	}

	_, err = s.RequestOTP(ctx, "12345")
	wantCode(t, err, "bad_phone")
}

func atoi(s string) int {
	n := 0
	for _, r := range s {
		n = n*10 + int(r-'0')
	}
	return n
}

func TestSMSFailureDoesNotCount(t *testing.T) {
	s, sms, _ := setup(t)
	ctx := context.Background()
	phone := randomPhone()
	sms.fail = true
	_, err := s.RequestOTP(ctx, phone)
	wantCode(t, err, "sms_failed")
	sms.fail = false
	if _, err := s.RequestOTP(ctx, phone); err != nil {
		t.Fatalf("retry after failed send should be allowed: %v", err)
	}
}

func TestRefreshRotationAndReuse(t *testing.T) {
	s, sms, clk := setup(t)
	ctx := context.Background()
	tok, _ := signInPatient(t, s, sms, randomPhone())

	clk.add(time.Minute)
	next, err := s.Refresh(ctx, tok.RefreshToken)
	if err != nil || next.RefreshToken == tok.RefreshToken {
		t.Fatal(err)
	}
	if _, err := s.Authenticate(ctx, next.AccessToken); err != nil {
		t.Fatal(err)
	}

	// The old token coming back means it was copied: end the session.
	_, err = s.Refresh(ctx, tok.RefreshToken)
	wantCode(t, err, "session_ended")
	_, err = s.Refresh(ctx, next.RefreshToken)
	wantCode(t, err, "session_ended")
	_, err = s.Authenticate(ctx, next.AccessToken)
	wantCode(t, err, "unauthorized")

	_, err = s.Refresh(ctx, "made-up")
	wantCode(t, err, "session_ended")
}

func TestRefreshExpiry(t *testing.T) {
	s, sms, clk := setup(t)
	tok, _ := signInPatient(t, s, sms, randomPhone())
	clk.add(refreshTTL + time.Second)
	_, err := s.Refresh(context.Background(), tok.RefreshToken)
	wantCode(t, err, "session_ended")
}

func TestLogoutEndsAccessToken(t *testing.T) {
	s, sms, _ := setup(t)
	ctx := context.Background()
	tok, _ := signInPatient(t, s, sms, randomPhone())
	c, err := s.Authenticate(ctx, tok.AccessToken)
	if err != nil {
		t.Fatal(err)
	}
	if err := s.Logout(ctx, c); err != nil {
		t.Fatal(err)
	}
	_, err = s.Authenticate(ctx, tok.AccessToken)
	wantCode(t, err, "unauthorized")
	_, err = s.Refresh(ctx, tok.RefreshToken)
	wantCode(t, err, "session_ended")
}

const doctorPassword = "a-long-test-password"

func newDoctor(t *testing.T, s *Service, phone string) (id, folio string) {
	t.Helper()
	folio = "MDCN/" + digits(6)
	id, err := s.CreateDoctor(context.Background(), NewDoctor{
		Phone: phone, Password: doctorPassword, FolioNumber: folio,
		FullName: "Tunde Bakare", Specialty: "General practice", FeeKobo: 1_500_000, Approved: true,
	})
	if err != nil {
		t.Fatal(err)
	}
	return id, folio
}

func TestDoctorSMSSecondStep(t *testing.T) {
	s, sms, _ := setup(t)
	ctx := context.Background()
	phone := randomPhone()
	id, folio := newDoctor(t, s, phone)

	ch, err := s.Login(ctx, strings.ToLower(folio), doctorPassword)
	if err != nil || ch.Method != "sms" || ch.PhoneHint != "•••• "+phone[len(phone)-4:] {
		t.Fatalf("login: %v %+v", err, ch)
	}
	right := sms.code(t, phone)
	wrong := fmt.Sprintf("%06d", (atoi(right)+1)%1_000_000)
	_, err = s.VerifySecondStep(ctx, ch.ID, wrong, Device{})
	wantCode(t, err, "wrong_code")
	tok, err := s.VerifySecondStep(ctx, ch.ID, right, Device{Platform: "ios"})
	if err != nil {
		t.Fatal(err)
	}
	c, err := s.Authenticate(ctx, tok.AccessToken)
	if err != nil || c.Role != "doctor" || c.UserID() != id {
		t.Fatal(err)
	}
	me, _ := s.Me(ctx, id)
	if me.Doctor == nil || me.Doctor.FolioNumber != folio || me.Doctor.Status != "approved" {
		t.Fatalf("me: %+v", me)
	}

	_, err = s.VerifySecondStep(ctx, ch.ID, right, Device{})
	wantCode(t, err, "challenge_expired")
	_, err = s.VerifySecondStep(ctx, "not-a-uuid", right, Device{})
	wantCode(t, err, "challenge_expired")

	// A doctor's phone can't be used on the patient sign-in.
	if _, err := s.RequestOTP(ctx, phone); err != nil {
		t.Fatal(err)
	}
	_, _, err = s.VerifyOTP(ctx, phone, sms.code(t, phone), Device{})
	wantCode(t, err, "use_clinician_sign_in")
}

func TestDoctorLockout(t *testing.T) {
	s, _, clk := setup(t)
	ctx := context.Background()
	_, folio := newDoctor(t, s, randomPhone())

	for range maxBadPasswords - 1 {
		_, err := s.Login(ctx, folio, "wrong-password")
		wantCode(t, err, "bad_credentials")
	}
	_, err := s.Login(ctx, folio, "wrong-password")
	wantCode(t, err, "account_locked")
	_, err = s.Login(ctx, folio, doctorPassword)
	wantCode(t, err, "account_locked")

	clk.add(lockFor + time.Second)
	if _, err := s.Login(ctx, folio, doctorPassword); err != nil {
		t.Fatalf("should unlock after 15 minutes: %v", err)
	}

	_, err = s.Login(ctx, "MDCN/none", doctorPassword)
	wantCode(t, err, "bad_credentials")
	_, err = s.Login(ctx, "", "")
	wantCode(t, err, "bad_credentials")
}

func TestChallengeExpires(t *testing.T) {
	s, sms, clk := setup(t)
	ctx := context.Background()
	phone := randomPhone()
	_, folio := newDoctor(t, s, phone)
	ch, err := s.Login(ctx, folio, doctorPassword)
	if err != nil {
		t.Fatal(err)
	}
	clk.add(challengeTTL + time.Second)
	_, err = s.VerifySecondStep(ctx, ch.ID, sms.code(t, phone), Device{})
	wantCode(t, err, "challenge_expired")
}

func TestTOTPSetupAndLogin(t *testing.T) {
	s, _, clk := setup(t)
	ctx := context.Background()
	id, folio := newDoctor(t, s, randomPhone())

	setupOut, err := s.StartTOTP(ctx, id)
	if err != nil || !strings.Contains(setupOut.OTPAuthURL, "MDCN%2F") {
		t.Fatal(err, setupOut)
	}
	secret, err := b32.DecodeString(setupOut.Secret)
	if err != nil {
		t.Fatal(err)
	}
	codeNow := func() string { return totpCode(secret, clk.now().Unix()/totpPeriod) }

	wantCode(t, s.ConfirmTOTP(ctx, id, "000000"+"x"), "wrong_code")
	if err := s.ConfirmTOTP(ctx, id, codeNow()); err != nil {
		t.Fatal(err)
	}
	_, err = s.StartTOTP(ctx, id)
	wantCode(t, err, "totp_already_on")

	// Sign-in now asks for the app, not SMS.
	ch, err := s.Login(ctx, folio, doctorPassword)
	if err != nil || ch.Method != "totp" {
		t.Fatalf("%v %+v", err, ch)
	}
	// The code used to confirm can't be used again.
	_, err = s.VerifySecondStep(ctx, ch.ID, codeNow(), Device{})
	wantCode(t, err, "wrong_code")
	clk.add(totpPeriod * time.Second)
	if _, err := s.VerifySecondStep(ctx, ch.ID, codeNow(), Device{}); err != nil {
		t.Fatal(err)
	}
	me, _ := s.Me(ctx, id)
	if !me.TOTPEnabled {
		t.Fatal("me should show totp on")
	}
}

func TestPatientCannotSetUpTOTP(t *testing.T) {
	s, sms, _ := setup(t)
	ctx := context.Background()
	tok, _ := signInPatient(t, s, sms, randomPhone())
	c, _ := s.Authenticate(ctx, tok.AccessToken)
	_, err := s.StartTOTP(ctx, c.UserID())
	wantCode(t, err, "forbidden")
	wantCode(t, s.ConfirmTOTP(ctx, c.UserID(), "123456"), "totp_not_started")
}

func TestHTTPFlow(t *testing.T) {
	s, sms, _ := setup(t)
	r := chi.NewRouter()
	s.Routes(r, func(h http.Handler) http.Handler { return h })

	call := func(method, path, token string, body any) (*httptest.ResponseRecorder, map[string]any) {
		t.Helper()
		var buf bytes.Buffer
		if body != nil {
			_ = json.NewEncoder(&buf).Encode(body)
		}
		req := httptest.NewRequest(method, path, &buf)
		req.RemoteAddr = "102.89.1.7:5555"
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		rec := httptest.NewRecorder()
		r.ServeHTTP(rec, req)
		var out map[string]any
		_ = json.Unmarshal(rec.Body.Bytes(), &out)
		return rec, out
	}

	phone := randomPhone()
	if rec, _ := call("POST", "/auth/otp", "", map[string]string{"phone": phone}); rec.Code != 200 {
		t.Fatalf("otp: %d %s", rec.Code, rec.Body)
	}
	rec, out := call("POST", "/auth/otp/verify", "", map[string]string{"phone": phone, "code": sms.code(t, phone), "platform": "android"})
	if rec.Code != 200 || out["new_user"] != true || out["access_token"] == nil {
		t.Fatalf("verify: %d %s", rec.Code, rec.Body)
	}
	access := out["access_token"].(string)

	rec, out = call("GET", "/me", access, nil)
	if rec.Code != 200 || out["role"] != "patient" {
		t.Fatalf("me: %d %s", rec.Code, rec.Body)
	}
	var ip string
	_ = pool.QueryRow(context.Background(), `SELECT host(ip) FROM sessions WHERE user_id = $1`, out["id"]).Scan(&ip)
	if ip != "102.89.1.7" {
		t.Fatalf("session ip %q", ip)
	}

	if rec, _ := call("GET", "/me", "", nil); rec.Code != 401 {
		t.Fatalf("no token: %d", rec.Code)
	}
	if rec, _ := call("GET", "/me", access+"x", nil); rec.Code != 401 {
		t.Fatalf("bad token: %d", rec.Code)
	}
	if rec, _ := call("POST", "/me/totp", access, nil); rec.Code != 403 {
		t.Fatalf("patient totp: %d", rec.Code)
	}
	if rec, _ := call("POST", "/auth/logout", access, nil); rec.Code != 204 {
		t.Fatalf("logout: %d", rec.Code)
	}
	if rec, _ := call("GET", "/me", access, nil); rec.Code != 401 {
		t.Fatalf("after logout: %d", rec.Code)
	}

	rec, out = call("POST", "/auth/otp", "", map[string]string{"phone": phone, "extra": "x"})
	if rec.Code != 400 || out["error"].(map[string]any)["code"] != "bad_request" {
		t.Fatalf("unknown field: %d %s", rec.Code, rec.Body)
	}
	rec, out = call("POST", "/auth/login", "", map[string]string{"identifier": "MDCN/none", "password": "nope"})
	if rec.Code != 401 || out["error"].(map[string]any)["message"] != "That folio number or password isn't right." {
		t.Fatalf("bad login: %d %s", rec.Code, rec.Body)
	}
}
