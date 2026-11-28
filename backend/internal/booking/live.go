package booking

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"log/slog"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/livekit"
	"github.com/navid/backend/internal/realtime"
)

// The live consult: waiting room, admit, recording consent, end.

const (
	joinEarly   = 10 * time.Minute // waiting room opens this long before the start
	joinLate    = 30 * time.Minute // and stays open this long after the slot ends
	noShowAfter = 10 * time.Minute // doctor may mark a no-show after this
	tokenTTL    = 2 * time.Hour
)

// Video issues call tokens and closes rooms (LiveKit).
type Video interface {
	Token(g livekit.Grant, now time.Time) (string, time.Time, error)
	CloseRoom(ctx context.Context, room string) error
}

// WithVideo sets the video provider. Without one, joining a video or audio
// consult fails with video_unavailable.
func (s *Service) WithVideo(v Video, url string) *Service {
	s.video, s.videoURL = v, url
	return s
}

var (
	errNotJoinable   = e(409, "not_joinable", "This consult can't be joined.")
	errEnded         = e(409, "ended", "This consult has ended.")
	errTooEarly      = e(409, "too_early", "The waiting room opens 10 minutes before the start.")
	errTooLate       = e(409, "too_late", "The time for this consult has passed.")
	errConsentNeeded = e(409, "consent_needed", "Please read and accept the consult consent first.")
	errNotWaiting    = e(409, "patient_not_waiting", "The patient isn't in the waiting room yet.")
	errNotLive       = e(409, "not_live", "The call isn't running.")
	errNotAsked      = e(409, "not_asked", "The doctor hasn't asked to record.")
	errNoRecordChat  = e(409, "no_recording", "Chat consults aren't recorded.")
	errNoShowEarly   = e(409, "too_early", "You can mark a no-show 10 minutes after the start.")
	errVideoDown     = e(503, "video_unavailable", "Video calls aren't available right now. Please try again shortly.")
)

func joinable(status string) bool {
	return status == "booked" || status == "waiting" || status == "in_progress"
}

// patientSide is everyone who sees the consult as the patient.
func (c *Consult) patientSide() []string {
	out := []string{c.bookedBy}
	if c.patientUser != nil {
		out = append(out, *c.patientUser)
	}
	return out
}

func (c *Consult) everyone() []string { return append(c.patientSide(), c.Doctor.ID) }

type statusEvent struct {
	ConsultID string `json:"consult_id"`
	Status    string `json:"status"`
}

func announce(ctx context.Context, tx pgx.Tx, c *Consult, status string, queue bool) error {
	if err := realtime.Publish(ctx, tx, c.everyone(), realtime.ConsultStatus, statusEvent{c.ID, status}); err != nil {
		return err
	}
	if queue {
		return realtime.Publish(ctx, tx, []string{c.Doctor.ID}, realtime.QueueUpdated, map[string]string{"consult_id": c.ID})
	}
	return nil
}

// Call is what an app needs to connect to the room.
type Call struct {
	URL       string    `json:"url"`
	Room      string    `json:"room"`
	Token     string    `json:"token"`
	ExpiresAt time.Time `json:"expires_at"`
}

// Live is the consult plus, once the doctor has let the patient in, a call
// token. Chat consults never get one (they use messages).
type Live struct {
	Consult *Consult `json:"consult"`
	Call    *Call    `json:"call"`
}

func (s *Service) call(c *Consult, userID, name string) (*Call, error) {
	if c.Status != "in_progress" || c.Mode == "chat" || c.room == nil {
		return nil, nil
	}
	if s.video == nil {
		return nil, errVideoDown
	}
	tok, exp, err := s.video.Token(livekit.Grant{Room: *c.room, Identity: userID, Name: name,
		Audio: c.Mode == "audio", TTL: tokenTTL}, s.now())
	if err != nil {
		slog.Error("video token failed", "consult_id", c.ID, "err", err)
		return nil, errVideoDown
	}
	return &Call{URL: s.videoURL, Room: *c.room, Token: tok, ExpiresAt: exp.UTC()}, nil
}

func (s *Service) liveConsult(ctx context.Context, tx pgx.Tx, userID, id string, asDoctor bool) (*Consult, error) {
	c, err := s.getConsult(ctx, tx, userID, id, true)
	if err != nil {
		return nil, err
	}
	if (c.Doctor.ID == userID) != asDoctor {
		return nil, errConsultGone
	}
	return c, nil
}

func endedOr(status string, other error) error {
	if status == "note_to_sign" || status == "completed" || status == "no_show" {
		return errEnded
	}
	return other
}

// Join puts the patient in the waiting room. Calling it again once admitted
// returns the call token, so the app calls it when it hears "in_progress".
func (s *Service) Join(ctx context.Context, userID, id string) (*Live, error) {
	var c *Consult
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var err error
		if c, err = s.liveConsult(ctx, tx, userID, id, false); err != nil {
			return err
		}
		now := s.now()
		if !joinable(c.Status) {
			return endedOr(c.Status, errNotJoinable)
		}
		if c.Status != "in_progress" {
			if now.Before(c.JoinOpensAt) {
				return errTooEarly
			}
			if !now.Before(c.End.Add(joinLate)) {
				return errTooLate
			}
		}
		if c.Status != "booked" {
			return nil
		}
		var consentID string
		err = tx.QueryRow(ctx, `
			SELECT id FROM consents WHERE patient_id = $1 AND version = $2 ORDER BY accepted_at DESC LIMIT 1`,
			c.Patient.ID, ConsentVersion).Scan(&consentID)
		if errors.Is(err, pgx.ErrNoRows) {
			return errConsentNeeded
		}
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE consults SET status = 'waiting', waiting_since = $2, consent_id = $3 WHERE id = $1`,
			c.ID, now, consentID); err != nil {
			return err
		}
		if err := announce(ctx, tx, c, "waiting", true); err != nil {
			return err
		}
		c, err = s.getConsult(ctx, tx, userID, id, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	call, err := s.call(c, userID, c.Patient.FullName)
	if err != nil {
		return nil, err
	}
	return &Live{Consult: c, Call: call}, nil
}

// Admit lets the waiting patient in and starts the call. Calling it again
// during the call gives the doctor a fresh token (rejoining).
func (s *Service) Admit(ctx context.Context, doctorID, id string) (*Live, error) {
	var c *Consult
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var err error
		if c, err = s.liveConsult(ctx, tx, doctorID, id, true); err != nil {
			return err
		}
		switch c.Status {
		case "in_progress":
			return nil
		case "waiting":
		case "booked":
			return errNotWaiting
		default:
			return endedOr(c.Status, errNotJoinable)
		}
		if _, err := tx.Exec(ctx, `
			UPDATE consults SET status = 'in_progress', started_at = $2, video_room = coalesce(video_room, $3) WHERE id = $1`,
			c.ID, s.now(), roomName()); err != nil {
			return err
		}
		if err := announce(ctx, tx, c, "in_progress", true); err != nil {
			return err
		}
		c, err = s.getConsult(ctx, tx, doctorID, id, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	call, err := s.call(c, doctorID, c.Doctor.Title+" "+c.Doctor.FullName)
	if err != nil {
		return nil, err
	}
	return &Live{Consult: c, Call: call}, nil
}

func roomName() string {
	b := make([]byte, 12)
	_, _ = rand.Read(b)
	return "nv-" + hex.EncodeToString(b)
}

// AskRecording: the doctor asks; the patient's app shows Allow / Don't allow.
// Asking again resets an earlier answer.
func (s *Service) AskRecording(ctx context.Context, doctorID, id string) (*Consult, error) {
	return s.liveChange(ctx, doctorID, id, true, func(tx pgx.Tx, c *Consult) error {
		if c.Status != "in_progress" {
			return errNotLive
		}
		if c.Mode == "chat" {
			return errNoRecordChat
		}
		if _, err := tx.Exec(ctx, `
			UPDATE consults SET recording_asked_at = $2, recording_allowed = false, recording_decided_at = NULL WHERE id = $1`,
			c.ID, s.now()); err != nil {
			return err
		}
		return realtime.Publish(ctx, tx, c.patientSide(), realtime.RecordingAsked, map[string]string{"consult_id": c.ID})
	})
}

// DecideRecording records the patient's answer. Recording may only start
// after allow=true; the doctor's app hears the answer.
func (s *Service) DecideRecording(ctx context.Context, userID, id string, allow bool) (*Consult, error) {
	return s.liveChange(ctx, userID, id, false, func(tx pgx.Tx, c *Consult) error {
		if c.Status != "in_progress" {
			return errNotLive
		}
		if !c.RecordingAsked {
			return errNotAsked
		}
		if _, err := tx.Exec(ctx, `UPDATE consults SET recording_allowed = $2, recording_decided_at = $3 WHERE id = $1`,
			c.ID, allow, s.now()); err != nil {
			return err
		}
		return realtime.Publish(ctx, tx, []string{c.Doctor.ID}, realtime.RecordingDecided,
			map[string]any{"consult_id": c.ID, "allowed": allow})
	})
}

// End finishes the call. The consult waits for the doctor's signed note.
func (s *Service) End(ctx context.Context, doctorID, id string) (*Consult, error) {
	var room *string
	c, err := s.liveChange(ctx, doctorID, id, true, func(tx pgx.Tx, c *Consult) error {
		if c.Status != "in_progress" {
			return endedOr(c.Status, errNotLive)
		}
		room = c.room
		if _, err := tx.Exec(ctx, `UPDATE consults SET status = 'note_to_sign', ended_at = $2 WHERE id = $1`, c.ID, s.now()); err != nil {
			return err
		}
		return announce(ctx, tx, c, "note_to_sign", true)
	})
	if err == nil && room != nil && s.video != nil {
		go func(room string) {
			ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
			defer cancel()
			if err := s.video.CloseRoom(ctx, room); err != nil {
				slog.Warn("closing video room failed", "room", room, "err", err)
			}
		}(*room)
	}
	return c, err
}

// NoShow: the patient never came to the waiting room.
func (s *Service) NoShow(ctx context.Context, doctorID, id string) (*Consult, error) {
	return s.liveChange(ctx, doctorID, id, true, func(tx pgx.Tx, c *Consult) error {
		if c.Status != "booked" {
			return endedOr(c.Status, errNotJoinable)
		}
		if s.now().Before(c.Start.Add(noShowAfter)) {
			return errNoShowEarly
		}
		if _, err := tx.Exec(ctx, `UPDATE consults SET status = 'no_show' WHERE id = $1`, c.ID); err != nil {
			return err
		}
		return announce(ctx, tx, c, "no_show", true)
	})
}

func (s *Service) liveChange(ctx context.Context, userID, id string, asDoctor bool, f func(pgx.Tx, *Consult) error) (*Consult, error) {
	var out *Consult
	err := s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.liveConsult(ctx, tx, userID, id, asDoctor)
		if err != nil {
			return err
		}
		if err := f(tx, c); err != nil {
			return err
		}
		out, err = s.getConsult(ctx, tx, userID, id, false)
		return err
	})
	return out, err
}

// ---------- doctor's day ----------

type Today struct {
	Date     string     `json:"date"` // YYYY-MM-DD, Lagos time
	Consults []*Consult `json:"consults"`
	Waiting  []string   `json:"waiting"` // consult ids, longest wait first
	Next     *Consult   `json:"next"`
	RedFlags int        `json:"red_flags"`
	Counts   struct {
		Total   int `json:"total"`
		Done    int `json:"done"`
		Waiting int `json:"waiting"`
		NoShow  int `json:"no_show"`
	} `json:"counts"`
}

// Today is the doctor's home screen: today's consults and who's waiting.
func (s *Service) Today(ctx context.Context, doctorID string) (*Today, error) {
	now := s.now()
	local := now.In(wat)
	dayStart := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, wat)
	rows, err := s.db.Query(ctx, consultSelect+`
		WHERE c.doctor_id = $1 AND c.during && tstzrange($2, $3)
		  AND c.status NOT IN ('held', 'expired', 'cancelled')
		ORDER BY lower(c.during)`, doctorID, dayStart, dayStart.AddDate(0, 0, 1))
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	t := &Today{Date: dayStart.Format(time.DateOnly), Consults: []*Consult{}, Waiting: []string{}}
	var waiting []*Consult
	for rows.Next() {
		c, err := scanConsult(rows, now)
		if err != nil {
			return nil, err
		}
		t.Consults = append(t.Consults, c)
		t.Counts.Total++
		switch c.Status {
		case "waiting":
			t.Counts.Waiting++
			waiting = append(waiting, c)
		case "note_to_sign", "completed":
			t.Counts.Done++
		case "no_show":
			t.Counts.NoShow++
		}
		if c.RedFlag {
			t.RedFlags++
		}
		if t.Next == nil && (c.Status == "booked" || c.Status == "waiting") && now.Before(c.End.Add(joinLate)) {
			t.Next = c
		}
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	for i := 1; i < len(waiting); i++ { // few items: insertion sort by wait start
		for j := i; j > 0 && waiting[j].WaitingSince.Before(*waiting[j-1].WaitingSince); j-- {
			waiting[j], waiting[j-1] = waiting[j-1], waiting[j]
		}
	}
	for _, c := range waiting {
		t.Waiting = append(t.Waiting, c.ID)
	}
	return t, nil
}
