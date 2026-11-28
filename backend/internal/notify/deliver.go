package notify

import (
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// SMSSender delivers a text. It matches auth.SMSSender.
type SMSSender interface {
	Send(ctx context.Context, phone, text string) error
}

// PushMessage is what a phone shows. Data carries ids for the app.
type PushMessage struct {
	Title  string
	Body   string
	Data   map[string]string
	Urgent bool
}

// Pusher sends one push to one device token. It returns ErrBadToken when the
// token is gone (app removed, token rotated), so the token can be dropped.
type Pusher interface {
	Push(ctx context.Context, token string, m PushMessage) error
}

var ErrBadToken = errors.New("notify: device token no longer valid")

// LogPush writes pushes to the log. Dev and test only.
type LogPush struct{}

func (LogPush) Push(ctx context.Context, token string, m PushMessage) error {
	short := token
	if len(short) > 12 {
		short = short[:12] + "…"
	}
	slog.InfoContext(ctx, "push (not sent, log provider)", "token", short, "title", m.Title, "body", m.Body)
	return nil
}

const (
	maxAttempts = 5
	batchSize   = 50
	claimFor    = 2 * time.Minute // a crashed worker's rows are picked up again after this
)

// Worker sends queued deliveries.
type Worker struct {
	db   *pgxpool.Pool
	sms  SMSSender
	push Pusher
	now  func() time.Time
}

func NewWorker(db *pgxpool.Pool, sms SMSSender, push Pusher, now func() time.Time) *Worker {
	if now == nil {
		now = time.Now
	}
	return &Worker{db: db, sms: sms, push: push, now: now}
}

// Run sends due deliveries every few seconds until ctx ends.
func (w *Worker) Run(ctx context.Context, every time.Duration) {
	t := time.NewTicker(every)
	defer t.Stop()
	for {
		for {
			n, err := w.RunOnce(ctx)
			if err != nil && ctx.Err() == nil {
				slog.Error("notify: delivery run", "err", err)
			}
			if n < batchSize || err != nil {
				break
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

type job struct {
	id       int64
	channel  string
	attempts int
	userID   string
	kind     string
	title    string
	body     string
	data     map[string]string
}

// RunOnce claims and sends one batch. It returns how many it claimed.
func (w *Worker) RunOnce(ctx context.Context) (int, error) {
	now := w.now()
	rows, err := w.db.Query(ctx, `
		WITH due AS (
			SELECT id FROM notification_deliveries
			WHERE status IN ('pending', 'sending') AND next_at <= $1
			ORDER BY next_at LIMIT $2
			FOR UPDATE SKIP LOCKED
		)
		UPDATE notification_deliveries d SET status = 'sending', attempts = d.attempts + 1, next_at = $1 + $3::interval
		FROM due, notifications n
		WHERE d.id = due.id AND n.id = d.notification_id
		RETURNING d.id, d.channel::text, d.attempts, n.user_id, n.kind, n.title, n.body, n.data`,
		now, batchSize, fmt.Sprintf("%d seconds", int(claimFor.Seconds())))
	if err != nil {
		return 0, err
	}
	jobs, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (job, error) {
		var j job
		err := r.Scan(&j.id, &j.channel, &j.attempts, &j.userID, &j.kind, &j.title, &j.body, &j.data)
		return j, err
	})
	if err != nil {
		return 0, err
	}
	for _, j := range jobs {
		status, sendErr := w.send(ctx, j)
		if err := w.finish(ctx, j, status, sendErr); err != nil {
			return len(jobs), err
		}
	}
	return len(jobs), nil
}

// send returns the final status ("sent" or "skipped") or an error to retry.
func (w *Worker) send(ctx context.Context, j job) (string, error) {
	switch j.channel {
	case SMS:
		if w.sms == nil {
			return "skipped", nil
		}
		var phone *string
		if err := w.db.QueryRow(ctx, `SELECT phone FROM users WHERE id = $1`, j.userID).Scan(&phone); err != nil {
			return "", err
		}
		if phone == nil || *phone == "" {
			return "skipped", nil
		}
		text := j.data["_sms"]
		if text == "" {
			text = "Navid: " + j.title + ". " + j.body
		}
		sctx, cancel := context.WithTimeout(ctx, 20*time.Second)
		defer cancel()
		return "sent", w.sms.Send(sctx, *phone, text)

	case Push:
		if w.push == nil {
			return "skipped", nil
		}
		rows, err := w.db.Query(ctx, `SELECT fcm_token FROM device_tokens WHERE user_id = $1 ORDER BY last_seen_at DESC`, j.userID)
		if err != nil {
			return "", err
		}
		tokens, err := pgx.CollectRows(rows, pgx.RowTo[string])
		if err != nil {
			return "", err
		}
		if len(tokens) == 0 {
			return "skipped", nil
		}
		data := map[string]string{}
		for k, v := range j.data {
			if !strings.HasPrefix(k, "_") {
				data[k] = v
			}
		}
		data["kind"] = j.kind
		m := PushMessage{Title: j.title, Body: j.body, Data: data, Urgent: j.kind == KindUrgent || j.kind == KindConsult}
		var sent int
		var lastErr error
		for _, t := range tokens {
			pctx, cancel := context.WithTimeout(ctx, 15*time.Second)
			err := w.push.Push(pctx, t, m)
			cancel()
			switch {
			case err == nil:
				sent++
			case errors.Is(err, ErrBadToken):
				_, _ = w.db.Exec(ctx, `DELETE FROM device_tokens WHERE fcm_token = $1`, t)
			default:
				lastErr = err
			}
		}
		if sent > 0 {
			return "sent", nil
		}
		if lastErr == nil {
			return "skipped", nil // every token was stale
		}
		return "", lastErr

	default:
		// WhatsApp: the choice is stored, but there is no provider yet.
		return "skipped", nil
	}
}

func (w *Worker) finish(ctx context.Context, j job, status string, sendErr error) error {
	now := w.now()
	if sendErr == nil {
		_, err := w.db.Exec(ctx, `UPDATE notification_deliveries SET status = $2, sent_at = CASE WHEN $2 = 'sent' THEN $3::timestamptz END, last_error = NULL WHERE id = $1`,
			j.id, status, now)
		return err
	}
	slog.Warn("notify: delivery failed", "channel", j.channel, "attempt", j.attempts, "err", sendErr)
	next, final := "pending", j.attempts >= maxAttempts
	if final {
		next = "failed"
	}
	backoff := time.Duration(30<<min(j.attempts, 6)) * time.Second // 1m, 2m, 4m, 8m…
	_, err := w.db.Exec(ctx, `UPDATE notification_deliveries SET status = $2, next_at = $3, last_error = $4 WHERE id = $1`,
		j.id, next, now.Add(backoff), clip(sendErr.Error(), 300))
	return err
}

// ---------- small helpers ----------

var uuidRE = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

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
