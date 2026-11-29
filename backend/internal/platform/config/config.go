// Package config reads settings from environment variables and checks them
// once at start-up, so a bad deploy fails fast instead of at the first request.
package config

import (
	"encoding/base64"
	"errors"
	"fmt"
	"net/netip"
	"os"
	"strconv"
	"strings"
	"time"
)

type Env string

const (
	EnvDev  Env = "dev"
	EnvTest Env = "test"
	EnvProd Env = "prod"
)

type Config struct {
	Env             Env
	Addr            string // e.g. ":8080"
	DatabaseURL     string
	DBMaxConns      int32
	MigrateOnStart  bool
	ShutdownTimeout time.Duration
	LogLevel        string // debug, info, warn, error
	CORSOrigins     []string
	// Proxies (e.g. Traefik) allowed to tell us the client IP via X-Forwarded-For.
	TrustedProxies []netip.Prefix

	JWTSecret []byte // signs access tokens; at least 32 bytes
	DataKey   []byte // 32 bytes, base64 in the env; encrypts secrets at rest

	// TestProviders lets prod run with the log SMS sender, the fake payment
	// gateway and log push, for a pre-launch server. Sign-in codes land in the
	// logs and every payment succeeds, so it must be off once real people use it.
	TestProviders bool

	SMSProvider   string // "log" (dev/test, or prod with TestProviders) or "termii"
	TermiiAPIKey  string
	TermiiSender  string
	TermiiBaseURL string

	PaymentsProvider  string // "fake" (dev/test, or prod with TestProviders) or "paystack"
	PaystackSecretKey string
	PaystackBaseURL   string
	PaystackCallback  string // optional web return URL
	PayerEmailDomain  string // for patients with no email

	LiveKitURL       string // what apps connect to, e.g. wss://video.navid.ng
	LiveKitAPIKey    string
	LiveKitAPISecret string

	PushProvider   string // "log" (dev/test, or prod with TestProviders) or "fcm"
	FCMCredentials string // path to the Firebase service-account JSON file

	StorageDir string // where encrypted files (record copies) are kept
}

// Load reads the config from the environment.
func Load() (Config, error) {
	return load(os.Getenv)
}

func load(get func(string) string) (Config, error) {
	var errs []error
	c := Config{
		Env:            Env(or(get("NAVID_ENV"), "dev")),
		Addr:           or(get("NAVID_ADDR"), ":8080"),
		DatabaseURL:    get("DATABASE_URL"),
		LogLevel:       or(get("NAVID_LOG_LEVEL"), "info"),
		MigrateOnStart: get("NAVID_MIGRATE_ON_START") != "false",
	}

	switch c.Env {
	case EnvDev, EnvTest, EnvProd:
	default:
		errs = append(errs, fmt.Errorf("NAVID_ENV must be dev, test or prod, got %q", c.Env))
	}

	if c.DatabaseURL == "" {
		errs = append(errs, errors.New("DATABASE_URL is required"))
	}

	n, err := strconv.Atoi(or(get("NAVID_DB_MAX_CONNS"), "10"))
	if err != nil || n < 1 {
		errs = append(errs, errors.New("NAVID_DB_MAX_CONNS must be a positive number"))
	}
	c.DBMaxConns = int32(n)

	c.ShutdownTimeout, err = time.ParseDuration(or(get("NAVID_SHUTDOWN_TIMEOUT"), "15s"))
	if err != nil {
		errs = append(errs, errors.New("NAVID_SHUTDOWN_TIMEOUT must be a duration like 15s"))
	}

	switch c.LogLevel {
	case "debug", "info", "warn", "error":
	default:
		errs = append(errs, fmt.Errorf("NAVID_LOG_LEVEL must be debug, info, warn or error, got %q", c.LogLevel))
	}

	for _, o := range strings.Split(get("NAVID_CORS_ORIGINS"), ",") {
		if o = strings.TrimSpace(o); o != "" {
			c.CORSOrigins = append(c.CORSOrigins, o)
		}
	}
	if c.Env == EnvProd {
		for _, o := range c.CORSOrigins {
			if o == "*" {
				errs = append(errs, errors.New("NAVID_CORS_ORIGINS can't be * in prod"))
			}
		}
	}

	for _, s := range strings.Split(get("NAVID_TRUSTED_PROXIES"), ",") {
		if s = strings.TrimSpace(s); s == "" {
			continue
		}
		p, err := netip.ParsePrefix(s)
		if err != nil {
			errs = append(errs, fmt.Errorf("NAVID_TRUSTED_PROXIES must be CIDR ranges like 10.0.0.0/8, got %q", s))
			continue
		}
		if p.Bits() == 0 {
			errs = append(errs, fmt.Errorf("NAVID_TRUSTED_PROXIES can't trust every address (%s)", s))
			continue
		}
		c.TrustedProxies = append(c.TrustedProxies, p.Masked())
	}

	c.JWTSecret = []byte(get("NAVID_JWT_SECRET"))
	if len(c.JWTSecret) < 32 {
		errs = append(errs, errors.New("NAVID_JWT_SECRET is required and must be at least 32 characters"))
	}
	key, err := base64.StdEncoding.DecodeString(get("NAVID_DATA_KEY"))
	if err != nil || len(key) != 32 {
		errs = append(errs, errors.New("NAVID_DATA_KEY must be 32 random bytes in base64 (openssl rand -base64 32)"))
	}
	c.DataKey = key

	c.TestProviders = get("NAVID_TEST_PROVIDERS") == "true"
	strict := c.Env == EnvProd && !c.TestProviders // prod refuses stand-in providers

	c.SMSProvider = or(get("NAVID_SMS_PROVIDER"), "log")
	c.TermiiAPIKey = get("NAVID_TERMII_API_KEY")
	c.TermiiSender = or(get("NAVID_TERMII_SENDER_ID"), "Navid")
	c.TermiiBaseURL = or(get("NAVID_TERMII_BASE_URL"), "https://v3.api.termii.com")
	switch c.SMSProvider {
	case "log":
		if strict {
			errs = append(errs, errors.New("NAVID_SMS_PROVIDER=log only works outside prod (or with NAVID_TEST_PROVIDERS=true); use termii"))
		}
	case "termii":
		if c.TermiiAPIKey == "" {
			errs = append(errs, errors.New("NAVID_TERMII_API_KEY is required when NAVID_SMS_PROVIDER=termii"))
		}
	default:
		errs = append(errs, fmt.Errorf("NAVID_SMS_PROVIDER must be log or termii, got %q", c.SMSProvider))
	}

	c.PaymentsProvider = or(get("NAVID_PAYMENTS_PROVIDER"), "fake")
	c.PaystackSecretKey = get("NAVID_PAYSTACK_SECRET_KEY")
	c.PaystackBaseURL = or(get("NAVID_PAYSTACK_BASE_URL"), "https://api.paystack.co")
	c.PaystackCallback = get("NAVID_PAYSTACK_CALLBACK_URL")
	c.PayerEmailDomain = or(get("NAVID_PAYER_EMAIL_DOMAIN"), "payers.navid.ng")
	switch c.PaymentsProvider {
	case "fake":
		if strict {
			errs = append(errs, errors.New("NAVID_PAYMENTS_PROVIDER=fake only works outside prod (or with NAVID_TEST_PROVIDERS=true); use paystack"))
		}
	case "paystack":
		if !strings.HasPrefix(c.PaystackSecretKey, "sk_") {
			errs = append(errs, errors.New("NAVID_PAYSTACK_SECRET_KEY must be a Paystack secret key (sk_...) when NAVID_PAYMENTS_PROVIDER=paystack"))
		} else if c.Env == EnvProd && !strings.HasPrefix(c.PaystackSecretKey, "sk_live_") {
			errs = append(errs, errors.New("NAVID_PAYSTACK_SECRET_KEY must be a live key (sk_live_...) in prod"))
		}
	default:
		errs = append(errs, fmt.Errorf("NAVID_PAYMENTS_PROVIDER must be fake or paystack, got %q", c.PaymentsProvider))
	}

	c.LiveKitURL = get("NAVID_LIVEKIT_URL")
	c.LiveKitAPIKey = get("NAVID_LIVEKIT_API_KEY")
	c.LiveKitAPISecret = get("NAVID_LIVEKIT_API_SECRET")
	if c.Env == EnvProd {
		if !strings.HasPrefix(c.LiveKitURL, "wss://") {
			errs = append(errs, errors.New("NAVID_LIVEKIT_URL must be a wss:// URL in prod"))
		}
		if c.LiveKitAPIKey == "" || len(c.LiveKitAPISecret) < 32 {
			errs = append(errs, errors.New("NAVID_LIVEKIT_API_KEY and NAVID_LIVEKIT_API_SECRET (32+ chars) are needed in prod"))
		}
	} else {
		// Matches `livekit-server --dev`.
		c.LiveKitURL = or(c.LiveKitURL, "ws://localhost:7880")
		c.LiveKitAPIKey = or(c.LiveKitAPIKey, "devkey")
		c.LiveKitAPISecret = or(c.LiveKitAPISecret, "secret")
	}

	c.PushProvider = or(get("NAVID_PUSH_PROVIDER"), "log")
	c.FCMCredentials = get("NAVID_FCM_CREDENTIALS")
	switch c.PushProvider {
	case "log":
		if strict {
			errs = append(errs, errors.New("NAVID_PUSH_PROVIDER=log only works outside prod (or with NAVID_TEST_PROVIDERS=true); use fcm"))
		}
	case "fcm":
		if c.FCMCredentials == "" {
			errs = append(errs, errors.New("NAVID_FCM_CREDENTIALS (path to the service-account JSON) is required when NAVID_PUSH_PROVIDER=fcm"))
		}
	default:
		errs = append(errs, fmt.Errorf("NAVID_PUSH_PROVIDER must be log or fcm, got %q", c.PushProvider))
	}

	c.StorageDir = get("NAVID_STORAGE_DIR")
	if c.StorageDir == "" {
		if c.Env == EnvProd {
			errs = append(errs, errors.New("NAVID_STORAGE_DIR is required in prod (a persistent, backed-up disk)"))
		}
		c.StorageDir = "data/files"
	}

	return c, errors.Join(errs...)
}

func or(v, fallback string) string {
	if v == "" {
		return fallback
	}
	return v
}
