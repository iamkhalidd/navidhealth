package records

import (
	"context"
	"encoding/json"
	"errors"

	"github.com/jackc/pgx/v5"
)

type TodayMed struct {
	ItemID       string  `json:"item_id"`
	PatientID    string  `json:"patient_id"`
	DrugName     string  `json:"drug_name"`
	Dose         string  `json:"dose"`
	Frequency    string  `json:"frequency"`
	TimesPerDay  *int    `json:"times_per_day"`
	Instructions *string `json:"instructions"`
	DoctorName   string  `json:"doctor_name"`
	Day          int     `json:"day"` // day N of
	Days         int     `json:"days"`
	Taken        bool    `json:"taken"`
}

// activeItems: items on a valid or dispensed prescription whose course covers
// the Lagos date $2. $1 is the patient.
const activeItems = `
	SELECT i.id, rx.patient_id, i.drug_name, i.dose, i.frequency, i.times_per_day, i.instructions, d.full_name,
	       ($2::date - (rx.signed_at AT TIME ZONE 'Africa/Lagos')::date) + 1, i.duration_days,
	       EXISTS (SELECT 1 FROM medication_doses m WHERE m.item_id = i.id AND m.taken_on = $2::date)
	FROM prescription_items i
	JOIN prescriptions rx ON rx.id = i.prescription_id
	JOIN doctors d ON d.user_id = rx.doctor_id
	WHERE rx.patient_id = $1 AND rx.status IN ('valid', 'used')
	  AND (rx.signed_at AT TIME ZONE 'Africa/Lagos')::date <= $2::date
	  AND (rx.signed_at AT TIME ZONE 'Africa/Lagos')::date + i.duration_days > $2::date`

func scanMed(r pgx.CollectableRow) (TodayMed, error) {
	var m TodayMed
	err := r.Scan(&m.ItemID, &m.PatientID, &m.DrugName, &m.Dose, &m.Frequency, &m.TimesPerDay, &m.Instructions,
		&m.DoctorName, &m.Day, &m.Days, &m.Taken)
	m.DoctorName = "Dr. " + m.DoctorName
	return m, err
}

func (s *Service) TodayMeds(ctx context.Context, userID, patientID string) ([]TodayMed, error) {
	pid, err := patientFor(ctx, s.db, userID, patientID)
	if err != nil {
		return nil, err
	}
	rows, err := s.db.Query(ctx, activeItems+` ORDER BY rx.signed_at, i.position NULLS LAST, i.drug_name`, pid, day(s.now()))
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scanMed)
}

// SetTaken ticks (or unticks) a medicine for today.
func (s *Service) SetTaken(ctx context.Context, userID, itemID string, taken bool) (*TodayMed, error) {
	if !uuidRE.MatchString(itemID) {
		return nil, errNotFound
	}
	today := day(s.now())
	var out TodayMed
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var pid string
		err := tx.QueryRow(ctx, `SELECT rx.patient_id FROM prescription_items i JOIN prescriptions rx ON rx.id = i.prescription_id
			WHERE i.id = $2 AND rx.patient_id IN (`+mine+`)`, userID, itemID).Scan(&pid)
		if errors.Is(err, pgx.ErrNoRows) {
			return errNotFound
		}
		if err != nil {
			return err
		}
		rows, err := tx.Query(ctx, activeItems+` AND i.id = $3`, pid, today, itemID)
		if err != nil {
			return err
		}
		meds, err := pgx.CollectRows(rows, scanMed)
		if err != nil {
			return err
		}
		if len(meds) == 0 {
			return e(409, "not_today", "This medicine isn't on today's list. The course may have finished.")
		}
		if taken {
			_, err = tx.Exec(ctx, `INSERT INTO medication_doses (patient_id, item_id, taken_on, taken_at) VALUES ($1, $2, $3, $4)
				ON CONFLICT (item_id, taken_on) DO NOTHING`, pid, itemID, today, s.now())
		} else {
			_, err = tx.Exec(ctx, `DELETE FROM medication_doses WHERE item_id = $1 AND taken_on = $2`, itemID, today)
		}
		out = meds[0]
		out.Taken = taken
		return err
	})
	return &out, err
}

// ---------- app settings ----------

const maxSettings = 4096

var settingKeys = map[string]bool{"display": true, "data_saver": true, "privacy": true}

func (s *Service) Settings(ctx context.Context, userID string) (map[string]json.RawMessage, error) {
	var raw []byte
	err := s.db.QueryRow(ctx, `SELECT settings FROM user_settings WHERE user_id = $1`, userID).Scan(&raw)
	if errors.Is(err, pgx.ErrNoRows) {
		return map[string]json.RawMessage{}, nil
	}
	if err != nil {
		return nil, err
	}
	out := map[string]json.RawMessage{}
	return out, json.Unmarshal(raw, &out)
}

// SetSettings merges the given top-level keys into what's saved. A null value removes a key.
func (s *Service) SetSettings(ctx context.Context, userID string, in map[string]json.RawMessage) (map[string]json.RawMessage, error) {
	if len(in) == 0 {
		return nil, bad("bad_settings", "Send at least one setting.")
	}
	drop := []string{} // never NULL: jsonb - NULL is NULL
	set := map[string]json.RawMessage{}
	for k, v := range in {
		if !settingKeys[k] {
			return nil, bad("bad_settings", "Unknown setting: "+k+". Use display, data_saver or privacy.")
		}
		if string(v) == "null" {
			drop = append(drop, k)
		} else {
			set[k] = v
		}
	}
	patch, _ := json.Marshal(set)
	var raw []byte
	err := s.tx(ctx, func(tx pgx.Tx) error {
		err := tx.QueryRow(ctx, `
			INSERT INTO user_settings (user_id, settings) VALUES ($1, $2::jsonb - $3::text[])
			ON CONFLICT (user_id) DO UPDATE SET settings = (user_settings.settings || $2::jsonb) - $3::text[]
			RETURNING settings`, userID, patch, drop).Scan(&raw)
		if err != nil {
			return err
		}
		if len(raw) > maxSettings {
			return bad("settings_too_big", "Those settings are too large to save.")
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	out := map[string]json.RawMessage{}
	return out, json.Unmarshal(raw, &out)
}
