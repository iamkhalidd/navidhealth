package clinical

import (
	"context"
	"crypto/rand"
	"fmt"
	"math/big"
	"net/netip"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/notify"
	"github.com/navid/backend/internal/realtime"
)

const (
	maxRxItems = 10
	rxValidFor = 30 * 24 * time.Hour
	childAge   = 12 // the catalogue's doses are for adults
)

// Drug is one catalogue entry.
type Drug struct {
	ID         string  `json:"id"`
	Name       string  `json:"name"`
	Kind       string  `json:"kind"`
	DosesMg    []int32 `json:"doses_mg"`
	MaxDailyMg int32   `json:"max_daily_mg"`
	HowToTake  *string `json:"how_to_take"`
	Controlled bool    `json:"controlled"`
	group      *string
}

const drugCols = `id, name, kind, doses_mg, max_daily_mg, how_to_take, controlled, allergy_group`

func scanDrug(row pgx.Row) (Drug, error) {
	var d Drug
	err := row.Scan(&d.ID, &d.Name, &d.Kind, &d.DosesMg, &d.MaxDailyMg, &d.HowToTake, &d.Controlled, &d.group)
	return d, err
}

// SearchDrugs is the prescribing screen's autocomplete.
func (s *Service) SearchDrugs(ctx context.Context, q string) ([]Drug, error) {
	q = strings.ToLower(clip(q, 50))
	if q == "" {
		return []Drug{}, nil
	}
	like := strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(q)
	rows, err := s.db.Query(ctx, `SELECT `+drugCols+` FROM drugs
		WHERE lower(name) LIKE $1 || '%' OR lower(name) LIKE '%' || $1 || '%'
		ORDER BY lower(name) LIKE $1 || '%' DESC, name LIMIT 20`, like)
	if err != nil {
		return nil, err
	}
	out, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (Drug, error) { return scanDrug(r) })
	if out == nil {
		out = []Drug{}
	}
	return out, err
}

// RxItem is one medicine as the doctor enters it.
type RxItem struct {
	DrugID         string `json:"drug_id"`   // from the catalogue
	DrugName       string `json:"drug_name"` // only for a medicine not in the catalogue
	DoseMg         int    `json:"dose_mg"`
	TimesPerDay    int    `json:"times_per_day"`
	DurationDays   int    `json:"duration_days"`
	Quantity       string `json:"quantity"` // what the pharmacy hands over, e.g. "21 capsules"
	Instructions   string `json:"instructions"`
	OverrideReason string `json:"override_reason"` // needed to go past a warning
}

// Issue is one safety finding. "stop" can't be overridden; "warn" needs a reason.
type Issue struct {
	Kind     string `json:"kind"` // allergy, interaction, duplicate, max_dose, strength, child, controlled, unlisted, current
	Severity string `json:"severity"`
	Message  string `json:"message"`
	With     string `json:"with,omitempty"` // the other medicine, for interactions
}

type ItemCheck struct {
	Index       int     `json:"index"`
	DrugName    string  `json:"drug_name"`
	Issues      []Issue `json:"issues"`
	Blocked     bool    `json:"blocked"`
	NeedsReason bool    `json:"needs_reason"` // has warnings and no reason yet
}

// Check is the whole list's result. CanSign: no stops, and every warning has a reason.
type Check struct {
	Items       []ItemCheck `json:"items"`
	Blocked     bool        `json:"blocked"`
	NeedsReason bool        `json:"needs_reason"`
	CanSign     bool        `json:"can_sign"`
}

var (
	errRxItems     = e(400, "bad_items", "Add between 1 and 10 medicines.")
	errRxItem      = e(400, "bad_item", "Each medicine needs a dose, how often, how many days and a quantity.")
	errUnknownDrug = e(400, "unknown_drug", "One of the medicines isn't in the list. Search again or enter it by name.")
	errRxNotNow    = e(409, "rx_closed", "Prescriptions can be written during the consult and until the note is signed.")
	errRxBlocked   = e(422, "rx_blocked", "A safety check stops this prescription. Change the medicines and check again.")
	errRxReason    = e(422, "reason_needed", "Give a reason for each warning before signing.")
	errNotPharmacy = e(403, "not_a_pharmacy", "This account isn't linked to an active pharmacy.")
	errRxNotFound  = e(404, "rx_not_found", "No prescription has that code. Check the code and try again.")
	errRxUsed      = e(409, "rx_used", "This prescription has already been dispensed.")
	errRxExpired   = e(409, "rx_expired", "This prescription has expired.")
	errRxCancelled = e(409, "rx_cancelled", "This prescription was cancelled by the doctor.")
)

func (it *RxItem) clean() error {
	it.DrugID = strings.TrimSpace(it.DrugID)
	it.DrugName = clip(it.DrugName, 120)
	it.Quantity = clip(it.Quantity, 100)
	it.Instructions = clip(it.Instructions, 500)
	it.OverrideReason = clip(it.OverrideReason, 500)
	if it.DrugID == "" && it.DrugName == "" || it.DrugID != "" && !uuidRE.MatchString(it.DrugID) {
		return errRxItem
	}
	if it.DoseMg <= 0 || it.DoseMg > 100000 || it.TimesPerDay < 1 || it.TimesPerDay > 6 ||
		it.DurationDays < 1 || it.DurationDays > 90 || it.Quantity == "" {
		return errRxItem
	}
	return nil
}

type allergy struct{ substance, group string }

type line struct {
	item RxItem
	drug *Drug // nil: not in the catalogue
	name string
}

// checkItems runs the safety checks for a patient. Run it again at signing:
// the patient's allergies or medicines may have changed since.
func (s *Service) checkItems(ctx context.Context, q pgx.Tx, c *consultRef, items []RxItem) (*Check, []line, error) {
	if len(items) == 0 || len(items) > maxRxItems {
		return nil, nil, errRxItems
	}
	lines := make([]line, len(items))
	for i := range items {
		if err := items[i].clean(); err != nil {
			return nil, nil, err
		}
		lines[i] = line{item: items[i], name: items[i].DrugName}
		if items[i].DrugID != "" {
			d, err := scanDrug(q.QueryRow(ctx, `SELECT `+drugCols+` FROM drugs WHERE id = $1`, items[i].DrugID))
			if err == pgx.ErrNoRows {
				return nil, nil, errUnknownDrug
			}
			if err != nil {
				return nil, nil, err
			}
			lines[i].drug, lines[i].name = &d, d.Name
		}
	}

	// The patient's allergies.
	rows, err := q.Query(ctx, `SELECT lower(substance), lower(coalesce(drug_group, '')) FROM allergies WHERE patient_id = $1`, c.PatientID)
	if err != nil {
		return nil, nil, err
	}
	allergies, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (allergy, error) {
		var a allergy
		return a, r.Scan(&a.substance, &a.group)
	})
	if err != nil {
		return nil, nil, err
	}

	// Medicines on the patient's other prescriptions that are still valid.
	type current struct{ id, name string }
	rows, err = q.Query(ctx, `
		SELECT DISTINCT i.drug_id, i.drug_name FROM prescription_items i JOIN prescriptions p ON p.id = i.prescription_id
		WHERE p.patient_id = $1 AND p.status = 'valid' AND p.valid_until > $2 AND i.drug_id IS NOT NULL`, c.PatientID, s.now())
	if err != nil {
		return nil, nil, err
	}
	currents, err := pgx.CollectRows(rows, func(r pgx.CollectableRow) (current, error) {
		var m current
		return m, r.Scan(&m.id, &m.name)
	})
	if err != nil {
		return nil, nil, err
	}

	// Interactions among the new medicines and the current ones.
	var ids []string
	names := map[string]string{}
	for _, l := range lines {
		if l.drug != nil {
			ids = append(ids, l.drug.ID)
			names[l.drug.ID] = l.drug.Name
		}
	}
	for _, m := range currents {
		ids = append(ids, m.id)
		names[m.id] = m.name
	}
	type pair struct{ a, b, severity, note string }
	var pairs []pair
	if len(ids) > 1 {
		rows, err = q.Query(ctx, `SELECT drug_a, drug_b, severity, note FROM drug_interactions
			WHERE drug_a = ANY($1::uuid[]) AND drug_b = ANY($1::uuid[])`, ids)
		if err != nil {
			return nil, nil, err
		}
		pairs, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (pair, error) {
			var p pair
			return p, r.Scan(&p.a, &p.b, &p.severity, &p.note)
		})
		if err != nil {
			return nil, nil, err
		}
	}

	age := c.ageOn(s.now())
	out := &Check{Items: make([]ItemCheck, len(lines))}
	for i, l := range lines {
		ic := ItemCheck{Index: i, DrugName: l.name, Issues: []Issue{}}
		add := func(kind, sev, msg, with string) {
			ic.Issues = append(ic.Issues, Issue{Kind: kind, Severity: sev, Message: msg, With: with})
		}
		lname := strings.ToLower(l.name)

		for _, a := range allergies {
			hit := a.substance != "" && (strings.Contains(lname, a.substance) || strings.Contains(a.substance, lname))
			if l.drug != nil && l.drug.group != nil {
				g := strings.ToLower(*l.drug.group)
				hit = hit || a.group == g || a.substance == g
			}
			if hit {
				add("allergy", "stop", fmt.Sprintf("Recorded allergy: %s. Don't prescribe %s.", a.substance, l.name), "")
				break
			}
		}
		for j := 0; j < i; j++ {
			same := l.drug != nil && lines[j].drug != nil && l.drug.ID == lines[j].drug.ID
			if same || strings.EqualFold(lines[j].name, l.name) {
				add("duplicate", "stop", l.name+" is on the list twice.", lines[j].name)
			}
		}
		if l.drug == nil {
			add("unlisted", "warn", "Not in our medicine list, so no allergy, interaction or dose checks were run.", "")
		} else {
			d := l.drug
			for _, m := range currents {
				if m.id == d.ID {
					add("current", "warn", "The patient already has a valid prescription for "+d.Name+".", "")
				}
			}
			for _, p := range pairs {
				var other string
				switch d.ID {
				case p.a:
					other = p.b
				case p.b:
					other = p.a
				default:
					continue
				}
				// Report a pair of new medicines once, on the later one.
				earlier := slices.ContainsFunc(lines[:i], func(x line) bool { return x.drug != nil && x.drug.ID == other })
				later := slices.ContainsFunc(lines[i+1:], func(x line) bool { return x.drug != nil && x.drug.ID == other })
				onCurrent := slices.ContainsFunc(currents, func(m current) bool { return m.id == other })
				if later && !earlier && !onCurrent {
					continue
				}
				with := names[other]
				msg := with + ": " + p.note
				if !earlier && !later {
					msg = with + " (current prescription): " + p.note
				}
				add("interaction", p.severity, msg, with)
			}
			if daily := l.item.DoseMg * l.item.TimesPerDay; daily > int(d.MaxDailyMg) {
				add("max_dose", "warn", fmt.Sprintf("%d mg a day is over the usual adult maximum of %d mg.", daily, d.MaxDailyMg), "")
			}
			if !slices.Contains(d.DosesMg, int32(l.item.DoseMg)) {
				add("strength", "warn", fmt.Sprintf("%d mg isn't a usual strength for %s.", l.item.DoseMg, d.Name), "")
			}
			if d.Controlled {
				add("controlled", "warn", d.Name+" is a controlled medicine.", "")
			}
		}
		if age >= 0 && age < childAge {
			add("child", "warn", fmt.Sprintf("The patient is %d. Doses in our list are for adults: check child dosing.", age), "")
		}

		for _, is := range ic.Issues {
			switch is.Severity {
			case "stop":
				ic.Blocked = true
			case "warn":
				ic.NeedsReason = l.item.OverrideReason == ""
			}
		}
		out.Blocked = out.Blocked || ic.Blocked
		out.NeedsReason = out.NeedsReason || ic.NeedsReason
		out.Items[i] = ic
	}
	out.CanSign = !out.Blocked && !out.NeedsReason
	return out, lines, nil
}

func rxOpen(status string) bool { return status == "in_progress" || status == "note_to_sign" }

// CheckPrescription runs the checks without signing.
func (s *Service) CheckPrescription(ctx context.Context, doctorID, consultID string, items []RxItem) (*Check, error) {
	var out *Check
	err := s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.doctorConsult(ctx, tx, doctorID, consultID, false)
		if err != nil {
			return err
		}
		if !rxOpen(c.Status) {
			return errRxNotNow
		}
		out, _, err = s.checkItems(ctx, tx, c, items)
		return err
	})
	return out, err
}

// ---------- prescriptions ----------

type RxLine struct {
	DrugName       string  `json:"drug_name"`
	Dose           string  `json:"dose"`
	Frequency      string  `json:"frequency"`
	DurationDays   int     `json:"duration_days"`
	Quantity       string  `json:"quantity"`
	Instructions   *string `json:"instructions"`
	OverrideReason *string `json:"override_reason,omitempty"` // doctor side only
}

type Prescription struct {
	ID          string     `json:"id"`
	Code        string     `json:"code"` // the patient shows this at the pharmacy
	Status      string     `json:"status"`
	ConsultID   *string    `json:"consult_id"`
	PatientID   string     `json:"patient_id"`
	PatientName string     `json:"patient_name"`
	DoctorName  string     `json:"doctor_name"`
	SignedAt    time.Time  `json:"signed_at"`
	ValidUntil  time.Time  `json:"valid_until"`
	UsedAt      *time.Time `json:"used_at"`
	Pharmacy    *string    `json:"pharmacy"` // where it was dispensed
	Items       []RxLine   `json:"items"`
}

func frequency(n int) string {
	switch n {
	case 1:
		return "once a day"
	case 2:
		return "twice a day"
	}
	return fmt.Sprintf("%d times a day", n)
}

const codeChars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" // no 0/O or 1/I

// newCode makes a code like RX-7KQ2-M9PD: easy to read out and type.
func newCode() string {
	b := make([]byte, 8)
	for i := range b {
		n, _ := rand.Int(rand.Reader, big.NewInt(int64(len(codeChars))))
		b[i] = codeChars[n.Int64()]
	}
	return "RX-" + string(b[:4]) + "-" + string(b[4:])
}

// NormalizeCode accepts what a pharmacist types: any case, spaces, missing dashes.
func NormalizeCode(v string) string {
	v = strings.ToUpper(strings.NewReplacer(" ", "", "-", "").Replace(v))
	v = strings.TrimPrefix(v, "RX")
	if len(v) != 8 {
		return ""
	}
	for _, r := range v {
		if !strings.ContainsRune(codeChars, r) {
			return ""
		}
	}
	return "RX-" + v[:4] + "-" + v[4:]
}

const rxSelect = `
	SELECT p.id, p.code, p.status::text, p.consult_id, p.patient_id, pt.full_name, d.title || ' ' || d.full_name,
	       p.signed_at, p.valid_until, p.used_at, pr.name
	FROM prescriptions p
	JOIN patients pt ON pt.id = p.patient_id
	JOIN doctors d ON d.user_id = p.doctor_id
	LEFT JOIN partners pr ON pr.id = p.used_by`

func (s *Service) scanRx(ctx context.Context, q querier, row pgx.Row, withReasons bool) (*Prescription, error) {
	var p Prescription
	if err := row.Scan(&p.ID, &p.Code, &p.Status, &p.ConsultID, &p.PatientID, &p.PatientName, &p.DoctorName,
		&p.SignedAt, &p.ValidUntil, &p.UsedAt, &p.Pharmacy); err != nil {
		return nil, err
	}
	if p.Status == "valid" && !s.now().Before(p.ValidUntil) {
		p.Status = "expired" // the daily job may not have run yet
	}
	p.SignedAt, p.ValidUntil = p.SignedAt.UTC(), p.ValidUntil.UTC()
	if p.UsedAt != nil {
		u := p.UsedAt.UTC()
		p.UsedAt = &u
	}
	rows, err := q.Query(ctx, `SELECT drug_name, dose, frequency, duration_days, quantity, instructions, override_reason
		FROM prescription_items WHERE prescription_id = $1 ORDER BY position`, p.ID)
	if err != nil {
		return nil, err
	}
	p.Items, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (RxLine, error) {
		var l RxLine
		err := r.Scan(&l.DrugName, &l.Dose, &l.Frequency, &l.DurationDays, &l.Quantity, &l.Instructions, &l.OverrideReason)
		if !withReasons {
			l.OverrideReason = nil
		}
		return l, err
	})
	return &p, err
}

func (s *Service) listRx(ctx context.Context, q pgx.Tx, where string, withReasons bool, args ...any) ([]*Prescription, error) {
	rows, err := q.Query(ctx, `SELECT p.id FROM prescriptions p WHERE `+where+` ORDER BY p.signed_at DESC LIMIT 50`, args...)
	if err != nil {
		return nil, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return nil, err
	}
	out := []*Prescription{}
	for _, id := range ids {
		p, err := s.scanRx(ctx, q, q.QueryRow(ctx, rxSelect+` WHERE p.id = $1`, id), withReasons)
		if err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, nil
}

// SignPrescription runs the checks again and, if they pass, signs.
func (s *Service) SignPrescription(ctx context.Context, doctorID, consultID string, items []RxItem, ip netip.Addr) (*Prescription, error) {
	var out *Prescription
	err := s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.doctorConsult(ctx, tx, doctorID, consultID, true)
		if err != nil {
			return err
		}
		if !rxOpen(c.Status) {
			return errRxNotNow
		}
		check, lines, err := s.checkItems(ctx, tx, c, items)
		if err != nil {
			return err
		}
		if check.Blocked {
			return errRxBlocked.With(check)
		}
		if check.NeedsReason {
			return errRxReason.With(check)
		}
		code := newCode()
		for {
			var taken bool
			if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM prescriptions WHERE code = $1)`, code).Scan(&taken); err != nil {
				return err
			}
			if !taken {
				break
			}
			code = newCode()
		}
		now := s.now()
		var id string
		if err := tx.QueryRow(ctx, `
			INSERT INTO prescriptions (consult_id, patient_id, doctor_id, code, signed_at, valid_until)
			VALUES ($1, $2, $3, $4, $5, $6) RETURNING id`,
			c.ID, c.PatientID, doctorID, code, now, now.Add(rxValidFor)).Scan(&id); err != nil {
			return err
		}
		for i, l := range lines {
			var drugID *string
			if l.drug != nil {
				drugID = &l.drug.ID
			}
			var reason *string
			if len(check.Items[i].Issues) > 0 {
				reason = orNil(l.item.OverrideReason)
			}
			instructions := l.item.Instructions
			if instructions == "" && l.drug != nil && l.drug.HowToTake != nil {
				instructions = *l.drug.HowToTake
			}
			if _, err := tx.Exec(ctx, `
				INSERT INTO prescription_items (prescription_id, drug_id, drug_name, dose, frequency, duration_days, quantity,
				                                override_reason, dose_mg, times_per_day, instructions, position)
				VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)`,
				id, drugID, l.name, fmt.Sprintf("%d mg", l.item.DoseMg), frequency(l.item.TimesPerDay), l.item.DurationDays,
				l.item.Quantity, reason, l.item.DoseMg, l.item.TimesPerDay, orNil(instructions), i); err != nil {
				return err
			}
		}
		if err := logAccess(ctx, tx, doctorID, "doctor", c.PatientID, "chart", "change", "prescription", id, ip); err != nil {
			return err
		}
		if err := realtime.Publish(ctx, tx, c.patientSide(), realtime.PrescriptionNew,
			map[string]string{"consult_id": c.ID, "prescription_id": id}); err != nil {
			return err
		}
		for _, u := range uniq(c.patientSide()) {
			if _, err := notify.Add(ctx, tx, u, notify.Notice{
				Kind:      notify.KindRx,
				Title:     "New prescription",
				Body:      c.DoctorTitle + " " + c.DoctorName + " sent a prescription. Show the code at any partner pharmacy.",
				Route:     "/health/prescriptions",
				Data:      map[string]string{"consult_id": c.ID, "prescription_id": id},
				DedupeKey: "rx:" + id + ":signed",
				NoSMS:     true, // the signed summary SMS already says to open the app
			}); err != nil {
				return err
			}
		}
		out, err = s.scanRx(ctx, tx, tx.QueryRow(ctx, rxSelect+` WHERE p.id = $1`, id), true)
		return err
	})
	return out, err
}

// ConsultPrescriptions is the doctor's list for one consult.
func (s *Service) ConsultPrescriptions(ctx context.Context, doctorID, consultID string) ([]*Prescription, error) {
	var out []*Prescription
	err := s.tx(ctx, func(tx pgx.Tx) error {
		c, err := s.doctorConsult(ctx, tx, doctorID, consultID, false)
		if err != nil {
			return err
		}
		out, err = s.listRx(ctx, tx, `p.consult_id = $1`, true, c.ID)
		return err
	})
	return out, err
}

// MyPrescriptions is the patient's list (their own and family members').
// patientID narrows it to one person on the account.
func (s *Service) MyPrescriptions(ctx context.Context, userID, patientID string) ([]*Prescription, error) {
	var out []*Prescription
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var err error
		if patientID != "" {
			if !uuidRE.MatchString(patientID) {
				return errPatientGone
			}
			out, err = s.listRx(ctx, tx, `p.patient_id IN (`+mine+`) AND p.patient_id = $2`, false, userID, patientID)
		} else {
			out, err = s.listRx(ctx, tx, `p.patient_id IN (`+mine+`)`, false, userID)
		}
		return err
	})
	return out, err
}

var errPatientGone = e(404, "patient_not_found", "We couldn't find that person on your account.")

// ExpirePrescriptions marks prescriptions past their date. Runs on a timer.
func (s *Service) ExpirePrescriptions(ctx context.Context) (int64, error) {
	tag, err := s.db.Exec(ctx, `UPDATE prescriptions SET status = 'expired' WHERE status = 'valid' AND valid_until <= $1`, s.now())
	return tag.RowsAffected(), err
}
