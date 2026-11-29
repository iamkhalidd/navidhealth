// Package auth signs people in: patients by phone + SMS code, clinicians by
// folio number (or email) + password + a second step (TOTP app or SMS code).
package auth

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"math/big"
	"net/http"
	"net/netip"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/platform/httpx"
)

const (
	otpTTL          = 10 * time.Minute
	otpResendAfter  = 30 * time.Second
	otpPerHour      = 5
	maxCodeAttempts = 5
	challengeTTL    = 5 * time.Minute
	maxBadPasswords = 5
	lockFor         = 15 * time.Minute
)

func e(status int, code, msg string) *httpx.Error { return httpx.NewError(status, code, msg) }

var (
	errResendTooSoon    = e(http.StatusTooManyRequests, "resend_too_soon", "Please wait 30 seconds before asking for another code.")
	errTooManyCodes     = e(http.StatusTooManyRequests, "too_many_codes", "Too many codes asked for. Please try again in an hour.")
	errSMSFailed        = e(http.StatusBadGateway, "sms_failed", "We couldn't send the text message. Please try again.")
	errCodeExpired      = e(http.StatusBadRequest, "code_expired", "That code has expired. Ask for a new one.")
	errTooManyTries     = e(http.StatusTooManyRequests, "too_many_tries", "Too many wrong tries. Ask for a new code.")
	errWrongCode        = e(http.StatusBadRequest, "wrong_code", "That code isn't right. Check it and try again.")
	errUseClinician     = e(http.StatusConflict, "use_clinician_sign_in", "This number belongs to a clinician account. Sign in with your folio number instead.")
	errSuspended        = e(http.StatusForbidden, "account_suspended", "This account is paused. Please contact support.")
	errBadCredentials   = e(http.StatusUnauthorized, "bad_credentials", "That folio number or password isn't right.")
	errLocked           = e(http.StatusTooManyRequests, "account_locked", "Too many wrong tries. Please wait 15 minutes and try again.")
	errNo2FA            = e(http.StatusForbidden, "two_factor_not_set_up", "This account has no phone or authenticator app for the second step. Please contact support.")
	errChallengeExpired = e(http.StatusBadRequest, "challenge_expired", "This sign-in has expired. Please start again.")
	errSessionEnded     = e(http.StatusUnauthorized, "session_ended", "Please sign in again.")
	errTOTPOn           = e(http.StatusConflict, "totp_already_on", "Your authenticator app is already set up.")
	errTOTPNotStarted   = e(http.StatusBadRequest, "totp_not_started", "Start authenticator setup first.")
	errPatientNoTOTP    = e(http.StatusForbidden, "forbidden", "Authenticator apps are for clinician accounts.")
)

// Config is what the service needs besides the database.
type Config struct {
	JWTSecret []byte
	DataKey   []byte // 32 bytes, encrypts TOTP secrets
	SMS       SMSSender
	Now       func() time.Time // nil means time.Now
}

type Service struct {
	db     *pgxpool.Pool
	sms    SMSSender
	seal   *sealer
	tokens tokenSigner
	now    func() time.Time
}

func NewService(db *pgxpool.Pool, cfg Config) (*Service, error) {
	if len(cfg.JWTSecret) < 32 {
		return nil, errors.New("JWT secret must be at least 32 bytes")
	}
	if cfg.SMS == nil {
		return nil, errors.New("an SMS sender is required")
	}
	s, err := newSealer(cfg.DataKey)
	if err != nil {
		return nil, err
	}
	now := cfg.Now
	if now == nil {
		now = time.Now
	}
	utc := func() time.Time { return now().UTC() }
	return &Service{db: db, sms: cfg.SMS, seal: s, tokens: tokenSigner{secret: cfg.JWTSecret, now: utc}, now: utc}, nil
}

// Device describes where a sign-in came from. All fields are optional.
type Device struct {
	Name     string
	Platform string
	IP       netip.Addr
}

type Tokens struct {
	AccessToken      string    `json:"access_token"`
	AccessExpiresAt  time.Time `json:"access_expires_at"`
	RefreshToken     string    `json:"refresh_token"`
	RefreshExpiresAt time.Time `json:"refresh_expires_at"`
}

// ---------- patient: phone + SMS code ----------

type CodeSent struct {
	Phone           string `json:"phone"`
	ExpiresInSec    int    `json:"expires_in"`
	ResendInSeconds int    `json:"resend_in"`
}

// RequestOTP texts a sign-in code to a patient's phone.
func (s *Service) RequestOTP(ctx context.Context, rawPhone string) (*CodeSent, error) {
	phone, err := NormalizePhone(rawPhone)
	if err != nil {
		return nil, err
	}
	return s.sendCode(ctx, phone, "sign_in", func(code string) string {
		return fmt.Sprintf("Your Navid code is %s. It expires in 10 minutes. Never share it with anyone.", code)
	})
}

// sendCode makes a one-time code for phone and texts it. The resend and
// per-hour limits are per phone and purpose.
func (s *Service) sendCode(ctx context.Context, phone, purpose string, text func(code string) string) (*CodeSent, error) {
	now := s.now()
	code, err := newCode()
	if err != nil {
		return nil, err
	}

	var id string
	err = s.tx(ctx, func(tx pgx.Tx) error {
		// One request per phone at a time, so the limits below can't be raced.
		if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`, "otp:"+phone); err != nil {
			return err
		}
		var last *time.Time
		var lastHour int
		err := tx.QueryRow(ctx, `
			SELECT max(created_at), count(*) FILTER (WHERE created_at > $3)
			FROM otp_codes WHERE phone = $1 AND purpose = $2`,
			phone, purpose, now.Add(-time.Hour)).Scan(&last, &lastHour)
		if err != nil {
			return err
		}
		if last != nil && now.Sub(*last) < otpResendAfter {
			return errResendTooSoon
		}
		if lastHour >= otpPerHour {
			return errTooManyCodes
		}
		return tx.QueryRow(ctx, `
			INSERT INTO otp_codes (phone, purpose, code_hash, expires_at, created_at)
			VALUES ($1, $2, $3, $4, $5) RETURNING id`,
			phone, purpose, s.seal.codeHash(phone, purpose, code), now.Add(otpTTL), now).Scan(&id)
	})
	if err != nil {
		return nil, err
	}

	if err := s.sms.Send(ctx, phone, text(code)); err != nil {
		_, _ = s.db.Exec(context.WithoutCancel(ctx), `DELETE FROM otp_codes WHERE id = $1`, id)
		return nil, fmt.Errorf("%w (%v)", errSMSFailed, err)
	}
	return &CodeSent{Phone: phone, ExpiresInSec: int(otpTTL.Seconds()), ResendInSeconds: int(otpResendAfter.Seconds())}, nil
}

// useCode checks and uses up the newest open code for phone and purpose. It
// commits on its own, so wrong tries count even though the request fails.
func (s *Service) useCode(ctx context.Context, phone, purpose, code string) error {
	code = strings.TrimSpace(code)
	now := s.now()
	return s.tx(ctx, func(tx pgx.Tx) error {
		var id, hash string
		var attempts int
		err := tx.QueryRow(ctx, `
			SELECT id, code_hash, attempts FROM otp_codes
			WHERE phone = $1 AND purpose = $2 AND consumed_at IS NULL AND expires_at > $3
			ORDER BY created_at DESC LIMIT 1 FOR UPDATE`, phone, purpose, now).Scan(&id, &hash, &attempts)
		if errors.Is(err, pgx.ErrNoRows) {
			return errCodeExpired
		}
		if err != nil {
			return err
		}
		if attempts >= maxCodeAttempts {
			return errTooManyTries
		}
		ok := s.seal.codeMatches(hash, phone, purpose, code)
		if ok {
			_, err = tx.Exec(ctx, `UPDATE otp_codes SET attempts = attempts + 1, consumed_at = $2 WHERE id = $1`, id, now)
		} else {
			_, err = tx.Exec(ctx, `UPDATE otp_codes SET attempts = attempts + 1 WHERE id = $1`, id)
		}
		if err != nil {
			return err
		}
		if !ok {
			return errCommit{errWrongCode}
		}
		return nil
	})
}

// VerifyOTP checks the code and signs the patient in, creating the account
// the first time. NewUser is true until the patient has entered their name.
func (s *Service) VerifyOTP(ctx context.Context, rawPhone, code string, dev Device) (*Tokens, bool, error) {
	phone, err := NormalizePhone(rawPhone)
	if err != nil {
		return nil, false, err
	}
	now := s.now()
	if err := s.useCode(ctx, phone, "sign_in", code); err != nil {
		return nil, false, err
	}

	// Step 2: find or create the patient and start a session.
	var tokens *Tokens
	var newUser bool
	err = s.tx(ctx, func(tx pgx.Tx) error {
		userID, role, status, err := s.findOrCreatePatient(ctx, tx, phone, now)
		if err != nil {
			return err
		}
		if role != "patient" {
			return errUseClinician
		}
		if blocked(status) {
			return errSuspended
		}
		var name string
		if err := tx.QueryRow(ctx, `SELECT full_name FROM patients WHERE user_id = $1`, userID).Scan(&name); err != nil {
			return err
		}
		newUser = name == ""
		tokens, err = s.createSession(ctx, tx, userID, role, dev, now)
		return err
	})
	if err != nil {
		return nil, false, err
	}
	return tokens, newUser, nil
}

// errCommit wraps an error that should still let the transaction commit,
// such as a wrong code whose attempt must be counted.
type errCommit struct{ err error }

func (c errCommit) Error() string { return c.err.Error() }

// tx runs fn in a transaction. It commits when fn succeeds or returns an
// errCommit, and returns the unwrapped error in that case.
func (s *Service) tx(ctx context.Context, fn func(pgx.Tx) error) error {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(context.WithoutCancel(ctx))
	ferr := fn(tx)
	var ce errCommit
	if ferr != nil && !errors.As(ferr, &ce) {
		return ferr
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}
	if ferr != nil {
		return ce.err
	}
	return nil
}

func (s *Service) findOrCreatePatient(ctx context.Context, tx pgx.Tx, phone string, now time.Time) (id, role, status string, err error) {
	q := `SELECT id, role::text, status::text FROM users WHERE phone = $1 FOR UPDATE`
	err = tx.QueryRow(ctx, q, phone).Scan(&id, &role, &status)
	if err == nil {
		if role == "patient" {
			err = s.ensurePatientRow(ctx, tx, id, now)
		}
		return
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return
	}
	err = tx.QueryRow(ctx, `
		INSERT INTO users (role, phone, created_at, updated_at) VALUES ('patient', $1, $2, $2)
		ON CONFLICT (phone) DO NOTHING RETURNING id`, phone, now).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		// Another request created it a moment ago.
		if err = tx.QueryRow(ctx, q, phone).Scan(&id, &role, &status); err != nil {
			return
		}
		if role == "patient" {
			err = s.ensurePatientRow(ctx, tx, id, now)
		}
		return
	}
	if err != nil {
		return
	}
	return id, "patient", "active", s.ensurePatientRow(ctx, tx, id, now)
}

func (s *Service) ensurePatientRow(ctx context.Context, tx pgx.Tx, userID string, now time.Time) error {
	var exists bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM patients WHERE user_id = $1)`, userID).Scan(&exists); err != nil || exists {
		return err
	}
	for range 10 {
		n, err := rand.Int(rand.Reader, big.NewInt(100_000_000))
		if err != nil {
			return err
		}
		tag, err := tx.Exec(ctx, `
			INSERT INTO patients (user_id, navid_id, full_name, created_at, updated_at)
			VALUES ($1, $2, '', $3, $3) ON CONFLICT (navid_id) DO NOTHING`,
			userID, fmt.Sprintf("NV-%08d", n.Int64()), now)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 1 {
			return nil
		}
	}
	return errors.New("could not pick a free Navid ID")
}

func blocked(status string) bool { return status == "suspended" || status == "deleted" }

// ---------- clinician: password, then TOTP or SMS ----------

type Challenge struct {
	ID        string `json:"challenge_id"`
	Method    string `json:"method"` // totp or sms
	PhoneHint string `json:"phone_hint,omitempty"`
	ExpiresIn int    `json:"expires_in"`
}

// Login checks a clinician's password and starts the second step.
// identifier is a folio number, or an email for staff without one.
func (s *Service) Login(ctx context.Context, identifier, password string) (*Challenge, error) {
	identifier = strings.TrimSpace(identifier)
	if identifier == "" || password == "" {
		_, _ = CheckPassword(dummyHash, password)
		return nil, errBadCredentials
	}
	now := s.now()

	var ch Challenge
	var phone *string
	var smsCode string
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var (
			id, status    string
			hash          *string
			failed        int
			lockedUntil   *time.Time
			totpEnabledAt *time.Time
		)
		var row pgx.Row
		if strings.Contains(identifier, "@") {
			row = tx.QueryRow(ctx, `
				SELECT id, status::text, password_hash, phone, failed_logins, locked_until, totp_enabled_at
				FROM users WHERE email = $1 AND role <> 'patient' FOR UPDATE`, identifier)
		} else {
			row = tx.QueryRow(ctx, `
				SELECT u.id, u.status::text, u.password_hash, u.phone, u.failed_logins, u.locked_until, u.totp_enabled_at
				FROM users u JOIN doctors d ON d.user_id = u.id
				WHERE upper(d.folio_number) = upper($1) FOR UPDATE OF u`, identifier)
		}
		err := row.Scan(&id, &status, &hash, &phone, &failed, &lockedUntil, &totpEnabledAt)
		if errors.Is(err, pgx.ErrNoRows) {
			_, _ = CheckPassword(dummyHash, password)
			return errBadCredentials
		}
		if err != nil {
			return err
		}
		if lockedUntil != nil && now.Before(*lockedUntil) {
			return errLocked
		}
		ok := false
		if hash != nil {
			if ok, err = CheckPassword(*hash, password); err != nil {
				return err
			}
		}
		if !ok {
			failed++
			if failed >= maxBadPasswords {
				_, err = tx.Exec(ctx, `UPDATE users SET failed_logins = 0, locked_until = $2 WHERE id = $1`, id, now.Add(lockFor))
				if err != nil {
					return err
				}
				return errCommit{errLocked}
			}
			if _, err = tx.Exec(ctx, `UPDATE users SET failed_logins = $2 WHERE id = $1`, id, failed); err != nil {
				return err
			}
			return errCommit{errBadCredentials}
		}
		if _, err = tx.Exec(ctx, `UPDATE users SET failed_logins = 0, locked_until = NULL WHERE id = $1`, id); err != nil {
			return err
		}
		if blocked(status) {
			return errCommit{errSuspended}
		}

		var codeHash *string
		switch {
		case totpEnabledAt != nil:
			ch.Method = "totp"
		case phone != nil:
			ch.Method = "sms"
			if smsCode, err = newCode(); err != nil {
				return err
			}
			h := s.seal.codeHash(id, "doctor_2fa", smsCode)
			codeHash = &h
			ch.PhoneHint = phoneHint(*phone)
		default:
			return errCommit{errNo2FA}
		}
		return tx.QueryRow(ctx, `
			INSERT INTO auth_challenges (user_id, method, code_hash, expires_at, created_at)
			VALUES ($1, $2, $3, $4, $5) RETURNING id`,
			id, ch.Method, codeHash, now.Add(challengeTTL), now).Scan(&ch.ID)
	})
	if err != nil {
		return nil, err
	}

	if ch.Method == "sms" {
		msg := fmt.Sprintf("Your Navid sign-in code is %s. It expires in 5 minutes. Never share it with anyone.", smsCode)
		if err := s.sms.Send(ctx, *phone, msg); err != nil {
			_, _ = s.db.Exec(context.WithoutCancel(ctx), `DELETE FROM auth_challenges WHERE id = $1`, ch.ID)
			return nil, fmt.Errorf("%w (%v)", errSMSFailed, err)
		}
	}
	ch.ExpiresIn = int(challengeTTL.Seconds())
	return &ch, nil
}

var uuidRE = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

// VerifySecondStep finishes a clinician sign-in.
func (s *Service) VerifySecondStep(ctx context.Context, challengeID, code string, dev Device) (*Tokens, error) {
	if !uuidRE.MatchString(challengeID) {
		return nil, errChallengeExpired
	}
	code = strings.TrimSpace(code)
	now := s.now()

	var tokens *Tokens
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var (
			userID, method, role, status string
			codeHash                     *string
			attempts                     int
			expiresAt                    time.Time
			consumedAt                   *time.Time
			secretEnc                    []byte
			lastStep                     int64
		)
		err := tx.QueryRow(ctx, `
			SELECT c.user_id, c.method, c.code_hash, c.attempts, c.expires_at, c.consumed_at,
			       u.role::text, u.status::text, u.totp_secret_enc, u.totp_last_step
			FROM auth_challenges c JOIN users u ON u.id = c.user_id
			WHERE c.id = $1 FOR UPDATE`, challengeID).
			Scan(&userID, &method, &codeHash, &attempts, &expiresAt, &consumedAt, &role, &status, &secretEnc, &lastStep)
		if errors.Is(err, pgx.ErrNoRows) {
			return errChallengeExpired
		}
		if err != nil {
			return err
		}
		if consumedAt != nil || !now.Before(expiresAt) {
			return errChallengeExpired
		}
		if attempts >= maxCodeAttempts {
			return errTooManyTries
		}
		if _, err := tx.Exec(ctx, `UPDATE auth_challenges SET attempts = attempts + 1 WHERE id = $1`, challengeID); err != nil {
			return err
		}

		ok := false
		switch method {
		case "totp":
			secret, err := s.seal.open(secretEnc)
			if err != nil {
				return fmt.Errorf("open totp secret: %w", err)
			}
			var step int64
			if step, ok = verifyTOTP(secret, code, now, lastStep); ok {
				if _, err := tx.Exec(ctx, `UPDATE users SET totp_last_step = $2 WHERE id = $1`, userID, step); err != nil {
					return err
				}
			}
		case "sms":
			ok = codeHash != nil && s.seal.codeMatches(*codeHash, userID, "doctor_2fa", code)
		}
		if !ok {
			return errCommit{errWrongCode}
		}
		if _, err := tx.Exec(ctx, `UPDATE auth_challenges SET consumed_at = $2 WHERE id = $1`, challengeID, now); err != nil {
			return err
		}
		if blocked(status) {
			return errCommit{errSuspended}
		}
		tokens, err = s.createSession(ctx, tx, userID, role, dev, now)
		return err
	})
	return tokens, err
}

// ---------- sessions ----------

func (s *Service) createSession(ctx context.Context, tx pgx.Tx, userID, role string, dev Device, now time.Time) (*Tokens, error) {
	refresh, hash, err := newRefreshToken()
	if err != nil {
		return nil, err
	}
	var ip *netip.Addr
	if dev.IP.IsValid() {
		ip = &dev.IP
	}
	refreshExp := now.Add(refreshTTL)
	var sid string
	err = tx.QueryRow(ctx, `
		INSERT INTO sessions (user_id, refresh_token_hash, device_name, platform, ip, last_used_at, expires_at, created_at)
		VALUES ($1, $2, NULLIF($3, ''), NULLIF($4, ''), $5, $6, $7, $6) RETURNING id`,
		userID, hash, clip(dev.Name, 100), clip(dev.Platform, 20), ip, now, refreshExp).Scan(&sid)
	if err != nil {
		return nil, err
	}
	access, accessExp, err := s.tokens.sign(userID, role, sid)
	if err != nil {
		return nil, err
	}
	return &Tokens{AccessToken: access, AccessExpiresAt: accessExp, RefreshToken: refresh, RefreshExpiresAt: refreshExp}, nil
}

func clip(v string, n int) string {
	v = strings.TrimSpace(v)
	if len(v) > n {
		v = v[:n]
	}
	return v
}

// Refresh swaps a refresh token for a new pair. Each refresh token works
// once: if an old one comes back, it was copied, so the session is ended.
func (s *Service) Refresh(ctx context.Context, refreshToken string) (*Tokens, error) {
	if refreshToken == "" {
		return nil, errSessionEnded
	}
	old := hashToken(refreshToken)
	now := s.now()

	var tokens *Tokens
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var (
			sid, userID, role, status string
			current                   bool
			expiresAt                 time.Time
			revokedAt                 *time.Time
		)
		err := tx.QueryRow(ctx, `
			SELECT s.id, s.user_id, s.refresh_token_hash = $1, s.expires_at, s.revoked_at, u.role::text, u.status::text
			FROM sessions s JOIN users u ON u.id = s.user_id
			WHERE s.refresh_token_hash = $1 OR s.previous_token_hash = $1
			FOR UPDATE OF s`, old).Scan(&sid, &userID, &current, &expiresAt, &revokedAt, &role, &status)
		if errors.Is(err, pgx.ErrNoRows) {
			return errSessionEnded
		}
		if err != nil {
			return err
		}
		if revokedAt != nil || !now.Before(expiresAt) {
			return errSessionEnded
		}
		if !current || blocked(status) {
			if _, err := tx.Exec(ctx, `UPDATE sessions SET revoked_at = $2 WHERE id = $1`, sid, now); err != nil {
				return err
			}
			if !current {
				return errCommit{errSessionEnded}
			}
			return errCommit{errSuspended}
		}
		next, nextHash, err := newRefreshToken()
		if err != nil {
			return err
		}
		refreshExp := now.Add(refreshTTL)
		_, err = tx.Exec(ctx, `
			UPDATE sessions SET refresh_token_hash = $2, previous_token_hash = $3, rotated_at = $4,
			       last_used_at = $4, expires_at = $5
			WHERE id = $1`, sid, nextHash, old, now, refreshExp)
		if err != nil {
			return err
		}
		access, accessExp, err := s.tokens.sign(userID, role, sid)
		if err != nil {
			return err
		}
		tokens = &Tokens{AccessToken: access, AccessExpiresAt: accessExp, RefreshToken: next, RefreshExpiresAt: refreshExp}
		return nil
	})
	return tokens, err
}

// Logout ends one session.
func (s *Service) Logout(ctx context.Context, c *Claims) error {
	_, err := s.db.Exec(ctx, `UPDATE sessions SET revoked_at = $3 WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL`,
		c.SessionID, c.UserID(), s.now())
	return err
}

// Authenticate checks an access token and that its session is still open.
func (s *Service) Authenticate(ctx context.Context, token string) (*Claims, error) {
	c, err := s.tokens.parse(token)
	if err != nil {
		return nil, httpx.ErrUnauthorized
	}
	var open bool
	err = s.db.QueryRow(ctx, `
		SELECT s.revoked_at IS NULL AND s.expires_at > $2 AND u.status NOT IN ('suspended', 'deleted')
		FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.id = $1 AND s.user_id = $3`,
		c.SessionID, s.now(), c.UserID()).Scan(&open)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && !open) {
		return nil, httpx.ErrUnauthorized
	}
	if err != nil {
		return nil, err
	}
	return c, nil
}

// ---------- me ----------

type Me struct {
	ID          string         `json:"id"`
	Role        string         `json:"role"`
	Status      string         `json:"status"`
	Phone       *string        `json:"phone"`
	Email       *string        `json:"email"`
	Language    string         `json:"language"`
	TOTPEnabled bool           `json:"totp_enabled"`
	DisplayName *string        `json:"display_name,omitempty"` // staff accounts
	Patient     *PatientInfo   `json:"patient,omitempty"`
	Doctor      *DoctorSummary `json:"doctor,omitempty"`
}

type PatientInfo struct {
	NavidID     string  `json:"navid_id"`
	FullName    string  `json:"full_name"`
	DateOfBirth *string `json:"date_of_birth"`
	Sex         *string `json:"sex"`
	BloodGroup  *string `json:"blood_group"`
}

type DoctorSummary struct {
	FolioNumber string `json:"folio_number"`
	FullName    string `json:"full_name"`
	Title       string `json:"title"`
	Specialty   string `json:"specialty"`
	Status      string `json:"status"`
}

func (s *Service) Me(ctx context.Context, userID string) (*Me, error) {
	var m Me
	err := s.db.QueryRow(ctx, `
		SELECT id, role::text, status::text, phone, email::text, language, totp_enabled_at IS NOT NULL,
		       nullif(display_name, '')
		FROM users WHERE id = $1`, userID).
		Scan(&m.ID, &m.Role, &m.Status, &m.Phone, &m.Email, &m.Language, &m.TOTPEnabled, &m.DisplayName)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, httpx.ErrUnauthorized
	}
	if err != nil {
		return nil, err
	}
	switch m.Role {
	case "patient":
		var p PatientInfo
		err = s.db.QueryRow(ctx, `
			SELECT navid_id, full_name, to_char(date_of_birth, 'YYYY-MM-DD'), sex, blood_group
			FROM patients WHERE user_id = $1`, userID).
			Scan(&p.NavidID, &p.FullName, &p.DateOfBirth, &p.Sex, &p.BloodGroup)
		if err == nil {
			m.Patient = &p
		}
	case "doctor":
		var d DoctorSummary
		err = s.db.QueryRow(ctx, `
			SELECT folio_number, full_name, title, specialty, status::text FROM doctors WHERE user_id = $1`, userID).
			Scan(&d.FolioNumber, &d.FullName, &d.Title, &d.Specialty, &d.Status)
		if err == nil {
			m.Doctor = &d
		}
	}
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	return &m, nil
}

// ---------- authenticator app setup ----------

type TOTPSetup struct {
	Secret     string `json:"secret"`      // base32, for typing in by hand
	OTPAuthURL string `json:"otpauth_url"` // for the QR code
}

// StartTOTP makes a new authenticator secret. It isn't used for sign-in
// until ConfirmTOTP proves the app has it.
func (s *Service) StartTOTP(ctx context.Context, userID string) (*TOTPSetup, error) {
	var out *TOTPSetup
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var role string
		var enabled bool
		var label *string
		err := tx.QueryRow(ctx, `
			SELECT u.role::text, u.totp_enabled_at IS NOT NULL, coalesce(d.folio_number, u.email::text, u.phone)
			FROM users u LEFT JOIN doctors d ON d.user_id = u.id WHERE u.id = $1 FOR UPDATE OF u`, userID).
			Scan(&role, &enabled, &label)
		if err != nil {
			return err
		}
		if role == "patient" {
			return errPatientNoTOTP
		}
		if enabled {
			return errTOTPOn
		}
		secret, err := newTOTPSecret()
		if err != nil {
			return err
		}
		sealed, err := s.seal.seal(secret)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET totp_secret_enc = $2, updated_at = $3 WHERE id = $1`, userID, sealed, s.now()); err != nil {
			return err
		}
		l := "account"
		if label != nil {
			l = *label
		}
		out = &TOTPSetup{Secret: b32.EncodeToString(secret), OTPAuthURL: totpURL(secret, l)}
		return nil
	})
	return out, err
}

// ConfirmTOTP turns the authenticator on once the user enters a code from it.
func (s *Service) ConfirmTOTP(ctx context.Context, userID, code string) error {
	now := s.now()
	return s.tx(ctx, func(tx pgx.Tx) error {
		var enabled bool
		var sealed []byte
		var lastStep int64
		err := tx.QueryRow(ctx, `
			SELECT totp_enabled_at IS NOT NULL, totp_secret_enc, totp_last_step FROM users WHERE id = $1 FOR UPDATE`, userID).
			Scan(&enabled, &sealed, &lastStep)
		if err != nil {
			return err
		}
		if enabled {
			return errTOTPOn
		}
		if sealed == nil {
			return errTOTPNotStarted
		}
		secret, err := s.seal.open(sealed)
		if err != nil {
			return err
		}
		step, ok := verifyTOTP(secret, strings.TrimSpace(code), now, lastStep)
		if !ok {
			return errWrongCode
		}
		_, err = tx.Exec(ctx, `UPDATE users SET totp_enabled_at = $2, totp_last_step = $3, updated_at = $2 WHERE id = $1`, userID, now, step)
		return err
	})
}

// ---------- seeding ----------

type NewDoctor struct {
	Phone       string // optional, needed for SMS second step
	Email       string // optional
	Password    string
	FolioNumber string
	FullName    string
	Specialty   string
	FeeKobo     int64
	Approved    bool
}

// CreateDoctor adds a doctor account. Used by tests and the seed command;
// the real flow comes with doctor applications.
func (s *Service) CreateDoctor(ctx context.Context, d NewDoctor) (string, error) {
	if len(d.Password) < MinPasswordLen {
		return "", fmt.Errorf("password must be at least %d characters", MinPasswordLen)
	}
	hash, err := HashPassword(d.Password)
	if err != nil {
		return "", err
	}
	var phone *string
	if d.Phone != "" {
		p, err := NormalizePhone(d.Phone)
		if err != nil {
			return "", err
		}
		phone = &p
	}
	var email *string
	if d.Email != "" {
		email = &d.Email
	}
	status := "applied"
	var approvedAt *time.Time
	now := s.now()
	if d.Approved {
		status, approvedAt = "approved", &now
	}
	var id string
	err = s.tx(ctx, func(tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `
			INSERT INTO users (role, phone, email, password_hash, created_at, updated_at)
			VALUES ('doctor', $1, $2, $3, $4, $4) RETURNING id`, phone, email, hash, now).Scan(&id); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `
			INSERT INTO doctors (user_id, folio_number, full_name, specialty, fee_kobo, status, approved_at, created_at, updated_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $8)`,
			id, d.FolioNumber, d.FullName, d.Specialty, d.FeeKobo, status, approvedAt, now)
		return err
	})
	return id, err
}
