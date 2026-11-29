package admin

import (
	"context"
	"testing"
)

// Settings and announcements touch the whole platform, and other packages'
// tests share this database, so these run in a transaction that is rolled
// back.

func TestSettings(t *testing.T) {
	s, _ := setup(t)
	ctx := context.Background()
	a := newAdmin(t, "Ngozi Eze", true)
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)

	yes, no := true, false
	_, err = s.updateSettings(ctx, tx, a, SettingsUpdate{BookingsPaused: &yes}, ip)
	wantCode(t, err, "message_required")

	for _, r := range [][2]int64{{-100, 500000}, {500000, 100000}, {0, 20_000_000}, {150, 500000}} {
		lo, hi := r[0], r[1]
		_, err = s.updateSettings(ctx, tx, a, SettingsUpdate{FeeMinKobo: &lo, FeeMaxKobo: &hi}, ip)
		wantCode(t, err, "bad_fee_range")
	}

	msg, lo, hi := "  Back at 6pm.  ", int64(500_000), int64(5_000_000)
	got, err := s.updateSettings(ctx, tx, a, SettingsUpdate{BookingsPaused: &yes, PauseMessage: &msg, FeeMinKobo: &lo, FeeMaxKobo: &hi}, ip)
	if err != nil {
		t.Fatal(err)
	}
	if !got.BookingsPaused || got.PauseMessage != "Back at 6pm." || got.FeeMin != "₦5,000" || got.FeeMax != "₦50,000" ||
		got.UpdatedBy != "Ngozi Eze" || got.UpdatedAt == nil {
		t.Fatalf("settings: %+v", got)
	}
	var why string
	if err := tx.QueryRow(ctx, `SELECT reason FROM access_log WHERE actor_id = $1 AND area = 'settings' ORDER BY at DESC LIMIT 1`, a).Scan(&why); err != nil {
		t.Fatal(err)
	}
	if why != "paused bookings, pause message, fees ₦5,000 to ₦50,000" {
		t.Fatalf("log reason %q", why)
	}

	// Resuming keeps the fee range.
	got, err = s.updateSettings(ctx, tx, a, SettingsUpdate{BookingsPaused: &no}, ip)
	if err != nil || got.BookingsPaused || got.FeeMinKobo != 500_000 {
		t.Fatalf("resume: %v %+v", err, got)
	}
}

func TestAnnouncements(t *testing.T) {
	s, c := setup(t)
	ctx := context.Background()
	a := newAdmin(t, "Bisi Ojo", true)
	w := newWorld(t, c.now())
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)

	_, err = s.sendAnnouncement(ctx, tx, a, AnnouncementInput{Audience: "admins", Title: "Hello", Body: "Hello there"}, ip)
	wantCode(t, err, "bad_audience")
	_, err = s.sendAnnouncement(ctx, tx, a, AnnouncementInput{Audience: "everyone", Title: "Hi", Body: "Hello there"}, ip)
	wantCode(t, err, "bad_title")

	count := func(user string) int {
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM notifications WHERE user_id = $1 AND kind = 'news'`, user).Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	var doctors int
	if err := tx.QueryRow(ctx, `SELECT count(*) FROM (`+doctorAudience+`) d`).Scan(&doctors); err != nil {
		t.Fatal(err)
	}

	got, err := s.sendAnnouncement(ctx, tx, a, AnnouncementInput{Audience: "doctors", Title: "New clinic hours", Body: "Video visits now run until 10pm."}, ip)
	if err != nil {
		t.Fatal(err)
	}
	if got.Reached != doctors || got.SentBy != "Bisi Ojo" || count(w.doctor) != 1 || count(w.patientUser) != 0 {
		t.Fatalf("doctors: %+v (want %d reached)", got, doctors)
	}

	if _, err := s.sendAnnouncement(ctx, tx, a, AnnouncementInput{Audience: "patients", Title: "New: lab tests", Body: "Book lab tests from the app."}, ip); err != nil {
		t.Fatal(err)
	}
	if count(w.doctor) != 1 || count(w.patientUser) != 1 {
		t.Fatalf("patients: doctor %d, patient %d", count(w.doctor), count(w.patientUser))
	}

	// Suspended patients don't get it.
	if _, err := tx.Exec(ctx, `UPDATE users SET status = 'suspended' WHERE id = $1`, w.patientUser); err != nil {
		t.Fatal(err)
	}
	if _, err := s.sendAnnouncement(ctx, tx, a, AnnouncementInput{Audience: "everyone", Title: "Holiday", Body: "Support is closed on Monday."}, ip); err != nil {
		t.Fatal(err)
	}
	if count(w.doctor) != 2 || count(w.patientUser) != 1 {
		t.Fatalf("everyone: doctor %d, suspended patient %d", count(w.doctor), count(w.patientUser))
	}
	var route string
	if err := tx.QueryRow(ctx, `SELECT route FROM notifications WHERE user_id = $1 AND kind = 'news' LIMIT 1`, w.doctor).Scan(&route); err != nil || route != "/d" {
		t.Fatalf("route %q %v", route, err)
	}
}
