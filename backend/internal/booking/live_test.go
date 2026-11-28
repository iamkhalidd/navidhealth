package booking

import (
	"context"
	"net/netip"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/navid/backend/internal/livekit"
)

type fakeVideo struct {
	mu     sync.Mutex
	grants []livekit.Grant
	closed chan string
}

func (f *fakeVideo) Token(g livekit.Grant, now time.Time) (string, time.Time, error) {
	f.mu.Lock()
	f.grants = append(f.grants, g)
	f.mu.Unlock()
	return "tok-" + g.Identity, now.Add(g.TTL), nil
}

func (f *fakeVideo) CloseRoom(_ context.Context, room string) error {
	f.closed <- room
	return nil
}

func markBooked(t *testing.T, id string) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), `UPDATE consults SET status = 'booked', hold_expires_at = NULL WHERE id = $1`, id); err != nil {
		t.Fatal(err)
	}
}

func TestLiveConsult(t *testing.T) {
	s, clk := setup(t)
	video := &fakeVideo{closed: make(chan string, 1)}
	s.WithVideo(video, "wss://video.test")
	ctx := context.Background()
	doc := newDoctor(t, s, "Live Doc "+digits(6))
	ayo, ayoPID := newPatient(t, "Ayo Live")
	bisi, _ := newPatient(t, "Bisi Live")
	kemi, _ := newPatient(t, "Kemi Live")

	c, _, err := book(s, ayo, doc, "2026-11-30 09:00")
	if err != nil {
		t.Fatal(err)
	}
	c2, _, err := book(s, bisi, doc, "2026-11-30 09:20")
	if err != nil {
		t.Fatal(err)
	}
	// An unpaid hold can't be joined.
	clk.set(at("2026-11-30 08:55").UTC())
	_, err = s.Join(ctx, ayo, c.ID)
	wantCode(t, err, "not_joinable")
	markBooked(t, c.ID)
	markBooked(t, c2.ID)

	clk.set(at("2026-11-30 08:40").UTC())
	_, err = s.Join(ctx, ayo, c.ID)
	wantCode(t, err, "too_early")
	clk.set(at("2026-11-30 08:55").UTC())
	_, err = s.Join(ctx, ayo, c.ID)
	wantCode(t, err, "consent_needed")
	_, err = s.Join(ctx, kemi, c.ID)
	wantCode(t, err, "not_found")

	if _, err := s.GiveConsent(ctx, ayo, ConsentInput{RecordConsults: true}, netip.MustParseAddr("10.0.0.1")); err != nil {
		t.Fatal(err)
	}
	cur, err := s.CurrentConsent(ctx, ayo, ayoPID)
	if err != nil || !cur.Current || !cur.RecordConsults {
		t.Fatalf("consent: %v %+v", err, cur)
	}

	// Doctor can't let anyone in before they arrive.
	_, err = s.Admit(ctx, doc, c.ID)
	wantCode(t, err, "patient_not_waiting")

	live, err := s.Join(ctx, ayo, c.ID)
	if err != nil || live.Consult.Status != "waiting" || live.Call != nil || live.Consult.WaitingSince == nil {
		t.Fatalf("join: %v %+v", err, live)
	}
	day, err := s.Today(ctx, doc)
	if err != nil || day.Date != "2026-11-30" || day.Counts.Total != 2 || day.Counts.Waiting != 1 ||
		len(day.Waiting) != 1 || day.Waiting[0] != c.ID || day.Next == nil || day.Next.ID != c.ID {
		t.Fatalf("today: %v %+v", err, day)
	}

	_, err = s.AskRecording(ctx, doc, c.ID)
	wantCode(t, err, "not_live")

	clk.set(at("2026-11-30 09:01").UTC())
	in, err := s.Admit(ctx, doc, c.ID)
	if err != nil || in.Consult.Status != "in_progress" || in.Call == nil || in.Call.Token != "tok-"+doc ||
		!strings.HasPrefix(in.Call.Room, "nv-") || in.Call.URL != "wss://video.test" {
		t.Fatalf("admit: %v %+v", err, in)
	}
	// The patient's app calls join again on hearing in_progress.
	pl, err := s.Join(ctx, ayo, c.ID)
	if err != nil || pl.Call == nil || pl.Call.Token != "tok-"+ayo || pl.Call.Room != in.Call.Room {
		t.Fatalf("patient token: %v %+v", err, pl)
	}
	if g := video.grants[len(video.grants)-1]; g.Audio || g.Name != "Ayo Live" || g.TTL != tokenTTL {
		t.Fatalf("grant: %+v", g)
	}
	// Rejoin gives the doctor the same room.
	again, err := s.Admit(ctx, doc, c.ID)
	if err != nil || again.Call.Room != in.Call.Room {
		t.Fatalf("rejoin: %v", err)
	}
	// The patient can't use doctor actions, nor the doctor patient ones.
	_, err = s.Admit(ctx, ayo, c.ID)
	wantCode(t, err, "not_found")
	_, err = s.Join(ctx, doc, c.ID)
	wantCode(t, err, "not_found")

	_, err = s.DecideRecording(ctx, ayo, c.ID, true)
	wantCode(t, err, "not_asked")
	if _, err := s.AskRecording(ctx, doc, c.ID); err != nil {
		t.Fatal(err)
	}
	rec, err := s.DecideRecording(ctx, ayo, c.ID, true)
	if err != nil || !rec.RecordingAsked || !rec.RecordingAllowed {
		t.Fatalf("decide: %v %+v", err, rec)
	}

	// Too soon for a no-show on the second consult.
	_, err = s.NoShow(ctx, doc, c2.ID)
	wantCode(t, err, "too_early")

	clk.set(at("2026-11-30 09:19").UTC())
	done, err := s.End(ctx, doc, c.ID)
	if err != nil || done.Status != "note_to_sign" || done.EndedAt == nil {
		t.Fatalf("end: %v %+v", err, done)
	}
	select {
	case room := <-video.closed:
		if room != in.Call.Room {
			t.Fatalf("closed %q", room)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("room not closed")
	}
	_, err = s.Join(ctx, ayo, c.ID)
	wantCode(t, err, "ended")
	_, err = s.End(ctx, doc, c.ID)
	wantCode(t, err, "ended")

	clk.set(at("2026-11-30 09:31").UTC())
	ns, err := s.NoShow(ctx, doc, c2.ID)
	if err != nil || ns.Status != "no_show" {
		t.Fatalf("no-show: %v %+v", err, ns)
	}
	day, err = s.Today(ctx, doc)
	if err != nil || day.Counts.Done != 1 || day.Counts.NoShow != 1 || day.Counts.Waiting != 0 || day.Next != nil {
		t.Fatalf("today after: %v %+v", err, day.Counts)
	}
}

func TestNoVideoProvider(t *testing.T) {
	s, clk := setup(t)
	ctx := context.Background()
	doc := newDoctor(t, s, "NoVid Doc "+digits(6))
	ayo, _ := newPatient(t, "Ayo NoVid")
	c, _, err := book(s, ayo, doc, "2026-11-30 10:00")
	if err != nil {
		t.Fatal(err)
	}
	markBooked(t, c.ID)
	if _, err := s.GiveConsent(ctx, ayo, ConsentInput{}, netip.Addr{}); err != nil {
		t.Fatal(err)
	}
	clk.set(at("2026-11-30 09:58").UTC())
	if _, err := s.Join(ctx, ayo, c.ID); err != nil {
		t.Fatal(err)
	}
	_, err = s.Admit(ctx, doc, c.ID)
	wantCode(t, err, "video_unavailable")
}
