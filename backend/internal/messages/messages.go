// Package messages is the chat between a patient (and whoever books for them)
// and their doctor. One conversation per patient and doctor, reused across visits.
package messages

import (
	"context"
	"encoding/base64"
	"errors"
	"net/http"
	"net/netip"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/notify"
	"github.com/navid/backend/internal/platform/httpx"
	"github.com/navid/backend/internal/realtime"
)

const (
	maxBody     = 4000
	maxClientID = 64
	// A patient can write while a visit is booked or live, and for this long after.
	openAfterVisit = 7 * 24 * time.Hour
)

type Service struct {
	db  *pgxpool.Pool
	now func() time.Time
}

func New(db *pgxpool.Pool, now func() time.Time) *Service {
	if now == nil {
		now = time.Now
	}
	return &Service{db: db, now: now}
}

func e(status int, code, msg string) *httpx.Error { return httpx.NewError(status, code, msg) }

var (
	errNotFound  = e(http.StatusNotFound, "not_found", "We couldn't find that conversation.")
	errNoConsult = e(http.StatusNotFound, "consult_not_found", "We couldn't find that visit.")
	errEmpty     = e(http.StatusBadRequest, "empty_message", "Write a message or attach a file.")
	errTooLong   = e(http.StatusBadRequest, "message_too_long", "Messages can be up to 4,000 characters.")
	errClientID  = e(http.StatusBadRequest, "bad_client_id", "Send a client_id (up to 64 characters) so retries don't send twice.")
	errFile      = e(http.StatusBadRequest, "bad_file", "That file isn't one you uploaded.")
	errClosed    = e(http.StatusConflict, "chat_closed", "Chat with this doctor opens again when you book a visit. For anything urgent, call 112 or go to the nearest hospital.")
	errBadCursor = e(http.StatusBadRequest, "bad_cursor", "That page link has expired. Start from the newest messages.")
	errReplay    = e(http.StatusConflict, "client_id_used", "That client_id was already used for a different conversation.")
)

var uuidRE = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

// Patients the user is, or is guardian of.
const mine = `
	SELECT p.id FROM patients p WHERE p.user_id = $1
	UNION
	SELECT g.patient_id FROM patient_guardians g JOIN patients me ON me.id = g.guardian_id
	WHERE me.user_id = $1 AND g.revoked_at IS NULL`

type Conversation struct {
	ID          string     `json:"id"`
	PatientID   string     `json:"patient_id"`
	PatientName string     `json:"patient_name"`
	DoctorID    string     `json:"doctor_id"`
	DoctorName  string     `json:"doctor_name"`
	With        string     `json:"with"` // the other party's name, for the list row
	LastMessage *Message   `json:"last_message"`
	LastAt      *time.Time `json:"last_message_at"`
	Unread      int        `json:"unread"`
	CanSend     bool       `json:"can_send"`
}

type Message struct {
	ID        string    `json:"id"`
	SenderID  string    `json:"sender_id"`
	Mine      bool      `json:"mine"`
	ClientID  string    `json:"client_id,omitempty"`
	Body      string    `json:"body"`
	FileID    *string   `json:"file_id"`
	CreatedAt time.Time `json:"created_at"`
}

type tx = pgx.Tx

func (s *Service) inTx(ctx context.Context, fn func(pgx.Tx) error) error {
	return pgx.BeginFunc(ctx, s.db, fn)
}

// ---------- opening a conversation ----------

// ForConsult returns (and makes, the first time) the conversation for a
// visit's patient and doctor, and adds the visit's people to it.
func (s *Service) ForConsult(ctx context.Context, userID, role, consultID string) (*Conversation, error) {
	if !uuidRE.MatchString(consultID) {
		return nil, errNoConsult
	}
	var convID string
	err := s.inTx(ctx, func(tx pgx.Tx) error {
		var patientID, doctorID, bookedBy string
		var patientUser *string
		q := `SELECT c.patient_id, c.doctor_id, c.booked_by, p.user_id FROM consults c JOIN patients p ON p.id = c.patient_id WHERE c.id = $2 AND `
		if role == "doctor" {
			q += `c.doctor_id = $1`
		} else {
			q += `(c.booked_by = $1 OR c.patient_id IN (` + mine + `))`
		}
		err := tx.QueryRow(ctx, q+` AND c.status <> 'held'`, userID, consultID).Scan(&patientID, &doctorID, &bookedBy, &patientUser)
		if errors.Is(err, pgx.ErrNoRows) {
			return errNoConsult
		}
		if err != nil {
			return err
		}
		err = tx.QueryRow(ctx, `
			INSERT INTO conversations (patient_id, doctor_id, kind) VALUES ($1, $2, 'patient')
			ON CONFLICT (patient_id, doctor_id) WHERE kind = 'patient' DO UPDATE SET kind = 'patient'
			RETURNING id`, patientID, doctorID).Scan(&convID)
		if err != nil {
			return err
		}
		members := []string{doctorID, bookedBy}
		if patientUser != nil {
			members = append(members, *patientUser)
		}
		_, err = tx.Exec(ctx, `
			INSERT INTO conversation_members (conversation_id, user_id) SELECT $1, unnest($2::uuid[])
			ON CONFLICT DO NOTHING`, convID, members)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.Get(ctx, userID, convID)
}

// ---------- listing ----------

const convSelect = `
	SELECT v.id, v.patient_id, p.full_name, v.doctor_id, d.title || ' ' || d.full_name, v.last_message_at,
	       (SELECT count(*) FROM messages m WHERE m.conversation_id = v.id AND m.sender_id <> $1 AND m.created_at > me.last_read_at),
	       lm.id, lm.sender_id, lm.body, lm.file_id, lm.created_at
	FROM conversations v
	JOIN conversation_members me ON me.conversation_id = v.id AND me.user_id = $1
	JOIN patients p ON p.id = v.patient_id
	JOIN doctors d ON d.user_id = v.doctor_id
	LEFT JOIN LATERAL (SELECT id, sender_id, body, file_id, created_at FROM messages
	                   WHERE conversation_id = v.id ORDER BY created_at DESC, id DESC LIMIT 1) lm ON true
	WHERE v.kind = 'patient'`

func (s *Service) scanConvs(ctx context.Context, userID string, rows pgx.Rows) ([]Conversation, error) {
	list, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Conversation, error) {
		var c Conversation
		var mID, mSender, mBody *string
		var mFile *string
		var mAt *time.Time
		err := r.Scan(&c.ID, &c.PatientID, &c.PatientName, &c.DoctorID, &c.DoctorName, &c.LastAt, &c.Unread,
			&mID, &mSender, &mBody, &mFile, &mAt)
		if mID != nil {
			c.LastMessage = &Message{ID: *mID, SenderID: *mSender, Mine: *mSender == userID, Body: preview(*mBody), FileID: mFile, CreatedAt: mAt.UTC()}
		}
		if c.LastAt != nil {
			t := c.LastAt.UTC()
			c.LastAt = &t
		}
		if userID == c.DoctorID {
			c.With = c.PatientName
		} else {
			c.With = c.DoctorName
		}
		return c, err
	})
	if err != nil {
		return nil, err
	}
	for i := range list {
		if list[i].CanSend, err = s.canSend(ctx, s.db, userID, list[i].PatientID, list[i].DoctorID); err != nil {
			return nil, err
		}
	}
	return list, nil
}

func (s *Service) List(ctx context.Context, userID string) ([]Conversation, error) {
	rows, err := s.db.Query(ctx, convSelect+` ORDER BY v.last_message_at DESC NULLS LAST, v.created_at DESC LIMIT 100`, userID)
	if err != nil {
		return nil, err
	}
	list, err := s.scanConvs(ctx, userID, rows)
	if list == nil {
		list = []Conversation{}
	}
	return list, err
}

func (s *Service) Get(ctx context.Context, userID, convID string) (*Conversation, error) {
	if !uuidRE.MatchString(convID) {
		return nil, errNotFound
	}
	rows, err := s.db.Query(ctx, convSelect+` AND v.id = $2`, userID, convID)
	if err != nil {
		return nil, err
	}
	list, err := s.scanConvs(ctx, userID, rows)
	if err != nil {
		return nil, err
	}
	if len(list) == 0 {
		return nil, errNotFound
	}
	return &list[0], nil
}

func preview(v string) string {
	if utf8.RuneCountInString(v) > 120 {
		return string([]rune(v)[:119]) + "…"
	}
	return v
}

// canSend: doctors can always reply. Patients can write while a visit with
// this doctor is booked or live, or within a week of the last one ending.
func (s *Service) canSend(ctx context.Context, q interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, userID, patientID, doctorID string) (bool, error) {
	if userID == doctorID {
		return true, nil
	}
	var ok bool
	err := q.QueryRow(ctx, `
		SELECT EXISTS (SELECT 1 FROM consults WHERE patient_id = $1 AND doctor_id = $2 AND (
			status IN ('booked', 'waiting', 'in_progress', 'note_to_sign')
			OR (status = 'completed' AND coalesce(ended_at, upper(during)) > $3)))`,
		patientID, doctorID, s.now().Add(-openAfterVisit)).Scan(&ok)
	return ok, err
}

// ---------- reading ----------

type Page struct {
	Messages   []Message `json:"messages"`
	NextCursor string    `json:"next_cursor,omitempty"` // older messages
}

// Messages are newest first. A doctor reading a patient's chat is logged
// in the patient's access log (first page only, so scrolling isn't noise).
func (s *Service) Messages(ctx context.Context, userID, role, convID string, limit int, cursor string, ip netip.Addr) (*Page, error) {
	c, err := s.Get(ctx, userID, convID)
	if err != nil {
		return nil, err
	}
	if limit <= 0 || limit > 100 {
		limit = 50
	}
	at, before, err := decodeCursor(cursor)
	if err != nil {
		return nil, err
	}
	rows, err := s.db.Query(ctx, `
		SELECT id, sender_id, client_id, body, file_id, created_at FROM messages
		WHERE conversation_id = $1 AND ($2::timestamptz IS NULL OR (created_at, id) < ($2, $3::uuid))
		ORDER BY created_at DESC, id DESC LIMIT $4`, convID, at, before, limit+1)
	if err != nil {
		return nil, err
	}
	msgs, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Message, error) {
		var m Message
		err := r.Scan(&m.ID, &m.SenderID, &m.ClientID, &m.Body, &m.FileID, &m.CreatedAt)
		m.CreatedAt = m.CreatedAt.UTC()
		m.Mine = m.SenderID == userID
		if !m.Mine {
			m.ClientID = ""
		}
		return m, err
	})
	if err != nil {
		return nil, err
	}
	p := &Page{Messages: msgs}
	if len(msgs) > limit {
		p.Messages = msgs[:limit]
		last := p.Messages[limit-1]
		p.NextCursor = encodeCursor(last.CreatedAt, last.ID)
	}
	if p.Messages == nil {
		p.Messages = []Message{}
	}
	if role == "doctor" && cursor == "" {
		var addr *netip.Addr
		if ip.IsValid() {
			addr = &ip
		}
		if _, err := s.db.Exec(ctx, `
			INSERT INTO access_log (actor_id, actor_role, patient_id, area, action, record_type, record_id, ip)
			VALUES ($1, 'doctor', $2, 'chart', 'view', 'messages', $3, $4)`, userID, c.PatientID, c.ID, addr); err != nil {
			return nil, err
		}
	}
	return p, nil
}

// ---------- sending ----------

type SendInput struct {
	ClientID string  `json:"client_id"`
	Body     string  `json:"body"`
	FileID   *string `json:"file_id"`
}

// Send posts a message. A retry with the same client_id returns the first
// message instead of sending again; created reports which happened.
func (s *Service) Send(ctx context.Context, userID, convID string, in SendInput) (msg *Message, created bool, err error) {
	in.Body = strings.TrimSpace(in.Body)
	in.ClientID = strings.TrimSpace(in.ClientID)
	switch {
	case in.ClientID == "" || len(in.ClientID) > maxClientID:
		return nil, false, errClientID
	case in.Body == "" && in.FileID == nil:
		return nil, false, errEmpty
	case utf8.RuneCountInString(in.Body) > maxBody:
		return nil, false, errTooLong
	case in.FileID != nil && !uuidRE.MatchString(*in.FileID):
		return nil, false, errFile
	}
	c, err := s.Get(ctx, userID, convID)
	if err != nil {
		return nil, false, err
	}
	err = s.inTx(ctx, func(tx pgx.Tx) error {
		// Retry of a message already stored?
		var m Message
		var conv string
		err := tx.QueryRow(ctx, `SELECT id, conversation_id, sender_id, client_id, body, file_id, created_at FROM messages WHERE sender_id = $1 AND client_id = $2`,
			userID, in.ClientID).Scan(&m.ID, &conv, &m.SenderID, &m.ClientID, &m.Body, &m.FileID, &m.CreatedAt)
		if err == nil {
			if conv != convID {
				return errReplay
			}
			m.Mine, m.CreatedAt = true, m.CreatedAt.UTC()
			msg = &m
			return nil
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return err
		}
		ok, err := s.canSend(ctx, tx, userID, c.PatientID, c.DoctorID)
		if err != nil {
			return err
		}
		if !ok {
			return errClosed
		}
		if in.FileID != nil {
			var mineFile bool
			if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM files WHERE id = $1 AND uploaded_by = $2)`, *in.FileID, userID).Scan(&mineFile); err != nil {
				return err
			}
			if !mineFile {
				return errFile
			}
		}
		now := s.now()
		m = Message{SenderID: userID, Mine: true, ClientID: in.ClientID, Body: in.Body, FileID: in.FileID}
		if err := tx.QueryRow(ctx, `
			INSERT INTO messages (conversation_id, sender_id, client_id, body, file_id, created_at)
			VALUES ($1, $2, $3, $4, $5, $6) RETURNING id, created_at`,
			convID, userID, in.ClientID, in.Body, in.FileID, now).Scan(&m.ID, &m.CreatedAt); err != nil {
			return err
		}
		m.CreatedAt = m.CreatedAt.UTC()
		if _, err := tx.Exec(ctx, `UPDATE conversations SET last_message_at = $2 WHERE id = $1`, convID, now); err != nil {
			return err
		}
		// The sender has read everything up to their own message.
		if _, err := tx.Exec(ctx, `UPDATE conversation_members SET last_read_at = $3 WHERE conversation_id = $1 AND user_id = $2`, convID, userID, now); err != nil {
			return err
		}
		members, err := memberIDs(ctx, tx, convID)
		if err != nil {
			return err
		}
		if err := realtime.Publish(ctx, tx, members, realtime.MessageNew,
			map[string]string{"conversation_id": convID, "message_id": m.ID, "sender_id": userID}); err != nil {
			return err
		}
		from := c.DoctorName
		if userID != c.DoctorID {
			from = c.PatientName
		}
		for _, u := range members {
			if u == userID {
				continue
			}
			// One unread "new message" per conversation is enough.
			var pending bool
			if err := tx.QueryRow(ctx, `
				SELECT EXISTS (SELECT 1 FROM notifications WHERE user_id = $1 AND kind = 'message'
				               AND read_at IS NULL AND data->>'conversation_id' = $2)`, u, convID).Scan(&pending); err != nil {
				return err
			}
			if pending {
				continue
			}
			// The text stays out of the notification: lock screens are public.
			if _, err := notify.Add(ctx, tx, u, notify.Notice{
				Kind:  notify.KindMessage,
				Title: "New message from " + from,
				Body:  "Open Navid to read it.",
				Route: "/messages/" + convID,
				Data:  map[string]string{"conversation_id": convID},
			}); err != nil {
				return err
			}
		}
		msg, created = &m, true
		return nil
	})
	return msg, created, err
}

// Read marks the conversation read up to now and clears its message alerts.
func (s *Service) Read(ctx context.Context, userID, convID string) error {
	if _, err := s.Get(ctx, userID, convID); err != nil {
		return err
	}
	now := s.now()
	return s.inTx(ctx, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE conversation_members SET last_read_at = greatest(last_read_at, $3) WHERE conversation_id = $1 AND user_id = $2`,
			convID, userID, now); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE notifications SET read_at = $3 WHERE user_id = $1 AND kind = 'message' AND read_at IS NULL AND data->>'conversation_id' = $2`,
			userID, convID, now); err != nil {
			return err
		}
		members, err := memberIDs(ctx, tx, convID)
		if err != nil {
			return err
		}
		return realtime.Publish(ctx, tx, members, realtime.ConversationRead,
			map[string]string{"conversation_id": convID, "user_id": userID, "read_at": now.UTC().Format(time.RFC3339Nano)})
	})
}

func memberIDs(ctx context.Context, q tx, convID string) ([]string, error) {
	rows, err := q.Query(ctx, `SELECT user_id::text FROM conversation_members WHERE conversation_id = $1`, convID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[string])
}

// ---------- cursors ----------

func encodeCursor(at time.Time, id string) string {
	return base64.RawURLEncoding.EncodeToString([]byte(at.UTC().Format(time.RFC3339Nano) + "|" + id))
}

func decodeCursor(c string) (*time.Time, *string, error) {
	if c == "" {
		return nil, nil, nil
	}
	raw, err := base64.RawURLEncoding.DecodeString(c)
	if err != nil {
		return nil, nil, errBadCursor
	}
	at, id, ok := strings.Cut(string(raw), "|")
	if !ok || !uuidRE.MatchString(id) {
		return nil, nil, errBadCursor
	}
	t, err := time.Parse(time.RFC3339Nano, at)
	if err != nil {
		return nil, nil, errBadCursor
	}
	return &t, &id, nil
}
