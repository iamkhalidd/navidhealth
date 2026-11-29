package admin

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"net/http"
	"net/netip"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/navid/backend/internal/auth"
)

// ---------- roles ----------

// What each part of the console needs. A role is a set of these.
const (
	PermOverview      = "overview"
	PermDoctors       = "doctors"
	PermPartners      = "partners"
	PermSupport       = "support"
	PermRefunds       = "refunds"         // see the refund queue
	PermRefundRequest = "refunds.request" // start a refund
	PermRefundDecide  = "refunds.decide"  // approve or reject one
	PermAudit         = "audit"
	PermStaff         = "staff"
	PermPatients      = "patients"      // find patients and manage their accounts
	PermConsults      = "consults"      // see bookings and cancel them
	PermPayments      = "payments"      // see payments and export them
	PermSettings      = "settings"      // pause bookings, fee range
	PermAnnounce      = "announcements" // send news to patients and doctors
)

// Roles, in the order the site lists them.
var Roles = []RoleInfo{
	{ID: "super", Name: "Super admin", About: "Everything, including admins and platform settings."},
	{ID: "medical", Name: "Medical director", About: "Doctors, patients, consults, partners, support, announcements and the access log."},
	{ID: "support", Name: "Support", About: "Support tickets, patient accounts, consults, payments, announcements and starting refunds."},
	{ID: "finance", Name: "Finance", About: "Payments, and refunds: starting, approving and rejecting them."},
}

type RoleInfo struct {
	ID    string `json:"id"`
	Name  string `json:"name"`
	About string `json:"about"`
}

var rolePerms = map[string][]string{
	"super":   {PermOverview, PermDoctors, PermPatients, PermConsults, PermPayments, PermPartners, PermSupport, PermRefunds, PermRefundRequest, PermRefundDecide, PermAudit, PermStaff, PermSettings, PermAnnounce},
	"medical": {PermOverview, PermDoctors, PermPatients, PermConsults, PermPartners, PermSupport, PermAudit, PermAnnounce},
	"support": {PermOverview, PermPatients, PermConsults, PermPayments, PermSupport, PermRefunds, PermRefundRequest, PermAnnounce},
	"finance": {PermOverview, PermPayments, PermRefunds, PermRefundRequest, PermRefundDecide},
}

// Can reports whether an admin role has a permission.
func Can(role, perm string) bool { return slices.Contains(rolePerms[role], perm) }

func roleName(id string) string {
	for _, r := range Roles {
		if r.ID == id {
			return r.Name
		}
	}
	return id
}

func validRole(id string) bool { _, ok := rolePerms[id]; return ok }

var errForbidden = e(http.StatusForbidden, "not_allowed", "Your admin role can't use this. Ask a super admin.")

type roleKey struct{}

func roleFrom(ctx context.Context) string { r, _ := ctx.Value(roleKey{}).(string); return r }

// ---------- my account ----------

type AdminMe struct {
	ID          string         `json:"id"`
	Name        string         `json:"name"`
	Email       string         `json:"email"`
	Phone       string         `json:"phone"` // masked
	Role        string         `json:"role"`
	RoleName    string         `json:"role_name"`
	Permissions []string       `json:"permissions"`
	Sessions    []*StaffDevice `json:"sessions"`
}

type StaffDevice struct {
	ID       string    `json:"id"`
	Device   string    `json:"device"`
	Platform string    `json:"platform"`
	LastUsed time.Time `json:"last_used_at"`
	Current  bool      `json:"current"`
}

func (s *Service) Me(ctx context.Context, adminID, sessionID string) (*AdminMe, error) {
	var m AdminMe
	var phone *string
	err := s.db.QueryRow(ctx, `SELECT id, coalesce(display_name, ''), coalesce(email::text, ''), phone, admin_role
		FROM users WHERE id = $1 AND role = 'admin'`, adminID).Scan(&m.ID, &m.Name, &m.Email, &phone, &m.Role)
	if err != nil {
		return nil, notFound(err)
	}
	m.Phone = maskPhone(phone)
	m.RoleName = roleName(m.Role)
	m.Permissions = rolePerms[m.Role]
	rows, err := s.db.Query(ctx, `SELECT id, coalesce(device_name, ''), coalesce(platform, ''), last_used_at
		FROM sessions WHERE user_id = $1 AND revoked_at IS NULL AND expires_at > $2
		ORDER BY last_used_at DESC LIMIT 20`, adminID, s.now())
	if err != nil {
		return nil, err
	}
	m.Sessions, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (*StaffDevice, error) {
		var d StaffDevice
		err := r.Scan(&d.ID, &d.Device, &d.Platform, &d.LastUsed)
		d.Current = d.ID == sessionID
		return &d, err
	})
	return &m, err
}

type PasswordChange struct {
	Current string `json:"current_password"`
	New     string `json:"new_password"`
}

func checkNewPassword(p string) error {
	switch {
	case len([]rune(p)) < auth.MinPasswordLen:
		return bad("weak_password", "Use at least 10 characters.")
	case len(p) > 200:
		return bad("weak_password", "Use 200 characters or fewer.")
	}
	return nil
}

// ChangePassword sets a new password and signs out every other device.
func (s *Service) ChangePassword(ctx context.Context, adminID, sessionID string, in PasswordChange, ip netip.Addr) error {
	if err := checkNewPassword(in.New); err != nil {
		return err
	}
	return s.tx(ctx, func(tx pgx.Tx) error {
		var hash string
		if err := tx.QueryRow(ctx, `SELECT coalesce(password_hash, '') FROM users WHERE id = $1 FOR UPDATE`, adminID).Scan(&hash); err != nil {
			return notFound(err)
		}
		ok, _ := auth.CheckPassword(hash, in.Current)
		if !ok {
			return bad("wrong_password", "Your current password isn't right.")
		}
		next, err := auth.HashPassword(in.New)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET password_hash = $2 WHERE id = $1`, adminID, next); err != nil {
			return err
		}
		if _, err := s.endSessions(ctx, tx, adminID, sessionID, ""); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, "", "staff", "change", "admin", adminID, ip, "changed own password")
	})
}

// EndSessions signs an admin out of their other devices, or just one when
// only is set. Returns how many ended.
func (s *Service) EndSessions(ctx context.Context, adminID, sessionID, only string, ip netip.Addr) (int64, error) {
	if only != "" && (!isUUID(only) || only == sessionID) {
		return 0, bad("bad_session", "Pick another device. To sign out here, use Sign out.")
	}
	var n int64
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var err error
		if n, err = s.endSessions(ctx, tx, adminID, sessionID, only); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, "", "staff", "change", "admin", adminID, ip, "signed out other devices")
	})
	return n, err
}

// endSessions revokes userID's open sessions except keep (if set), or only
// the one with id only.
func (s *Service) endSessions(ctx context.Context, q querier, userID, keep, only string) (int64, error) {
	sql := `UPDATE sessions SET revoked_at = $2 WHERE user_id = $1 AND revoked_at IS NULL`
	args := []any{userID, s.now()}
	switch {
	case only != "":
		sql += ` AND id = $3`
		args = append(args, only)
	case keep != "":
		sql += ` AND id <> $3`
		args = append(args, keep)
	}
	tag, err := q.Exec(ctx, sql, args...)
	return tag.RowsAffected(), err
}

// ---------- staff ----------

type StaffMember struct {
	ID            string     `json:"id"`
	Name          string     `json:"name"`
	Email         string     `json:"email"`
	Phone         string     `json:"phone"` // masked
	Role          string     `json:"role"`
	RoleName      string     `json:"role_name"`
	Status        string     `json:"status"` // active, invited, invite_expired, disabled
	Authenticator bool       `json:"authenticator"`
	LastActive    *time.Time `json:"last_active_at"`
	InviteExpires *time.Time `json:"invite_expires_at,omitempty"`
	CreatedAt     time.Time  `json:"created_at"`
	You           bool       `json:"you"`
}

const staffSelect = `
	SELECT u.id, coalesce(u.display_name, ''), coalesce(u.email::text, ''), u.phone, u.admin_role, u.status::text,
	       u.totp_enabled_at IS NOT NULL, (SELECT max(last_used_at) FROM sessions WHERE user_id = u.id),
	       (SELECT max(expires_at) FROM admin_invites WHERE user_id = u.id AND used_at IS NULL), u.created_at
	FROM users u WHERE u.role = 'admin'`

func (s *Service) scanStaff(r pgx.Row, me string) (*StaffMember, error) {
	var m StaffMember
	var phone *string
	var status string
	if err := r.Scan(&m.ID, &m.Name, &m.Email, &phone, &m.Role, &status, &m.Authenticator, &m.LastActive, &m.InviteExpires, &m.CreatedAt); err != nil {
		return nil, err
	}
	m.Phone = maskPhone(phone)
	m.RoleName = roleName(m.Role)
	m.You = m.ID == me
	switch status {
	case "pending":
		m.Status = "invited"
		if m.InviteExpires == nil || !m.InviteExpires.After(s.now()) {
			m.Status = "invite_expired"
		}
	case "suspended":
		m.Status = "disabled"
		m.InviteExpires = nil
	default:
		m.Status = "active"
		m.InviteExpires = nil
	}
	return &m, nil
}

func (s *Service) Staff(ctx context.Context, me string) ([]*StaffMember, error) {
	rows, err := s.db.Query(ctx, staffSelect+` AND u.status <> 'deleted' ORDER BY u.status = 'suspended', u.created_at`)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (*StaffMember, error) { return s.scanStaff(r, me) })
}

func (s *Service) member(ctx context.Context, q querier, id, me string) (*StaffMember, error) {
	m, err := s.scanStaff(q.QueryRow(ctx, staffSelect+` AND u.id = $1`, id), me)
	return m, notFound(err)
}

type NewStaff struct {
	Name  string `json:"name"`
	Email string `json:"email"`
	Phone string `json:"phone"`
	Role  string `json:"role"`
}

// Invite is a one-time sign-up link. Token is only ever shown once.
type Invite struct {
	Staff     *StaffMember `json:"staff"`
	Token     string       `json:"token"`
	ExpiresAt time.Time    `json:"expires_at"`
}

const inviteFor = 72 * time.Hour

func newToken() (token, hash string, err error) {
	b := make([]byte, 32)
	if _, err = rand.Read(b); err != nil {
		return "", "", err
	}
	token = base64.RawURLEncoding.EncodeToString(b)
	return token, tokenHash(token), nil
}

func tokenHash(t string) string { h := sha256.Sum256([]byte(t)); return hex.EncodeToString(h[:]) }

// AddStaff makes an invited admin and their sign-up link. They choose a
// password from the link, then sign in with an SMS code and set up an
// authenticator app.
func (s *Service) AddStaff(ctx context.Context, adminID string, in NewStaff, ip netip.Addr) (*Invite, error) {
	name := clean(in.Name, 80)
	email := strings.ToLower(clean(in.Email, 120))
	switch {
	case name == "":
		return nil, bad("name_required", "Add their name.")
	case !strings.Contains(email, "@") || strings.ContainsAny(email, " ,;"):
		return nil, bad("bad_email", "Add a work email like name@navid.ng.")
	case !validRole(in.Role):
		return nil, bad("bad_role", "Pick a role.")
	}
	phone, err := auth.NormalizePhone(in.Phone)
	if err != nil {
		return nil, bad("bad_phone", "Add a Nigerian mobile number. Their first sign-in code goes there.")
	}
	// A password nobody knows, so the account can't be signed in to until
	// the invite is used.
	filler, _, err := newToken()
	if err != nil {
		return nil, err
	}
	hash, err := auth.HashPassword(filler)
	if err != nil {
		return nil, err
	}
	var out Invite
	err = s.tx(ctx, func(tx pgx.Tx) error {
		var id string
		err := tx.QueryRow(ctx, `INSERT INTO users (role, status, email, phone, password_hash, display_name, admin_role)
			VALUES ('admin', 'pending', $1, $2, $3, $4, $5) RETURNING id`, email, phone, hash, name, in.Role).Scan(&id)
		var pe *pgconn.PgError
		if errors.As(err, &pe) && pe.Code == "23505" {
			return conflict("already_used", "That email or phone number already has a Navid account.")
		}
		if err != nil {
			return err
		}
		if out.Token, out.ExpiresAt, err = s.newInvite(ctx, tx, id, adminID); err != nil {
			return err
		}
		if err := logAccess(ctx, tx, adminID, "", "staff", "change", "admin", id, ip, "invited as "+roleName(in.Role)); err != nil {
			return err
		}
		out.Staff, err = s.member(ctx, tx, id, adminID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return &out, nil
}

func (s *Service) newInvite(ctx context.Context, q querier, userID, by string) (string, time.Time, error) {
	token, hash, err := newToken()
	if err != nil {
		return "", time.Time{}, err
	}
	now := s.now()
	if _, err := q.Exec(ctx, `UPDATE admin_invites SET used_at = $2 WHERE user_id = $1 AND used_at IS NULL`, userID, now); err != nil {
		return "", time.Time{}, err
	}
	exp := now.Add(inviteFor)
	_, err = q.Exec(ctx, `INSERT INTO admin_invites (user_id, token_hash, invited_by, created_at, expires_at) VALUES ($1, $2, $3, $4, $5)`,
		userID, hash, by, now, exp)
	return token, exp, err
}

// ResendInvite makes a new link for someone who hasn't joined yet. The old
// link stops working.
func (s *Service) ResendInvite(ctx context.Context, adminID, id string, ip netip.Addr) (*Invite, error) {
	var out Invite
	err := s.staffChange(ctx, adminID, id, func(tx pgx.Tx, m *StaffMember) error {
		if m.Status != "invited" && m.Status != "invite_expired" {
			return conflict("already_joined", "They've already joined.")
		}
		var err error
		if out.Token, out.ExpiresAt, err = s.newInvite(ctx, tx, id, adminID); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, "", "staff", "change", "admin", id, ip, "new invite link")
	})
	if err != nil {
		return nil, err
	}
	out.Staff, err = s.member(ctx, s.db, id, adminID)
	return &out, err
}

// staffChange runs fn on another admin's row, locked. It also locks every
// super admin so two can't remove each other at once.
func (s *Service) staffChange(ctx context.Context, adminID, id string, fn func(pgx.Tx, *StaffMember) error) error {
	if !isUUID(id) {
		return errNotFound
	}
	if id == adminID {
		return conflict("not_yourself", "You can't change your own admin account here. Ask another super admin.")
	}
	return s.tx(ctx, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `SELECT 1 FROM users WHERE role = 'admin' AND (admin_role = 'super' OR id = $1) FOR UPDATE`, id); err != nil {
			return err
		}
		m, err := s.member(ctx, tx, id, adminID)
		if err != nil {
			return err
		}
		return fn(tx, m)
	})
}

// lastSuper stops a change that would leave no active super admin.
func lastSuper(ctx context.Context, q querier, m *StaffMember) error {
	if m.Role != "super" || m.Status != "active" {
		return nil
	}
	var others int
	if err := q.QueryRow(ctx, `SELECT count(*) FROM users WHERE role = 'admin' AND admin_role = 'super'
		AND status = 'active' AND id <> $1`, m.ID).Scan(&others); err != nil {
		return err
	}
	if others == 0 {
		return conflict("last_super", "This is the only super admin. Make someone else a super admin first.")
	}
	return nil
}

// SetRole changes another admin's role.
func (s *Service) SetRole(ctx context.Context, adminID, id, role string, ip netip.Addr) (*StaffMember, error) {
	if !validRole(role) {
		return nil, bad("bad_role", "Pick a role.")
	}
	err := s.staffChange(ctx, adminID, id, func(tx pgx.Tx, m *StaffMember) error {
		if m.Role == role {
			return nil
		}
		if role != "super" {
			if err := lastSuper(ctx, tx, m); err != nil {
				return err
			}
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET admin_role = $2 WHERE id = $1`, id, role); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, "", "staff", "change", "admin", id, ip, roleName(m.Role)+" → "+roleName(role))
	})
	if err != nil {
		return nil, err
	}
	return s.member(ctx, s.db, id, adminID)
}

// Disable stops another admin signing in and ends their sessions. An
// invite nobody used yet is removed instead.
func (s *Service) Disable(ctx context.Context, adminID, id, reason string, ip netip.Addr) (*StaffMember, error) {
	reason = clean(reason, 300)
	removed := false
	err := s.staffChange(ctx, adminID, id, func(tx pgx.Tx, m *StaffMember) error {
		switch m.Status {
		case "disabled":
			return nil
		case "invited", "invite_expired":
			if err := logAccess(ctx, tx, adminID, "", "staff", "change", "admin", id, ip, "cancelled invite for "+m.Email); err != nil {
				return err
			}
			removed = true
			_, err := tx.Exec(ctx, `DELETE FROM users WHERE id = $1 AND status = 'pending'`, id)
			return err
		}
		if reason == "" {
			return bad("reason_required", "Say why, for the access log.")
		}
		if err := lastSuper(ctx, tx, m); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET status = 'suspended' WHERE id = $1`, id); err != nil {
			return err
		}
		if _, err := s.endSessions(ctx, tx, id, "", ""); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, "", "staff", "decision", "admin", id, ip, "disabled: "+reason)
	})
	if err != nil || removed {
		return nil, err
	}
	return s.member(ctx, s.db, id, adminID)
}

// Enable lets a disabled admin sign in again.
func (s *Service) Enable(ctx context.Context, adminID, id string, ip netip.Addr) (*StaffMember, error) {
	err := s.staffChange(ctx, adminID, id, func(tx pgx.Tx, m *StaffMember) error {
		if m.Status != "disabled" {
			return nil
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET status = 'active', failed_logins = 0, locked_until = NULL WHERE id = $1`, id); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, "", "staff", "decision", "admin", id, ip, "enabled")
	})
	if err != nil {
		return nil, err
	}
	return s.member(ctx, s.db, id, adminID)
}

// ResetAuthenticator is for a lost phone: it removes another admin's
// authenticator app and signs them out. Their next sign-in uses an SMS
// code, then asks them to set up the app again.
func (s *Service) ResetAuthenticator(ctx context.Context, adminID, id string, ip netip.Addr) (*StaffMember, error) {
	err := s.staffChange(ctx, adminID, id, func(tx pgx.Tx, m *StaffMember) error {
		if m.Status != "active" && m.Status != "disabled" {
			return conflict("not_joined", "They haven't joined yet.")
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET totp_enabled_at = NULL, totp_secret_enc = NULL, totp_last_step = 0 WHERE id = $1`, id); err != nil {
			return err
		}
		if _, err := s.endSessions(ctx, tx, id, "", ""); err != nil {
			return err
		}
		return logAccess(ctx, tx, adminID, "", "staff", "change", "admin", id, ip, "reset authenticator app")
	})
	if err != nil {
		return nil, err
	}
	return s.member(ctx, s.db, id, adminID)
}

// ---------- joining from an invite (no sign-in) ----------

type InviteInfo struct {
	Name      string    `json:"name"`
	Email     string    `json:"email"`
	RoleName  string    `json:"role_name"`
	ExpiresAt time.Time `json:"expires_at"`
}

var errBadInvite = e(http.StatusGone, "invite_invalid", "This invite link has expired or was already used. Ask a super admin for a new one.")

func (s *Service) findInvite(ctx context.Context, q querier, token string, lock bool) (inviteID, userID string, info InviteInfo, err error) {
	if len(token) < 20 || len(token) > 100 {
		return "", "", info, errBadInvite
	}
	sql := `SELECT i.id, u.id, coalesce(u.display_name, ''), coalesce(u.email::text, ''), u.admin_role, i.expires_at
		FROM admin_invites i JOIN users u ON u.id = i.user_id
		WHERE i.token_hash = $1 AND i.used_at IS NULL AND i.expires_at > $2 AND u.status = 'pending'`
	if lock {
		sql += ` FOR UPDATE OF i, u`
	}
	var role string
	err = q.QueryRow(ctx, sql, tokenHash(token), s.now()).Scan(&inviteID, &userID, &info.Name, &info.Email, &role, &info.ExpiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		err = errBadInvite
	}
	info.RoleName = roleName(role)
	return
}

func (s *Service) CheckInvite(ctx context.Context, token string) (*InviteInfo, error) {
	_, _, info, err := s.findInvite(ctx, s.db, token, false)
	if err != nil {
		return nil, err
	}
	return &info, nil
}

// AcceptInvite sets the new admin's password and opens the account.
func (s *Service) AcceptInvite(ctx context.Context, token, password string, ip netip.Addr) (*InviteInfo, error) {
	if err := checkNewPassword(password); err != nil {
		return nil, err
	}
	hash, err := auth.HashPassword(password)
	if err != nil {
		return nil, err
	}
	var info InviteInfo
	err = s.tx(ctx, func(tx pgx.Tx) error {
		inviteID, userID, i, err := s.findInvite(ctx, tx, token, true)
		if err != nil {
			return err
		}
		info = i
		if _, err := tx.Exec(ctx, `UPDATE admin_invites SET used_at = $2 WHERE id = $1`, inviteID, s.now()); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE users SET password_hash = $2, status = 'active' WHERE id = $1`, userID, hash); err != nil {
			return err
		}
		return logAccess(ctx, tx, userID, "", "staff", "change", "admin", userID, ip, "joined from invite")
	})
	if err != nil {
		return nil, err
	}
	return &info, nil
}
