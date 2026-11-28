package privacy

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/notify"
)

// Grace is how long a deletion can be undone before the account is closed.
const Grace = 30 * 24 * time.Hour

var (
	errPending    = e(http.StatusConflict, "deletion_pending", "This account is already set to be deleted.")
	errNotPending = e(http.StatusConflict, "not_pending", "This account isn't set to be deleted.")
	errUpcoming   = e(http.StatusConflict, "visit_upcoming", "You have a visit coming up. Cancel it or wait until it's over, then delete your account.")
	errGone       = e(http.StatusUnauthorized, "session_ended", "Please sign in again.")
)

// Deletion is where an account stands on the way to being deleted.
type Deletion struct {
	Status      string     `json:"status"` // active, deletion_pending
	RequestedAt *time.Time `json:"requested_at"`
	CloseOn     *time.Time `json:"close_on"`
	Visits      []Brief    `json:"upcoming_visits"`  // these must be over or cancelled first
	Children    []Brief    `json:"children_closing"` // family members whose records close too
	Keeps       []string   `json:"we_keep"`
	Removes     []string   `json:"we_remove"`
}

type Brief struct {
	ID    string     `json:"id"`
	Name  string     `json:"name"`
	Start *time.Time `json:"start,omitempty"`
}

var (
	keeps = []string{
		"Visit notes, prescriptions, lab results and messages, as the law asks health services to keep them",
		"Payments and receipts, for tax records",
		"The log of who opened your record",
	}
	removes = []string{
		"Your phone number and sign-in",
		"Your reminders, settings and notifications",
		"Family links and invites",
		"Copies of your record you downloaded from us",
	}
)

// DeletionStatus says whether deletion is under way and what is in its way.
func (s *Service) DeletionStatus(ctx context.Context, userID string) (*Deletion, error) {
	d := &Deletion{Keeps: keeps, Removes: removes}
	err := s.db.QueryRow(ctx, `SELECT status::text, deletion_requested_at FROM users WHERE id = $1 AND role = 'patient'`, userID).
		Scan(&d.Status, &d.RequestedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errGone
	}
	if err != nil {
		return nil, err
	}
	if d.Status != "active" && d.Status != "deletion_pending" {
		return nil, errGone
	}
	if d.RequestedAt != nil {
		t := d.RequestedAt.UTC()
		c := t.Add(Grace)
		d.RequestedAt, d.CloseOn = &t, &c
	}
	if d.Visits, err = upcoming(ctx, s.db, userID, s.now()); err != nil {
		return nil, err
	}
	if d.Children, err = closingChildren(ctx, s.db, userID); err != nil {
		return nil, err
	}
	return d, nil
}

// SendDeleteCode texts the confirmation code.
func (s *Service) SendDeleteCode(ctx context.Context, userID string) (*auth.CodeSent, error) {
	if err := s.canDelete(ctx, userID); err != nil {
		return nil, err
	}
	return s.codes.SendDeleteCode(ctx, userID)
}

func (s *Service) canDelete(ctx context.Context, userID string) error {
	var status string
	err := s.db.QueryRow(ctx, `SELECT status::text FROM users WHERE id = $1 AND role = 'patient'`, userID).Scan(&status)
	if errors.Is(err, pgx.ErrNoRows) {
		return errGone
	}
	if err != nil {
		return err
	}
	switch status {
	case "active":
	case "deletion_pending":
		return errPending
	default:
		return errGone
	}
	v, err := upcoming(ctx, s.db, userID, s.now())
	if err != nil {
		return err
	}
	if len(v) > 0 {
		return errUpcoming
	}
	return nil
}

// RequestDeletion starts the 30 days. Other devices are signed out; this one
// stays signed in so the person can change their mind.
func (s *Service) RequestDeletion(ctx context.Context, userID, sessionID, code string) (*Deletion, error) {
	if err := s.canDelete(ctx, userID); err != nil {
		return nil, err
	}
	if err := s.codes.CheckDeleteCode(ctx, userID, code); err != nil {
		return nil, err
	}
	now := s.now()
	err := s.tx(ctx, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx, `UPDATE users SET status = 'deletion_pending', deletion_requested_at = $2, updated_at = $2
			WHERE id = $1 AND status = 'active'`, userID, now)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return errPending
		}
		// A visit booked between the check and now would block the close; check again under the update.
		v, err := upcoming(ctx, tx, userID, now)
		if err != nil {
			return err
		}
		if len(v) > 0 {
			return errUpcoming
		}
		if _, err := tx.Exec(ctx, `UPDATE sessions SET revoked_at = $3 WHERE user_id = $1 AND id::text <> $2 AND revoked_at IS NULL`,
			userID, sessionID, now); err != nil {
			return err
		}
		when := now.Add(Grace).In(lagos).Format("2 January 2006")
		_, err = notify.Add(ctx, tx, userID, notify.Notice{
			Kind:      notify.KindAccount,
			Title:     "Your account will be deleted",
			Body:      "We'll close your account on " + when + ". Changed your mind? Open Privacy and tap Keep my account.",
			Route:     "/profile/privacy/delete",
			SMS:       "Navid: your account will be deleted on " + when + ". If this wasn't you, sign in now and tap Keep my account.",
			DedupeKey: "delete-requested:" + userID + ":" + now.UTC().Format(time.RFC3339),
		})
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.DeletionStatus(ctx, userID)
}

// KeepAccount undoes a deletion inside the 30 days.
func (s *Service) KeepAccount(ctx context.Context, userID string) (*Deletion, error) {
	err := s.tx(ctx, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx, `UPDATE users SET status = 'active', deletion_requested_at = NULL, updated_at = $2
			WHERE id = $1 AND status = 'deletion_pending' AND role = 'patient'`, userID, s.now())
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return errNotPending
		}
		_, err = notify.Add(ctx, tx, userID, notify.Notice{
			Kind:      notify.KindAccount,
			Title:     "Your account is kept",
			Body:      "You stopped the deletion. Everything stays as it was.",
			Route:     "/profile/privacy",
			SMS:       "Navid: you stopped your account deletion. If this wasn't you, contact support.",
			DedupeKey: "delete-undone:" + userID + ":" + s.now().UTC().Format(time.RFC3339),
		})
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.DeletionStatus(ctx, userID)
}

// records the user's deletion would close: their own and children with no other guardian.
const closingSQL = `
	SELECT id FROM patients WHERE user_id = $1 AND closed_at IS NULL
	UNION
	SELECT c.id FROM patient_guardians g
	JOIN patients me ON me.id = g.guardian_id AND me.user_id = $1
	JOIN patients c ON c.id = g.patient_id AND c.user_id IS NULL AND c.closed_at IS NULL
	WHERE g.revoked_at IS NULL
	  AND NOT EXISTS (
	    SELECT 1 FROM patient_guardians o
	    JOIN patients op ON op.id = o.guardian_id
	    JOIN users ou ON ou.id = op.user_id AND ou.status = 'active'
	    WHERE o.patient_id = c.id AND o.guardian_id <> me.id AND o.revoked_at IS NULL)`

func upcoming(ctx context.Context, q querier, userID string, now time.Time) ([]Brief, error) {
	rows, err := q.Query(ctx, `
		SELECT c.id, p.full_name, lower(c.during)
		FROM consults c JOIN patients p ON p.id = c.patient_id
		WHERE c.patient_id IN (`+closingSQL+`)
		  AND (c.status IN ('waiting', 'in_progress') OR (c.status = 'booked' AND upper(c.during) > $2))
		ORDER BY lower(c.during)`, userID, now)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (Brief, error) {
		var b Brief
		var t time.Time
		err := r.Scan(&b.ID, &b.Name, &t)
		t = t.UTC()
		b.Start = &t
		return b, err
	})
}

func closingChildren(ctx context.Context, q querier, userID string) ([]Brief, error) {
	rows, err := q.Query(ctx, `SELECT p.id, p.full_name FROM patients p
		WHERE p.id IN (`+closingSQL+`) AND p.user_id IS NULL ORDER BY p.full_name`, userID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (Brief, error) {
		var b Brief
		return b, r.Scan(&b.ID, &b.Name)
	})
}

// RunClosures closes accounts past their 30 days every tick until ctx ends.
func (s *Service) RunClosures(ctx context.Context, every time.Duration) {
	t := time.NewTicker(every)
	defer t.Stop()
	for {
		if n, err := s.CloseAccounts(ctx); err != nil {
			slog.Error("account closures", "err", err)
		} else if n > 0 {
			slog.Info("accounts closed", "count", n)
		}
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

// CloseAccounts closes accounts whose 30 days are up. One that still has a
// visit under way waits for the next run. It reports how many were closed.
func (s *Service) CloseAccounts(ctx context.Context) (int, error) {
	rows, err := s.db.Query(ctx, `SELECT id FROM users WHERE status = 'deletion_pending' AND deletion_requested_at <= $1
		ORDER BY deletion_requested_at LIMIT 100`, s.now().Add(-Grace))
	if err != nil {
		return 0, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return 0, err
	}
	closed := 0
	for _, id := range ids {
		ok, err := s.closeAccount(ctx, id)
		if err != nil {
			slog.Warn("account close failed", "user", id, "err", err)
			continue
		}
		if ok {
			closed++
		}
	}
	return closed, nil
}

func (s *Service) closeAccount(ctx context.Context, userID string) (bool, error) {
	var keys []string
	done := false
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var phone *string
		err := tx.QueryRow(ctx, `SELECT phone FROM users WHERE id = $1 AND status = 'deletion_pending' AND deletion_requested_at <= $2 FOR UPDATE`,
			userID, s.now().Add(-Grace)).Scan(&phone)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil // undone, or closed by another run
		}
		if err != nil {
			return err
		}
		v, err := upcoming(ctx, tx, userID, s.now())
		if err != nil || len(v) > 0 {
			return err
		}
		prows, err := tx.Query(ctx, closingSQL, userID)
		if err != nil {
			return err
		}
		pids, err := pgx.CollectRows(prows, pgx.RowTo[string])
		if err != nil {
			return err
		}

		krows, err := tx.Query(ctx, `
			WITH x AS (DELETE FROM data_exports WHERE user_id = $1 RETURNING file_id)
			DELETE FROM files f USING x WHERE f.id = x.file_id RETURNING f.storage_key`, userID)
		if err != nil {
			return err
		}
		if keys, err = pgx.CollectRows(krows, pgx.RowTo[string]); err != nil {
			return err
		}

		steps := []struct {
			sql  string
			args []any
		}{
			{`DELETE FROM sessions WHERE user_id = $1`, []any{userID}},
			{`DELETE FROM device_tokens WHERE user_id = $1`, []any{userID}},
			{`DELETE FROM user_settings WHERE user_id = $1`, []any{userID}},
			{`DELETE FROM notification_prefs WHERE user_id = $1`, []any{userID}},
			{`DELETE FROM notifications WHERE user_id = $1`, []any{userID}},
			{`DELETE FROM auth_challenges WHERE user_id = $1`, []any{userID}},
			{`DELETE FROM otp_codes WHERE phone = $1`, []any{phone}},
			{`DELETE FROM family_invites WHERE status = 'pending' AND (invited_by = $1 OR phone = $2
				OR guardian_id IN (SELECT id FROM patients WHERE user_id = $1))`, []any{userID, phone}},
			{`UPDATE patient_guardians SET revoked_at = $2 WHERE revoked_at IS NULL
				AND (patient_id = ANY($1) OR guardian_id = ANY($1))`, []any{pids, s.now()}},
			{`DELETE FROM reminders WHERE patient_id = ANY($1)`, []any{pids}},
			{`DELETE FROM medication_doses WHERE patient_id = ANY($1)`, []any{pids}},
			{`UPDATE patients SET user_id = NULL, closed_at = $2, updated_at = $2 WHERE id = ANY($1)`, []any{pids, s.now()}},
			{`UPDATE users SET status = 'deleted', phone = NULL, email = NULL, password_hash = NULL, totp_secret_enc = NULL, updated_at = $2
				WHERE id = $1`, []any{userID, s.now()}},
		}
		for _, st := range steps {
			if _, err := tx.Exec(ctx, st.sql, st.args...); err != nil {
				return err
			}
		}
		done = true
		return nil
	})
	if err != nil {
		return false, err
	}
	s.removeFiles(ctx, keys)
	return done, nil
}
