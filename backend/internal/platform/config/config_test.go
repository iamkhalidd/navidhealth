package config

import (
	"encoding/base64"
	"strings"
	"testing"
	"time"
)

// env returns a lookup with the required settings filled in; m overrides them.
func env(m map[string]string) func(string) string {
	base := map[string]string{
		"DATABASE_URL":     "postgres://x",
		"NAVID_JWT_SECRET": strings.Repeat("s", 32),
		"NAVID_DATA_KEY":   base64.StdEncoding.EncodeToString(make([]byte, 32)),
	}
	for k, v := range m {
		base[k] = v
	}
	return func(k string) string { return base[k] }
}

func TestDefaults(t *testing.T) {
	c, err := load(env(map[string]string{"DATABASE_URL": "postgres://x"}))
	if err != nil {
		t.Fatal(err)
	}
	if c.Env != EnvDev || c.Addr != ":8080" || c.DBMaxConns != 10 ||
		c.ShutdownTimeout != 15*time.Second || !c.MigrateOnStart || c.LogLevel != "info" {
		t.Fatalf("unexpected defaults: %+v", c)
	}
}

func TestReportsEveryProblem(t *testing.T) {
	_, err := load(env(map[string]string{
		"NAVID_ENV":          "staging",
		"NAVID_DB_MAX_CONNS": "0",
		"NAVID_LOG_LEVEL":    "loud",
		"DATABASE_URL":       "",
		"NAVID_JWT_SECRET":   "short",
		"NAVID_DATA_KEY":     "not base64!",
		"NAVID_SMS_PROVIDER": "pigeon",
	}))
	if err == nil {
		t.Fatal("expected an error")
	}
	for _, want := range []string{"NAVID_ENV", "DATABASE_URL", "NAVID_DB_MAX_CONNS", "NAVID_LOG_LEVEL",
		"NAVID_JWT_SECRET", "NAVID_DATA_KEY", "NAVID_SMS_PROVIDER"} {
		if !strings.Contains(err.Error(), want) {
			t.Errorf("error should mention %s: %v", want, err)
		}
	}
}

func TestProdRejectsWildcardCORS(t *testing.T) {
	_, err := load(env(map[string]string{
		"NAVID_ENV":          "prod",
		"DATABASE_URL":       "postgres://x",
		"NAVID_CORS_ORIGINS": "https://navid.ng, *",
	}))
	if err == nil || !strings.Contains(err.Error(), "CORS") {
		t.Fatalf("expected CORS error, got %v", err)
	}
}

func TestCORSList(t *testing.T) {
	c, err := load(env(map[string]string{
		"DATABASE_URL":       "postgres://x",
		"NAVID_CORS_ORIGINS": " https://navid.ng ,,https://app.navid.ng",
	}))
	if err != nil {
		t.Fatal(err)
	}
	if len(c.CORSOrigins) != 2 || c.CORSOrigins[1] != "https://app.navid.ng" {
		t.Fatalf("got %q", c.CORSOrigins)
	}
}

func TestSMSProvider(t *testing.T) {
	c, err := load(env(nil))
	if err != nil || c.SMSProvider != "log" {
		t.Fatalf("default should be log: %v %q", err, c.SMSProvider)
	}
	_, err = load(env(map[string]string{"NAVID_ENV": "prod"}))
	if err == nil || !strings.Contains(err.Error(), "NAVID_SMS_PROVIDER=log") {
		t.Fatalf("prod must not use the log sender, got %v", err)
	}
	_, err = load(env(map[string]string{"NAVID_SMS_PROVIDER": "termii"}))
	if err == nil || !strings.Contains(err.Error(), "NAVID_TERMII_API_KEY") {
		t.Fatalf("termii needs a key, got %v", err)
	}
}

func TestPaymentsProvider(t *testing.T) {
	c, err := load(env(nil))
	if err != nil || c.PaymentsProvider != "fake" || c.PaystackBaseURL != "https://api.paystack.co" {
		t.Fatalf("defaults: %v %+v", err, c)
	}
	prod := map[string]string{"NAVID_ENV": "prod", "NAVID_SMS_PROVIDER": "termii", "NAVID_TERMII_API_KEY": "k"}
	if _, err := load(env(prod)); err == nil || !strings.Contains(err.Error(), "NAVID_PAYMENTS_PROVIDER=fake") {
		t.Fatalf("prod must refuse fake payments: %v", err)
	}
	prod["NAVID_PAYMENTS_PROVIDER"] = "paystack"
	prod["NAVID_PAYSTACK_SECRET_KEY"] = "sk_test_abc"
	if _, err := load(env(prod)); err == nil || !strings.Contains(err.Error(), "live key") {
		t.Fatalf("prod must refuse test keys: %v", err)
	}
	prod["NAVID_PAYSTACK_SECRET_KEY"] = "sk_live_abc"
	prod["NAVID_LIVEKIT_URL"] = "wss://video.navid.ng"
	prod["NAVID_LIVEKIT_API_KEY"] = "APIkey"
	prod["NAVID_LIVEKIT_API_SECRET"] = strings.Repeat("s", 32)
	prod["NAVID_PUSH_PROVIDER"] = "fcm"
	prod["NAVID_FCM_CREDENTIALS"] = "/etc/navid/fcm.json"
	if _, err := load(env(prod)); err == nil || !strings.Contains(err.Error(), "NAVID_STORAGE_DIR") {
		t.Fatalf("prod must ask for a storage folder: %v", err)
	}
	prod["NAVID_STORAGE_DIR"] = "/var/lib/navid/files"
	if _, err := load(env(prod)); err != nil {
		t.Fatal(err)
	}
	if _, err := load(env(map[string]string{"NAVID_PAYMENTS_PROVIDER": "paystack"})); err == nil {
		t.Fatal("paystack without a key should fail")
	}
}

func TestLiveKit(t *testing.T) {
	c, err := load(env(nil))
	if err != nil || c.LiveKitURL != "ws://localhost:7880" || c.LiveKitAPIKey != "devkey" {
		t.Fatalf("dev defaults: %v %+v", err, c)
	}
	prod := map[string]string{"NAVID_ENV": "prod", "NAVID_SMS_PROVIDER": "termii", "NAVID_TERMII_API_KEY": "k",
		"NAVID_PAYMENTS_PROVIDER": "paystack", "NAVID_PAYSTACK_SECRET_KEY": "sk_live_abc",
		"NAVID_LIVEKIT_URL": "ws://insecure", "NAVID_LIVEKIT_API_KEY": "k", "NAVID_LIVEKIT_API_SECRET": "short"}
	_, err = load(env(prod))
	if err == nil || !strings.Contains(err.Error(), "wss://") || !strings.Contains(err.Error(), "32+") {
		t.Fatalf("prod must refuse dev video settings: %v", err)
	}
}

func TestPush(t *testing.T) {
	c, err := load(env(nil))
	if err != nil || c.PushProvider != "log" {
		t.Fatalf("dev default: %v %q", err, c.PushProvider)
	}
	_, err = load(env(map[string]string{"NAVID_ENV": "prod"}))
	if err == nil || !strings.Contains(err.Error(), "NAVID_PUSH_PROVIDER=log") {
		t.Fatalf("prod must refuse log push: %v", err)
	}
	_, err = load(env(map[string]string{"NAVID_PUSH_PROVIDER": "fcm"}))
	if err == nil || !strings.Contains(err.Error(), "NAVID_FCM_CREDENTIALS") {
		t.Fatalf("fcm needs credentials: %v", err)
	}
}

func TestTrustedProxies(t *testing.T) {
	c, err := load(env(map[string]string{"NAVID_TRUSTED_PROXIES": "10.0.0.0/8, 172.16.0.0/12"}))
	if err != nil || len(c.TrustedProxies) != 2 {
		t.Fatalf("got %v, %v", c.TrustedProxies, err)
	}
	for _, bad := range []string{"10.0.0.1", "0.0.0.0/0", "nope"} {
		if _, err := load(env(map[string]string{"NAVID_TRUSTED_PROXIES": bad})); err == nil {
			t.Errorf("%q: want an error", bad)
		}
	}
}

func TestProdTestProviders(t *testing.T) {
	prod := map[string]string{
		"NAVID_ENV":                "prod",
		"NAVID_SMS_PROVIDER":       "log",
		"NAVID_PAYMENTS_PROVIDER":  "fake",
		"NAVID_LIVEKIT_URL":        "wss://video.navid.ng",
		"NAVID_LIVEKIT_API_KEY":    "APIkey",
		"NAVID_LIVEKIT_API_SECRET": strings.Repeat("s", 32),
		"NAVID_PUSH_PROVIDER":      "log",
		"NAVID_STORAGE_DIR":        "/var/lib/navid/files",
	}
	_, err := load(env(prod))
	for _, want := range []string{"NAVID_SMS_PROVIDER=log", "NAVID_PAYMENTS_PROVIDER=fake", "NAVID_PUSH_PROVIDER=log"} {
		if err == nil || !strings.Contains(err.Error(), want) {
			t.Fatalf("prod must refuse %s without NAVID_TEST_PROVIDERS: %v", want, err)
		}
	}
	prod["NAVID_TEST_PROVIDERS"] = "true"
	c, err := load(env(prod))
	if err != nil || !c.TestProviders {
		t.Fatalf("test providers should be allowed when asked for: %v", err)
	}
	// The switch doesn't loosen the live-key rule for real Paystack.
	prod["NAVID_PAYMENTS_PROVIDER"] = "paystack"
	prod["NAVID_PAYSTACK_SECRET_KEY"] = "sk_test_abc"
	if _, err := load(env(prod)); err == nil || !strings.Contains(err.Error(), "live key") {
		t.Fatalf("prod paystack must still need a live key: %v", err)
	}
}
