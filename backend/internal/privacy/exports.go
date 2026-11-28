package privacy

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/netip"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
)

const (
	exportKeep     = 7 * 24 * time.Hour
	exportsPerDay  = 3
	exportTries    = 3
	exportStale    = 10 * time.Minute // a running export older than this is tried again
	maxAccessLines = 2000
)

var (
	errExportBusy = e(http.StatusConflict, "export_in_progress", "We're already making a copy. We'll tell you when it's ready.")
	errExportMany = e(http.StatusTooManyRequests, "too_many_exports", "You can ask for 3 copies a day. Try again tomorrow.")
	errExportGone = e(http.StatusGone, "export_expired", "That copy has expired. Ask for a new one.")
	errFormat     = bad("bad_format", "Pick PDF or FHIR.")
)

// Export is one copy of a record the user asked for.
type Export struct {
	ID        string     `json:"id"`
	Format    string     `json:"format"` // pdf, fhir
	Status    string     `json:"status"` // queued, running, ready, failed, expired
	PatientID string     `json:"patient_id"`
	Patient   string     `json:"patient"`
	SizeBytes *int64     `json:"size_bytes"`
	CreatedAt time.Time  `json:"created_at"`
	ReadyAt   *time.Time `json:"ready_at"`
	ExpiresAt *time.Time `json:"expires_at"`
}

const exportCols = `x.id, x.format::text, CASE WHEN x.status = 'running' THEN 'queued' ELSE x.status::text END,
	x.patient_id, p.full_name, f.size_bytes, x.created_at, x.ready_at, x.expires_at`

func scanExport(r pgx.Row) (Export, error) {
	var x Export
	err := r.Scan(&x.ID, &x.Format, &x.Status, &x.PatientID, &x.Patient, &x.SizeBytes, &x.CreatedAt, &x.ReadyAt, &x.ExpiresAt)
	x.CreatedAt = x.CreatedAt.UTC()
	if x.ReadyAt != nil {
		t := x.ReadyAt.UTC()
		x.ReadyAt = &t
	}
	if x.ExpiresAt != nil {
		t := x.ExpiresAt.UTC()
		x.ExpiresAt = &t
	}
	if x.Status != "ready" {
		x.SizeBytes = nil
	}
	return x, err
}

// RequestExport queues a copy of the user's record, or a child's.
func (s *Service) RequestExport(ctx context.Context, userID, format, patientID string) (*Export, error) {
	if format != "pdf" && format != "fhir" {
		return nil, errFormat
	}
	var out Export
	err := s.tx(ctx, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext('export:' || $1))`, userID); err != nil {
			return err
		}
		pid, err := ownRecord(ctx, tx, userID, patientID)
		if err != nil {
			return err
		}
		var busy bool
		var recent int
		if err := tx.QueryRow(ctx, `
			SELECT count(*) FILTER (WHERE patient_id = $2 AND status IN ('queued', 'running')) > 0,
			       count(*) FILTER (WHERE created_at > $3)
			FROM data_exports WHERE user_id = $1`, userID, pid, s.now().Add(-24*time.Hour)).Scan(&busy, &recent); err != nil {
			return err
		}
		if busy {
			return errExportBusy
		}
		if recent >= exportsPerDay {
			return errExportMany
		}
		var id string
		if err := tx.QueryRow(ctx, `INSERT INTO data_exports (user_id, patient_id, format, created_at) VALUES ($1, $2, $3, $4) RETURNING id`,
			userID, pid, format, s.now()).Scan(&id); err != nil {
			return err
		}
		out, err = scanExport(tx.QueryRow(ctx, `SELECT `+exportCols+`
			FROM data_exports x JOIN patients p ON p.id = x.patient_id LEFT JOIN files f ON f.id = x.file_id
			WHERE x.id = $1`, id))
		return err
	})
	if err != nil {
		return nil, err
	}
	return &out, nil
}

// Exports lists the user's recent copies, newest first.
func (s *Service) Exports(ctx context.Context, userID string) ([]Export, error) {
	rows, err := s.db.Query(ctx, `SELECT `+exportCols+`
		FROM data_exports x JOIN patients p ON p.id = x.patient_id LEFT JOIN files f ON f.id = x.file_id
		WHERE x.user_id = $1 AND x.patient_id IS NOT NULL
		ORDER BY x.created_at DESC LIMIT 20`, userID)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (Export, error) { return scanExport(r) })
}

// File is a download ready to send.
type File struct {
	Name string
	Mime string
	Data []byte
}

// Download hands back a ready copy and notes the download in the access log.
func (s *Service) Download(ctx context.Context, userID, exportID string, ip netip.Addr) (*File, error) {
	if !uuidRE.MatchString(exportID) {
		return nil, errNotFound
	}
	var f File
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var status, format, key, pid, navid string
		var expires *time.Time
		err := tx.QueryRow(ctx, `
			SELECT x.status::text, x.format::text, coalesce(f.storage_key, ''), x.patient_id, p.navid_id, coalesce(f.mime, ''), x.expires_at
			FROM data_exports x JOIN patients p ON p.id = x.patient_id LEFT JOIN files f ON f.id = x.file_id
			WHERE x.id = $1 AND x.user_id = $2 FOR UPDATE OF x`, exportID, userID).
			Scan(&status, &format, &key, &pid, &navid, &f.Mime, &expires)
		if errors.Is(err, pgx.ErrNoRows) {
			return errNotFound
		}
		if err != nil {
			return err
		}
		if status == "expired" || (expires != nil && !expires.After(s.now())) {
			return errExportGone
		}
		if status != "ready" || key == "" {
			return e(http.StatusConflict, "export_not_ready", "That copy isn't ready yet.")
		}
		if f.Data, err = s.store.Get(ctx, key); err != nil {
			return fmt.Errorf("export %s: %w", exportID, err)
		}
		f.Name = "navid-record-" + navid + map[string]string{"pdf": ".pdf", "fhir": ".json"}[format]
		if _, err := tx.Exec(ctx, `UPDATE data_exports SET downloads = downloads + 1 WHERE id = $1`, exportID); err != nil {
			return err
		}
		return logAccess(ctx, tx, userID, "patient", pid, "chart", "export", "export", exportID, ip)
	})
	if err != nil {
		return nil, err
	}
	return &f, nil
}

// RunExports makes queued copies and clears expired ones every tick until ctx ends.
func (s *Service) RunExports(ctx context.Context, every time.Duration) {
	t := time.NewTicker(every)
	defer t.Stop()
	for {
		if n, err := s.MakeExports(ctx); err != nil {
			slog.Error("exports", "err", err)
		} else if n > 0 {
			slog.Info("exports made", "count", n)
		}
		if n, err := s.ExpireExports(ctx); err != nil {
			slog.Error("export expiry", "err", err)
		} else if n > 0 {
			slog.Info("exports expired", "count", n)
		}
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
	}
}

// MakeExports builds queued copies, a few per call. It reports how many are ready.
func (s *Service) MakeExports(ctx context.Context) (int, error) {
	if err := s.failStale(ctx); err != nil {
		return 0, err
	}
	made := 0
	for range 5 {
		var id, userID, pid, format string
		err := s.db.QueryRow(ctx, `
			UPDATE data_exports SET status = 'running', attempts = attempts + 1, started_at = $1
			WHERE id = (SELECT id FROM data_exports
			            WHERE patient_id IS NOT NULL AND attempts < $2
			              AND (status = 'queued' OR (status = 'running' AND started_at < $3))
			            ORDER BY created_at FOR UPDATE SKIP LOCKED LIMIT 1)
			RETURNING id, user_id, patient_id, format::text`, s.now(), exportTries, s.now().Add(-exportStale)).
			Scan(&id, &userID, &pid, &format)
		if errors.Is(err, pgx.ErrNoRows) {
			return made, nil
		}
		if err != nil {
			return made, err
		}
		if err := s.build(ctx, id, userID, pid, format); err != nil {
			slog.Warn("export failed", "export", id, "err", err)
			if err := s.buildFailed(ctx, id, userID, err); err != nil {
				return made, err
			}
			continue
		}
		made++
	}
	return made, nil
}

func (s *Service) build(ctx context.Context, id, userID, pid, format string) error {
	var own bool
	if err := s.db.QueryRow(ctx, `SELECT user_id IS NOT DISTINCT FROM $2::uuid FROM patients WHERE id = $1`, pid, userID).Scan(&own); err != nil {
		return err
	}
	r, err := collect(ctx, s.db, pid, own, s.now())
	if err != nil {
		return err
	}
	if r.Access, err = entries(ctx, s.db, pid, userID, 1<<62, maxAccessLines); err != nil {
		return err
	}
	var data []byte
	mime, ext := "application/pdf", "pdf"
	if format == "fhir" {
		mime, ext = "application/fhir+json", "json"
		if data, err = renderFHIR(r); err != nil {
			return err
		}
	} else {
		data = renderPDF(r)
	}
	key := "exports/" + id + "." + ext
	if err := s.store.Put(ctx, key, data); err != nil {
		return err
	}
	sum := sha256.Sum256(data)
	err = s.tx(ctx, func(tx pgx.Tx) error {
		var fileID string
		if err := tx.QueryRow(ctx, `
			INSERT INTO files (patient_id, uploaded_by, kind, storage_key, mime, size_bytes, sha256)
			VALUES ($1, $2, 'export', $3, $4, $5, $6)
			ON CONFLICT (storage_key) DO UPDATE SET size_bytes = EXCLUDED.size_bytes, sha256 = EXCLUDED.sha256
			RETURNING id`, pid, userID, key, mime, len(data), hex.EncodeToString(sum[:])).Scan(&fileID); err != nil {
			return err
		}
		tag, err := tx.Exec(ctx, `
			UPDATE data_exports SET status = 'ready', file_id = $2, ready_at = $3, expires_at = $4, error = NULL
			WHERE id = $1 AND status = 'running'`, id, fileID, s.now(), s.now().Add(exportKeep))
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return errors.New("export no longer running")
		}
		_, err = notify.Add(ctx, tx, userID, notify.Notice{
			Kind:      notify.KindAccount,
			Title:     "Your health record copy is ready",
			Body:      "Download it in Privacy within 7 days. Keep it safe: anyone who has it can read your health details.",
			Route:     "/profile/privacy",
			Data:      map[string]string{"export_id": id},
			SMS:       "Navid: the copy of your health record is ready. Open the app, go to Profile > Privacy > Download my data. It's there for 7 days.",
			DedupeKey: "export-ready:" + id,
		})
		return err
	})
	if err != nil {
		_ = s.store.Delete(context.WithoutCancel(ctx), key)
	}
	return err
}

// buildFailed puts the copy back in the queue, or gives up after the last try.
func (s *Service) buildFailed(ctx context.Context, id, userID string, cause error) error {
	return s.tx(ctx, func(tx pgx.Tx) error {
		var status string
		err := tx.QueryRow(ctx, `
			UPDATE data_exports SET status = CASE WHEN attempts >= $2 THEN 'failed' ELSE 'queued' END::job_status, error = $3
			WHERE id = $1 AND status = 'running' RETURNING status::text`, id, exportTries, truncate(cause.Error(), 500)).Scan(&status)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		if err != nil || status != "failed" {
			return err
		}
		return exportFailedNotice(ctx, tx, userID, id)
	})
}

// failStale gives up on copies whose last try died mid-way.
func (s *Service) failStale(ctx context.Context) error {
	return s.tx(ctx, func(tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `
			UPDATE data_exports SET status = 'failed', error = coalesce(error, 'stopped while running')
			WHERE status = 'running' AND started_at < $1 AND attempts >= $2
			RETURNING id, user_id`, s.now().Add(-exportStale), exportTries)
		if err != nil {
			return err
		}
		type pair struct{ id, user string }
		list, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (pair, error) {
			var p pair
			return p, r.Scan(&p.id, &p.user)
		})
		if err != nil {
			return err
		}
		for _, p := range list {
			if err := exportFailedNotice(ctx, tx, p.user, p.id); err != nil {
				return err
			}
		}
		return nil
	})
}

func exportFailedNotice(ctx context.Context, q notify.DB, userID, id string) error {
	_, err := notify.Add(ctx, q, userID, notify.Notice{
		Kind:      notify.KindAccount,
		Title:     "We couldn't make your record copy",
		Body:      "Something went wrong on our side. Please ask for it again in Privacy.",
		Route:     "/profile/privacy",
		Data:      map[string]string{"export_id": id},
		NoSMS:     true,
		DedupeKey: "export-failed:" + id,
	})
	return err
}

// ExpireExports deletes copies past their 7 days. It reports how many.
func (s *Service) ExpireExports(ctx context.Context) (int, error) {
	rows, err := s.db.Query(ctx, `
		WITH x AS (
			UPDATE data_exports d SET status = 'expired', file_id = NULL
			FROM (SELECT id, file_id FROM data_exports WHERE status = 'ready' AND expires_at <= $1 FOR UPDATE) old
			WHERE d.id = old.id
			RETURNING old.file_id)
		DELETE FROM files f USING x WHERE f.id = x.file_id RETURNING f.storage_key`, s.now())
	if err != nil {
		return 0, err
	}
	keys, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return 0, err
	}
	s.removeFiles(ctx, keys)
	return len(keys), nil
}

func (s *Service) removeFiles(ctx context.Context, keys []string) {
	for _, k := range keys {
		if err := s.store.Delete(context.WithoutCancel(ctx), k); err != nil {
			slog.Warn("file delete failed", "key", k, "err", err)
		}
	}
}

func truncate(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n]
}
