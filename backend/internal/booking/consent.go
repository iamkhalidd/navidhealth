package booking

import (
	"context"
	"errors"
	"net/netip"
	"time"

	"github.com/jackc/pgx/v5"
)

// ConsentVersion is the consult consent text the app shows. Bump it when the
// text changes: patients then accept again before their next consult.
const ConsentVersion = "2026-11"

type ConsentInput struct {
	PatientID      string `json:"patient_id"` // empty: your own record
	RecordConsults bool   `json:"record_consults"`
	AINotes        bool   `json:"ai_notes"`
	ShareWithGP    bool   `json:"share_with_gp"`
	HelpResearch   bool   `json:"help_research"`
}

type Consent struct {
	ID             string    `json:"id"`
	PatientID      string    `json:"patient_id"`
	Version        string    `json:"version"`
	Current        bool      `json:"current"` // false: the text changed, ask again
	RecordConsults bool      `json:"record_consults"`
	AINotes        bool      `json:"ai_notes"`
	ShareWithGP    bool      `json:"share_with_gp"`
	HelpResearch   bool      `json:"help_research"`
	AcceptedAt     time.Time `json:"accepted_at"`
}

var errNoConsent = e(404, "no_consent", "No consent on file yet.")

func scanConsent(row pgx.Row) (*Consent, error) {
	var c Consent
	err := row.Scan(&c.ID, &c.PatientID, &c.Version, &c.RecordConsults, &c.AINotes, &c.ShareWithGP, &c.HelpResearch, &c.AcceptedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errNoConsent
	}
	if err != nil {
		return nil, err
	}
	c.Current = c.Version == ConsentVersion
	c.AcceptedAt = c.AcceptedAt.UTC()
	return &c, nil
}

const consentCols = `id, patient_id, version, record_consults, ai_notes, share_with_gp, help_research, accepted_at`

// GiveConsent records the patient's (or guardian's) answers. Each answer set
// is kept; the latest one counts.
func (s *Service) GiveConsent(ctx context.Context, userID string, in ConsentInput, ip netip.Addr) (*Consent, error) {
	var out *Consent
	err := s.tx(ctx, func(tx pgx.Tx) error {
		pid, err := s.pickPatient(ctx, tx, userID, in.PatientID)
		if err != nil {
			return err
		}
		var addr *netip.Addr
		if ip.IsValid() {
			addr = &ip
		}
		out, err = scanConsent(tx.QueryRow(ctx, `
			INSERT INTO consents (patient_id, given_by, version, record_consults, ai_notes, share_with_gp, help_research, accepted_at, ip)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING `+consentCols,
			pid, userID, ConsentVersion, in.RecordConsults, in.AINotes, in.ShareWithGP, in.HelpResearch, s.now(), addr))
		return err
	})
	return out, err
}

// CurrentConsent is the latest answer set for a patient on the account.
func (s *Service) CurrentConsent(ctx context.Context, userID, patientID string) (*Consent, error) {
	var out *Consent
	err := s.tx(ctx, func(tx pgx.Tx) error {
		pid, err := s.pickPatient(ctx, tx, userID, patientID)
		if err != nil {
			return err
		}
		out, err = scanConsent(tx.QueryRow(ctx, `SELECT `+consentCols+` FROM consents WHERE patient_id = $1 ORDER BY accepted_at DESC LIMIT 1`, pid))
		return err
	})
	return out, err
}
