package payments

import "testing"

func TestSplit(t *testing.T) {
	c, s, v := split(1_550_000)
	if c != 1_500_000 || s != 50_000 || v != 3_488 {
		t.Fatalf("split: %d %d %d", c, s, v)
	}
}

func TestNaira(t *testing.T) {
	for kobo, want := range map[int64]string{1_550_000: "₦15,500", 50: "₦0.50", 123_456_789: "₦1,234,567.89"} {
		if got := naira(kobo); got != want {
			t.Errorf("naira(%d) = %s, want %s", kobo, got, want)
		}
	}
}

func TestPaidWith(t *testing.T) {
	cases := map[string]*Txn{
		"Visa •••• 4081": {Channel: "card", CardType: "visa ", Last4: "4081"},
		"Bank transfer":  {Channel: "bank_transfer"},
		"USSD · GTBank":  {Channel: "ussd", Bank: "GTBank"},
	}
	for want, txn := range cases {
		if got := paidWith(txn); got != want {
			t.Errorf("paidWith = %q, want %q", got, want)
		}
	}
}

func TestSignature(t *testing.T) {
	body := []byte(`{"event":"charge.success"}`)
	sig := Sign("sk_test_x", body)
	if !signatureOK("sk_test_x", body, sig) || signatureOK("sk_test_y", body, sig) || signatureOK("sk_test_x", []byte("{}"), sig) {
		t.Fatal("signature check wrong")
	}
	if len(newReference()) != 14 {
		t.Fatal("reference length")
	}
}
