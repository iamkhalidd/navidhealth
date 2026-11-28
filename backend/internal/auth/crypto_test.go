package auth

import (
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

func TestNormalizePhone(t *testing.T) {
	ok := map[string]string{
		"08035550142":        "+2348035550142",
		"0803 555 0142":      "+2348035550142",
		"+234 803-555-0142":  "+2348035550142",
		"2348035550142":      "+2348035550142",
		"8035550142":         "+2348035550142",
		"(0)703 555 0142":    "+2347035550142",
		"  09035550142  ":    "+2349035550142",
		"+234 (803) 5550142": "+2348035550142",
	}
	for in, want := range ok {
		got, err := NormalizePhone(in)
		if err != nil || got != want {
			t.Errorf("%q: got %q, %v; want %q", in, got, err, want)
		}
	}
	for _, in := range []string{"", "0803555014", "080355501420", "06035550142", "+1 415 555 0100",
		"0803555O142", "0803+5550142", "+44 7700 900123"} {
		if got, err := NormalizePhone(in); err == nil {
			t.Errorf("%q: want error, got %q", in, got)
		}
	}
}

func TestTOTPVectors(t *testing.T) {
	// RFC 6238 appendix B, SHA1, last 6 digits.
	secret := []byte("12345678901234567890")
	for unix, want := range map[int64]string{59: "287082", 1111111109: "081804", 1234567890: "005924", 2000000000: "279037"} {
		if got := totpCode(secret, unix/30); got != want {
			t.Errorf("t=%d: got %s want %s", unix, got, want)
		}
	}
}

func TestVerifyTOTP(t *testing.T) {
	secret := []byte("12345678901234567890")
	now := time.Unix(1111111109, 0)
	step := now.Unix() / 30
	code := totpCode(secret, step)

	got, ok := verifyTOTP(secret, code, now, 0)
	if !ok || got != step {
		t.Fatalf("current code should pass: %v %d", ok, got)
	}
	if _, ok := verifyTOTP(secret, code, now, step); ok {
		t.Fatal("same step used twice should fail")
	}
	if _, ok := verifyTOTP(secret, totpCode(secret, step-1), now, 0); !ok {
		t.Fatal("previous step should pass (clock drift)")
	}
	if _, ok := verifyTOTP(secret, totpCode(secret, step-2), now, 0); ok {
		t.Fatal("two steps back should fail")
	}
	if _, ok := verifyTOTP(secret, "12345", now, 0); ok {
		t.Fatal("short code should fail")
	}
	u := totpURL(secret, "MDCN/12345")
	if !strings.HasPrefix(u, "otpauth://totp/Navid:MDCN%2F12345?") || !strings.Contains(u, "issuer=Navid") {
		t.Fatalf("bad url %s", u)
	}
}

func TestPassword(t *testing.T) {
	h, err := HashPassword("correct horse battery")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(h, "$argon2id$v=19$m=19456,t=2,p=1$") {
		t.Fatalf("unexpected hash format %s", h)
	}
	if ok, err := CheckPassword(h, "correct horse battery"); !ok || err != nil {
		t.Fatalf("right password: %v %v", ok, err)
	}
	if ok, _ := CheckPassword(h, "correct horse batterY"); ok {
		t.Fatal("wrong password passed")
	}
	h2, _ := HashPassword("correct horse battery")
	if h == h2 {
		t.Fatal("salt not random")
	}
	if _, err := CheckPassword("$2a$10$bcrypt", "x"); err == nil {
		t.Fatal("unknown format should error")
	}
}

func TestTokens(t *testing.T) {
	now := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)
	clock := func() time.Time { return now }
	ts := tokenSigner{secret: []byte(strings.Repeat("k", 32)), now: clock}

	tok, exp, err := ts.sign("u1", "doctor", "s1")
	if err != nil || !exp.Equal(now.Add(accessTTL)) {
		t.Fatal(err, exp)
	}
	c, err := ts.parse(tok)
	if err != nil || c.UserID() != "u1" || c.Role != "doctor" || c.SessionID != "s1" {
		t.Fatalf("parse: %v %+v", err, c)
	}

	// Tampered payload.
	parts := strings.Split(tok, ".")
	bad := parts[0] + "." + parts[1] + "x." + parts[2]
	if _, err := ts.parse(bad); err == nil {
		t.Fatal("tampered token passed")
	}
	// Other key.
	other := tokenSigner{secret: []byte(strings.Repeat("z", 32)), now: clock}
	if _, err := other.parse(tok); err == nil {
		t.Fatal("token from another key passed")
	}
	// alg=none.
	none, _ := jwt.NewWithClaims(jwt.SigningMethodNone, Claims{Role: "admin", SessionID: "s",
		RegisteredClaims: jwt.RegisteredClaims{Subject: "u", Issuer: issuer, ExpiresAt: jwt.NewNumericDate(now.Add(time.Hour))}}).
		SignedString(jwt.UnsafeAllowNoneSignatureType)
	if _, err := ts.parse(none); err == nil {
		t.Fatal("alg none passed")
	}
	// Expired.
	later := tokenSigner{secret: ts.secret, now: func() time.Time { return now.Add(accessTTL + time.Second) }}
	if _, err := later.parse(tok); err == nil {
		t.Fatal("expired token passed")
	}

	r1, h1, _ := newRefreshToken()
	r2, _, _ := newRefreshToken()
	if r1 == r2 || hashToken(r1) != h1 || len(h1) != 64 {
		t.Fatal("refresh tokens")
	}
}

func TestSealer(t *testing.T) {
	s, err := newSealer(make([]byte, 32))
	if err != nil {
		t.Fatal(err)
	}
	sealed, _ := s.seal([]byte("secret"))
	sealed2, _ := s.seal([]byte("secret"))
	if string(sealed) == string(sealed2) {
		t.Fatal("nonce not random")
	}
	if got, err := s.open(sealed); err != nil || string(got) != "secret" {
		t.Fatal(err, got)
	}
	sealed[len(sealed)-1] ^= 1
	if _, err := s.open(sealed); err == nil {
		t.Fatal("tampered value opened")
	}
	if _, err := newSealer(make([]byte, 16)); err == nil {
		t.Fatal("short key accepted")
	}

	h := s.codeHash("+2348035550142", "sign_in", "123456")
	if !s.codeMatches(h, "+2348035550142", "sign_in", "123456") ||
		s.codeMatches(h, "+2348035550143", "sign_in", "123456") ||
		s.codeMatches(h, "+2348035550142", "doctor_2fa", "123456") ||
		s.codeMatches(h, "+2348035550142", "sign_in", "123457") {
		t.Fatal("code hash must bind phone, purpose and code")
	}
	for range 50 {
		c, _ := newCode()
		if len(c) != 6 || strings.Trim(c, "0123456789") != "" {
			t.Fatalf("bad code %q", c)
		}
	}
}
