package clinical

import (
	"context"
	"errors"
	"fmt"
	"net/netip"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
	"github.com/navid/backend/internal/realtime"
)

// ---------- escalation ----------

type EscalateInput struct {
	Urgency      string   `json:"urgency"` // now, same_day, referral
	Reasons      []string `json:"reasons"`
	Note         string   `json:"note"`
	FacilityID   string   `json:"facility_id"`
	SendSummary  bool     `json:"send_summary"`  // SMS the patient where to go
	AlertContact bool     `json:"alert_contact"` // stored; no emergency-contact field yet
	StayOnCall   bool     `json:"stay_on_call"`
}

type Facility struct {
	ID     string  `json:"id"`
	Name   string  `json:"name"`
	Detail *string `json:"detail"`
	Phone  *string `json:"phone"`
	Area   *string `json:"area"`
}

type Escalation struct {
	ID           string    `json:"id"`
	ConsultID    string    `json:"consult_id"`
	Urgency      string    `json:"urgency"`
	Reasons      []string  `json:"reasons"`
	Note         string    `json:"note"`
	Facility     *Facility `json:"facility"`
	SendSummary  bool      `json:"send_summary"`
	AlertContact bool      `json:"alert_contact"`
	StayOnCall   bool      `json:"stay_on_call"`
	CreatedAt    time.Time `json:"created_at"`
}

var (
	errUrgency     = e(400, "bad_urgency", "Choose how urgent: now, same day or referral.")
	errReasons     = e(400, "reasons_needed", "Pick at least one reason.")
	errFacility    = e(400, "unknown_facility", "We couldn't find that facility.")
	errEscalateNow = e(409, "escalate_closed", "You can escalate during the consult or before the note is signed.")
)

var urgencyText = map[string]string{
	"now":      "Go to the nearest emergency department now.",
	"same_day": "Please be seen in person today.",
	"referral": "Your doctor is referring you for an in-person visit.",
}

func (s *Service) Facilities(ctx context.Context, area string) ([]Facility, error) {
	rows, err := s.db.Query(ctx, `SELECT id, name, detail, phone, area FROM facilities
		WHERE $1 = '' OR lower(area) = lower($1) ORDER BY name LIMIT 100`, clip(area, 80))
	if err != nil {
		return nil, err
	}
	out, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Facility, error) {
		var f Facility
		return f, r.Scan(&f.ID, &f.Name, &f.Detail, &f.Phone, &f.Area)
	})
	if out == nil {
		out = []Facility{}
	}
	return out, err
}

func loadFacility(ctx context.Context, q querier, id string) (*Facility, error) {
	var f Facility
	err := q.QueryRow(ctx, `SELECT id, name, detail, phone, area FROM facilities WHERE id = $1`, id).
		Scan(&f.ID, &f.Name, &f.Detail, &f.Phone, &f.Area)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errFacility
	}
	return &f, err
}

// Escalate records that the patient needs in-person care.
func (s *Service) Escalate(ctx context.Context, doctorID, consultID string, in EscalateInput, ip netip.Addr) (*Escalation, error) {
	if _, ok := urgencyText[in.Urgency]; !ok {
		return nil, errUrgency
	}
	reasons, err := cleanList(in.Reasons)
	if err != nil {
		return nil, err
	}
	if len(reasons) == 0 {
		return nil, errReasons
	}
	in.FacilityID = strings.TrimSpace(in.FacilityID)
	if in.FacilityID != "" && !uuidRE.MatchString(in.FacilityID) {
		return nil, errFacility
	}
	var out *Escalation
	err = s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.doctorConsult(ctx, tx, doctorID, consultID, true)
		if err != nil {
			return err
		}
		if !rxOpen(c.Status) {
			return errEscalateNow
		}
		out = &Escalation{ConsultID: c.ID, Urgency: in.Urgency, Reasons: reasons, Note: clip(in.Note, maxNoteField),
			SendSummary: in.SendSummary, AlertContact: in.AlertContact, StayOnCall: in.StayOnCall}
		if in.FacilityID != "" {
			if out.Facility, err = loadFacility(ctx, tx, in.FacilityID); err != nil {
				return err
			}
		}
		if err := tx.QueryRow(ctx, `
			INSERT INTO escalations (consult_id, doctor_id, urgency, reasons, note, facility_id, send_summary, alert_contact, stay_on_call, created_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) RETURNING id, created_at`,
			c.ID, doctorID, in.Urgency, reasons, out.Note, nullUUID(in.FacilityID), in.SendSummary, in.AlertContact,
			in.StayOnCall, s.now()).Scan(&out.ID, &out.CreatedAt); err != nil {
			return err
		}
		out.CreatedAt = out.CreatedAt.UTC()
		if err := logAccess(ctx, tx, doctorID, "doctor", c.PatientID, "chart", "decision", "escalation", out.ID, ip); err != nil {
			return err
		}
		if err := realtime.Publish(ctx, tx, c.everyone(), realtime.Escalated,
			map[string]string{"consult_id": c.ID, "escalation_id": out.ID, "urgency": in.Urgency}); err != nil {
			return err
		}
		if !in.SendSummary {
			return nil
		}
		// Where to go, not why: alerts and SMS aren't private.
		msg := urgencyText[in.Urgency]
		if f := out.Facility; f != nil {
			msg += " " + f.Name
			if f.Detail != nil {
				msg += ", " + *f.Detail
			}
			if f.Phone != nil {
				msg += ". Tel " + *f.Phone
			}
			msg += "."
		}
		kind := notify.KindUrgent
		if in.Urgency == "referral" {
			kind = notify.KindConsult
		}
		for _, u := range uniq(c.patientSide()) {
			if _, err := notify.Add(ctx, tx, u, notify.Notice{
				Kind:  kind,
				Title: "Advice from " + c.DoctorTitle + " " + c.DoctorName,
				Body:  msg,
				SMS:   "Navid: " + msg,
				Route: "/consult/" + c.ID + "/summary",
				Data:  map[string]string{"consult_id": c.ID, "escalation_id": out.ID},
			}); err != nil {
				return err
			}
		}
		return nil
	})
	return out, err
}

func (s *Service) latestEscalation(ctx context.Context, q querier, consultID string) (*Escalation, error) {
	var es Escalation
	var facilityID *string
	err := q.QueryRow(ctx, `SELECT id, consult_id, urgency::text, reasons, note, facility_id, send_summary, alert_contact,
		stay_on_call, created_at FROM escalations WHERE consult_id = $1 ORDER BY created_at DESC LIMIT 1`, consultID).
		Scan(&es.ID, &es.ConsultID, &es.Urgency, &es.Reasons, &es.Note, &facilityID, &es.SendSummary, &es.AlertContact,
			&es.StayOnCall, &es.CreatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	es.CreatedAt = es.CreatedAt.UTC()
	if facilityID != nil {
		if es.Facility, err = loadFacility(ctx, q, *facilityID); err != nil {
			return nil, err
		}
	}
	return &es, nil
}

// ---------- the patient's visit summary ----------

// Summary is what the patient reads after the doctor signs. The subjective
// and objective parts of the note stay with the doctor.
type Summary struct {
	ConsultID     string          `json:"consult_id"`
	PatientName   string          `json:"patient_name"`
	Doctor        string          `json:"doctor"`
	Folio         string          `json:"folio_number"`
	Mode          string          `json:"mode"`
	Date          time.Time       `json:"date"`
	SignedAt      time.Time       `json:"signed_at"`
	Assessment    string          `json:"assessment"`
	Plan          string          `json:"plan"`
	ICD10         []string        `json:"icd10_codes"`
	Advice        []string        `json:"advice"`
	FollowUp      *string         `json:"follow_up"`
	WarningSigns  *string         `json:"warning_signs"`
	Prescriptions []*Prescription `json:"prescriptions"`
	Escalation    *Escalation     `json:"escalation"`
}

func (s *Service) VisitSummary(ctx context.Context, userID, consultID string) (*Summary, error) {
	var out *Summary
	err := s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.patientConsult(ctx, tx, userID, consultID)
		if err != nil {
			return err
		}
		n, err := loadNote(ctx, tx, c.ID, false)
		if err != nil {
			return err
		}
		if !n.Signed {
			return errNoSummary
		}
		out = &Summary{
			ConsultID: c.ID, PatientName: c.PatientName, Doctor: c.DoctorTitle + " " + c.DoctorName, Folio: c.Folio,
			Mode: c.Mode, Date: c.Start.UTC(), SignedAt: *n.SignedAt, Assessment: n.Assessment, Plan: n.Plan,
			ICD10: n.ICD10, Advice: n.Advice, FollowUp: n.FollowUp, WarningSigns: n.WarningSigns,
		}
		if out.Prescriptions, err = s.listRx(ctx, tx, `p.consult_id = $1`, false, c.ID); err != nil {
			return err
		}
		out.Escalation, err = s.latestEscalation(ctx, tx, c.ID)
		if out.Escalation != nil {
			out.Escalation.Note = "" // the doctor's working note
		}
		return err
	})
	return out, err
}

// ---------- pharmacy ----------

// PharmacyView is what a pharmacist sees for a code: enough to dispense,
// nothing of the patient's history.
type PharmacyView struct {
	Code        string     `json:"code"`
	Status      string     `json:"status"`
	PatientName string     `json:"patient_name"`
	Doctor      string     `json:"doctor"`
	Folio       string     `json:"folio_number"`
	SignedAt    time.Time  `json:"signed_at"`
	ValidUntil  time.Time  `json:"valid_until"`
	UsedAt      *time.Time `json:"used_at"`
	UsedHere    bool       `json:"used_here"`
	Items       []RxLine   `json:"items"`
}

// pharmacyOf is the active pharmacy the pharmacist works at.
func pharmacyOf(ctx context.Context, q querier, userID string) (id, name string, err error) {
	err = q.QueryRow(ctx, `SELECT p.id, p.name FROM partner_staff s JOIN partners p ON p.id = s.partner_id
		WHERE s.user_id = $1 AND p.type = 'pharmacy' AND p.status = 'active' ORDER BY p.name LIMIT 1`, userID).Scan(&id, &name)
	if errors.Is(err, pgx.ErrNoRows) {
		err = errNotPharmacy
	}
	return
}

func (s *Service) pharmacyLookup(ctx context.Context, tx pgx.Tx, userID, pharmacyID, code string, lock bool) (*PharmacyView, string, string, error) {
	code = NormalizeCode(code)
	if code == "" {
		return nil, "", "", errRxNotFound
	}
	sql := `SELECT p.id, p.patient_id, p.used_by FROM prescriptions p WHERE p.code = $1`
	if lock {
		sql += ` FOR UPDATE`
	}
	var id, patientID string
	var usedBy *string
	if err := tx.QueryRow(ctx, sql, code).Scan(&id, &patientID, &usedBy); errors.Is(err, pgx.ErrNoRows) {
		return nil, "", "", errRxNotFound
	} else if err != nil {
		return nil, "", "", err
	}
	p, err := s.scanRx(ctx, tx, tx.QueryRow(ctx, rxSelect+` WHERE p.id = $1`, id), false)
	if err != nil {
		return nil, "", "", err
	}
	var folio string
	if err := tx.QueryRow(ctx, `SELECT d.folio_number FROM prescriptions p JOIN doctors d ON d.user_id = p.doctor_id
		WHERE p.id = $1`, id).Scan(&folio); err != nil {
		return nil, "", "", err
	}
	v := &PharmacyView{Code: p.Code, Status: p.Status, PatientName: p.PatientName, Doctor: p.DoctorName, Folio: folio,
		SignedAt: p.SignedAt, ValidUntil: p.ValidUntil, UsedAt: p.UsedAt, Items: p.Items,
		UsedHere: usedBy != nil && *usedBy == pharmacyID}
	return v, id, patientID, nil
}

// CheckCode is the pharmacist typing in the code the patient shows.
func (s *Service) CheckCode(ctx context.Context, userID, code string, ip netip.Addr) (*PharmacyView, error) {
	var out *PharmacyView
	err := s.tx(ctx, func(tx pgx.Tx) error {
		pharmacyID, _, err := pharmacyOf(ctx, tx, userID)
		if err != nil {
			return err
		}
		v, id, patientID, err := s.pharmacyLookup(ctx, tx, userID, pharmacyID, code, false)
		if err != nil {
			return err
		}
		out = v
		return logAccess(ctx, tx, userID, "pharmacist", patientID, "partner", "view", "prescription", id, ip)
	})
	return out, err
}

// Dispense marks the prescription used. It works once.
func (s *Service) Dispense(ctx context.Context, userID, code string, ip netip.Addr) (*PharmacyView, error) {
	var out *PharmacyView
	var pharmacy string
	err := s.tx(ctx, func(tx pgx.Tx) error {
		pharmacyID, name, err := pharmacyOf(ctx, tx, userID)
		if err != nil {
			return err
		}
		pharmacy = name
		v, id, patientID, err := s.pharmacyLookup(ctx, tx, userID, pharmacyID, code, true)
		if err != nil {
			return err
		}
		switch v.Status {
		case "used":
			return errRxUsed
		case "expired":
			return errRxExpired
		case "cancelled":
			return errRxCancelled
		}
		now := s.now()
		tag, err := tx.Exec(ctx, `UPDATE prescriptions SET status = 'used', used_at = $2, used_by = $3
			WHERE id = $1 AND status = 'valid' AND valid_until > $2`, id, now, pharmacyID)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return errRxExpired
		}
		if err := logAccess(ctx, tx, userID, "pharmacist", patientID, "partner", "change", "prescription", id, ip); err != nil {
			return err
		}
		var bookedBy, patientUser *string
		if err := tx.QueryRow(ctx, `SELECT coalesce(c.booked_by, pt.user_id), pt.user_id FROM prescriptions p
			JOIN patients pt ON pt.id = p.patient_id LEFT JOIN consults c ON c.id = p.consult_id WHERE p.id = $1`, id).
			Scan(&bookedBy, &patientUser); err != nil {
			return err
		}
		var to []string
		for _, u := range []*string{bookedBy, patientUser} {
			if u != nil && (len(to) == 0 || to[0] != *u) {
				to = append(to, *u)
			}
		}
		if err := realtime.Publish(ctx, tx, to, realtime.PrescriptionUsed, map[string]string{"prescription_id": id}); err != nil {
			return err
		}
		for _, u := range to {
			if _, err := notify.Add(ctx, tx, u, notify.Notice{
				Kind:      notify.KindRx,
				Title:     "Prescription dispensed",
				Body:      fmt.Sprintf("%s was dispensed at %s. If this wasn't you, contact Navid support.", v.Code, pharmacy),
				SMS:       fmt.Sprintf("Navid: your prescription %s was dispensed at %s. If this wasn't you, contact Navid support.", v.Code, pharmacy),
				Route:     "/health/prescriptions",
				Data:      map[string]string{"prescription_id": id},
				DedupeKey: "rx:" + id + ":dispensed",
			}); err != nil {
				return err
			}
		}
		u := now.UTC()
		v.Status, v.UsedAt, v.UsedHere = "used", &u, true
		out = v
		return nil
	})
	return out, err
}
