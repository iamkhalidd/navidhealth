package admin

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/navid/backend/internal/auth"
)

func TestRoles(t *testing.T) {
	cases := []struct {
		role, perm string
		ok         bool
	}{
		{"super", PermStaff, true},
		{"medical", PermDoctors, true},
		{"medical", PermRefundDecide, false},
		{"support", PermSupport, true},
		{"support", PermRefundRequest, true},
		{"support", PermRefundDecide, false},
		{"support", PermDoctors, false},
		{"finance", PermRefundDecide, true},
		{"finance", PermSupport, false},
		{"finance", PermStaff, false},
		{"", PermOverview, false},
		{"nobody", PermOverview, false},
	}
	for _, c := range cases {
		if Can(c.role, c.perm) != c.ok {
			t.Errorf("Can(%q, %q) = %v", c.role, c.perm, !c.ok)
		}
	}
	for _, r := range Roles {
		if !Can(r.ID, PermOverview) {
			t.Errorf("%s can't see the overview", r.ID)
		}
	}

	// need() blocks a role without the permission.
	h := need(PermStaff)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusTeapot) }))
	for role, want := range map[string]int{"super": http.StatusTeapot, "finance": http.StatusForbidden} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest("GET", "/admin/staff", nil)
		h.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), roleKey{}, role)))
		if w.Code != want {
			t.Errorf("%s: got %d, want %d", role, w.Code, want)
		}
	}
}

func newSession(t *testing.T, userID string) string {
	t.Helper()
	return one[string](t, `INSERT INTO sessions (user_id, refresh_token_hash, expires_at, last_used_at)
		VALUES ($1, $2, now() + interval '30 days', now()) RETURNING id`, userID, "test-"+digits(20))
}

func openSessions(t *testing.T, userID string) int {
	t.Helper()
	return one[int](t, `SELECT count(*)::int FROM sessions WHERE user_id = $1 AND revoked_at IS NULL`, userID)
}

func TestStaffInviteAndJoin(t *testing.T) {
	s, c := setup(t)
	ctx := context.Background()
	boss := newAdmin(t, "Boss", true)

	phone := "080" + digits(8)
	email := "new" + digits(8) + "@test.navid"
	_, err := s.AddStaff(ctx, boss, NewStaff{Name: "Ada", Email: email, Phone: phone, Role: "boss"}, ip)
	wantCode(t, err, "bad_role")
	_, err = s.AddStaff(ctx, boss, NewStaff{Name: "Ada", Email: email, Phone: "123", Role: "support"}, ip)
	wantCode(t, err, "bad_phone")

	inv, err := s.AddStaff(ctx, boss, NewStaff{Name: "Ada", Email: email, Phone: phone, Role: "support"}, ip)
	if err != nil {
		t.Fatal(err)
	}
	if inv.Staff.Status != "invited" || inv.Staff.RoleName != "Support" || inv.Token == "" {
		t.Fatalf("invite: %+v", inv.Staff)
	}
	_, err = s.AddStaff(ctx, boss, NewStaff{Name: "Ada again", Email: email, Phone: "080" + digits(8), Role: "support"}, ip)
	wantCode(t, err, "already_used")

	// The invited admin can't sign in to the console yet.
	if _, err := s.hasTOTP(ctx, inv.Staff.ID); err == nil {
		t.Fatal("invited admin passed the console check")
	}

	info, err := s.CheckInvite(ctx, inv.Token)
	if err != nil || info.Email != email || info.RoleName != "Support" {
		t.Fatalf("check: %+v %v", info, err)
	}
	_, err = s.AcceptInvite(ctx, inv.Token, "short", ip)
	wantCode(t, err, "weak_password")

	// A new link replaces the old one.
	again, err := s.ResendInvite(ctx, boss, inv.Staff.ID, ip)
	if err != nil {
		t.Fatal(err)
	}
	_, err = s.CheckInvite(ctx, inv.Token)
	wantCode(t, err, "invite_invalid")

	if _, err := s.AcceptInvite(ctx, again.Token, "a long enough password", ip); err != nil {
		t.Fatal(err)
	}
	_, err = s.AcceptInvite(ctx, again.Token, "a long enough password", ip)
	wantCode(t, err, "invite_invalid")
	hash := one[string](t, `SELECT password_hash FROM users WHERE id = $1`, inv.Staff.ID)
	if ok, _ := auth.CheckPassword(hash, "a long enough password"); !ok {
		t.Fatal("password not set")
	}
	m, err := s.member(ctx, s.db, inv.Staff.ID, boss)
	if err != nil || m.Status != "active" || m.Authenticator {
		t.Fatalf("after joining: %+v %v", m, err)
	}
	_, err = s.ResendInvite(ctx, boss, inv.Staff.ID, ip)
	wantCode(t, err, "already_joined")

	// Links run out after three days.
	late, err := s.AddStaff(ctx, boss, NewStaff{Name: "Late", Email: "late" + digits(8) + "@test.navid", Phone: "080" + digits(8), Role: "finance"}, ip)
	if err != nil {
		t.Fatal(err)
	}
	c.set(c.now().Add(73 * time.Hour))
	_, err = s.CheckInvite(ctx, late.Token)
	wantCode(t, err, "invite_invalid")
	m, _ = s.member(ctx, s.db, late.Staff.ID, boss)
	if m.Status != "invite_expired" {
		t.Fatalf("want invite_expired, got %s", m.Status)
	}

	// Cancelling an unused invite removes the account.
	out, err := s.Disable(ctx, boss, late.Staff.ID, "", ip)
	if err != nil || out != nil {
		t.Fatalf("cancel: %+v %v", out, err)
	}
	if one[int](t, `SELECT count(*)::int FROM users WHERE id = $1`, late.Staff.ID) != 0 {
		t.Fatal("cancelled invite still there")
	}
	if one[int](t, `SELECT count(*)::int FROM access_log WHERE area = 'staff' AND actor_id = $1`, boss) < 4 {
		t.Fatal("staff changes not logged")
	}
}

func TestStaffChanges(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	// Only this test's admins count as super, so the last-super rule is testable.
	exec(t, `UPDATE users SET admin_role = 'medical' WHERE role = 'admin' AND admin_role = 'super'`)
	boss := newAdmin(t, "Boss", true)
	other := newAdmin(t, "Other", true)
	exec(t, `UPDATE users SET admin_role = 'support' WHERE id = $1`, other)

	_, err := s.SetRole(ctx, boss, boss, "finance", ip)
	wantCode(t, err, "not_yourself")
	_, err = s.SetRole(ctx, boss, other, "nope", ip)
	wantCode(t, err, "bad_role")
	m, err := s.SetRole(ctx, boss, other, "super", ip)
	if err != nil || m.Role != "super" {
		t.Fatalf("set role: %+v %v", m, err)
	}
	// Two supers: one can step the other down, but not the last one.
	if _, err := s.SetRole(ctx, other, boss, "finance", ip); err != nil {
		t.Fatal(err)
	}
	_, err = s.Disable(ctx, boss, other, "left", ip)
	wantCode(t, err, "last_super")
	_, err = s.SetRole(ctx, boss, other, "support", ip)
	wantCode(t, err, "last_super")
	exec(t, `UPDATE users SET admin_role = 'super' WHERE id = $1`, boss)

	newSession(t, other)
	newSession(t, other)
	_, err = s.Disable(ctx, boss, other, "", ip)
	wantCode(t, err, "reason_required")
	m, err = s.Disable(ctx, boss, other, "Left the company", ip)
	if err != nil || m.Status != "disabled" {
		t.Fatalf("disable: %+v %v", m, err)
	}
	if openSessions(t, other) != 0 {
		t.Fatal("disabled admin still signed in")
	}
	if _, err := s.hasTOTP(ctx, other); err == nil {
		t.Fatal("disabled admin passed the console check")
	}
	m, err = s.Enable(ctx, boss, other, ip)
	if err != nil || m.Status != "active" {
		t.Fatalf("enable: %+v %v", m, err)
	}

	newSession(t, other)
	m, err = s.ResetAuthenticator(ctx, boss, other, ip)
	if err != nil || m.Authenticator || openSessions(t, other) != 0 {
		t.Fatalf("reset: %+v %v", m, err)
	}

	list, err := s.Staff(ctx, boss)
	if err != nil {
		t.Fatal(err)
	}
	seen := 0
	for _, x := range list {
		if x.ID == boss && x.You {
			seen++
		}
		if x.ID == other && !x.You {
			seen++
		}
	}
	if seen != 2 {
		t.Fatal("staff list is missing someone")
	}
}

func TestMyAccount(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	me := newAdmin(t, "Me", true)
	pw, _ := auth.HashPassword("the old password")
	exec(t, `UPDATE users SET password_hash = $2 WHERE id = $1`, me, pw)
	here := newSession(t, me)
	newSession(t, me)
	away := newSession(t, me)

	m, err := s.Me(ctx, me, here)
	if err != nil || m.Role != "super" || len(m.Sessions) != 3 || len(m.Permissions) == 0 {
		t.Fatalf("me: %+v %v", m, err)
	}

	_, err = s.EndSessions(ctx, me, here, here, ip)
	wantCode(t, err, "bad_session")
	if n, err := s.EndSessions(ctx, me, here, away, ip); err != nil || n != 1 {
		t.Fatalf("end one: %d %v", n, err)
	}
	if openSessions(t, me) != 2 {
		t.Fatal("wrong device signed out")
	}

	err = s.ChangePassword(ctx, me, here, PasswordChange{Current: "wrong one", New: "a new long password"}, ip)
	wantCode(t, err, "wrong_password")
	err = s.ChangePassword(ctx, me, here, PasswordChange{Current: "the old password", New: "short"}, ip)
	wantCode(t, err, "weak_password")
	if err := s.ChangePassword(ctx, me, here, PasswordChange{Current: "the old password", New: "a new long password"}, ip); err != nil {
		t.Fatal(err)
	}
	if openSessions(t, me) != 1 {
		t.Fatal("other devices still signed in after a password change")
	}
	if one[bool](t, `SELECT revoked_at IS NOT NULL FROM sessions WHERE id = $1`, here) {
		t.Fatal("this device was signed out")
	}
}
