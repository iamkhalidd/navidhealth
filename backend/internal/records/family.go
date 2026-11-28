package records

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"log/slog"
	"math/big"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/notify"
)

const (
	maxMembers = 10
	maxPending = 5
	inviteTTL  = 7 * 24 * time.Hour
)

var (
	errInvite    = e(http.StatusNotFound, "invite_not_found", "We couldn't find that request.")
	errInviteOld = e(http.StatusGone, "invite_expired", "This request has expired. Ask them to send a new one.")
	errMember    = e(http.StatusNotFound, "member_not_found", "That person isn't in your family list.")
)

type Member struct {
	PatientID     string    `json:"patient_id"`
	NavidID       string    `json:"navid_id"`
	FullName      string    `json:"full_name"`
	Relation      string    `json:"relation"`
	DateOfBirth   *string   `json:"date_of_birth"`
	Age           *int      `json:"age"`
	Sex           *string   `json:"sex"`
	BloodGroup    *string   `json:"blood_group"`
	HasOwnAccount bool      `json:"has_own_account"` // adults agree by SMS; children are managed
	Since         time.Time `json:"since"`
}

type Invite struct {
	ID        string    `json:"id"`
	Phone     string    `json:"phone,omitempty"`
	FullName  string    `json:"full_name"`
	Relation  string    `json:"relation"`
	From      string    `json:"from,omitempty"` // received invites: who asked
	Status    string    `json:"status"`
	ExpiresAt time.Time `json:"expires_at"`
	CreatedAt time.Time `json:"created_at"`
}

type Carer struct {
	GuardianID string    `json:"guardian_id"`
	FullName   string    `json:"full_name"`
	Relation   string    `json:"relation"`
	Since      time.Time `json:"since"`
}

type Family struct {
	Me       string   `json:"me"` // the user's own patient id
	Members  []Member `json:"members"`
	Sent     []Invite `json:"invites_sent"`
	Received []Invite `json:"invites_received"`
	Carers   []Carer  `json:"carers"` // people who manage the user
}

// me is the user's own patient row and phone.
func me(ctx context.Context, q querier, userID string) (pid, phone string, err error) {
	err = q.QueryRow(ctx, `SELECT p.id, u.phone FROM users u JOIN patients p ON p.user_id = u.id WHERE u.id = $1`, userID).Scan(&pid, &phone)
	if errors.Is(err, pgx.ErrNoRows) {
		err = errPatient
	}
	return
}

func (s *Service) members(ctx context.Context, q querier, guardian string) ([]Member, error) {
	rows, err := q.Query(ctx, `
		SELECT p.id, p.navid_id, p.full_name, g.relation, p.date_of_birth, p.sex, p.blood_group, p.user_id IS NOT NULL, g.consented_at
		FROM patient_guardians g JOIN patients p ON p.id = g.patient_id
		WHERE g.guardian_id = $1 AND g.revoked_at IS NULL ORDER BY g.consented_at`, guardian)
	if err != nil {
		return nil, err
	}
	today := day(s.now())
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (Member, error) {
		var m Member
		var dob *time.Time
		err := r.Scan(&m.PatientID, &m.NavidID, &m.FullName, &m.Relation, &dob, &m.Sex, &m.BloodGroup, &m.HasOwnAccount, &m.Since)
		if dob != nil {
			d, a := dob.Format("2006-01-02"), ageOn(*dob, today)
			m.DateOfBirth, m.Age = &d, &a
		}
		m.Since = m.Since.UTC()
		return m, err
	})
}

func scanInvite(r pgx.CollectableRow) (Invite, error) {
	var i Invite
	err := r.Scan(&i.ID, &i.Phone, &i.FullName, &i.Relation, &i.From, &i.Status, &i.ExpiresAt, &i.CreatedAt)
	i.ExpiresAt, i.CreatedAt = i.ExpiresAt.UTC(), i.CreatedAt.UTC()
	return i, err
}

func (s *Service) Family(ctx context.Context, userID string) (*Family, error) {
	pid, phone, err := me(ctx, s.db, userID)
	if err != nil {
		return nil, err
	}
	f := Family{Me: pid}
	if f.Members, err = s.members(ctx, s.db, pid); err != nil {
		return nil, err
	}
	rows, err := s.db.Query(ctx, `SELECT id, phone, full_name, relation, '', status, expires_at, created_at FROM family_invites
		WHERE guardian_id = $1 AND status = 'pending' AND expires_at > $2 ORDER BY created_at`, pid, s.now())
	if err != nil {
		return nil, err
	}
	if f.Sent, err = pgx.CollectRows(rows, scanInvite); err != nil {
		return nil, err
	}
	rows, err = s.db.Query(ctx, `SELECT i.id, '', i.full_name, i.relation, coalesce(nullif(g.full_name, ''), 'A Navid user'), i.status,
		i.expires_at, i.created_at FROM family_invites i JOIN patients g ON g.id = i.guardian_id
		WHERE i.phone = $1 AND i.status = 'pending' AND i.expires_at > $2 ORDER BY i.created_at`, phone, s.now())
	if err != nil {
		return nil, err
	}
	if f.Received, err = pgx.CollectRows(rows, scanInvite); err != nil {
		return nil, err
	}
	rows, err = s.db.Query(ctx, `SELECT g.guardian_id, coalesce(nullif(p.full_name, ''), 'A Navid user'), g.relation, g.consented_at
		FROM patient_guardians g JOIN patients p ON p.id = g.guardian_id
		WHERE g.patient_id = $1 AND g.revoked_at IS NULL ORDER BY g.consented_at`, pid)
	if err != nil {
		return nil, err
	}
	f.Carers, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (Carer, error) {
		var c Carer
		err := r.Scan(&c.GuardianID, &c.FullName, &c.Relation, &c.Since)
		c.Since = c.Since.UTC()
		return c, err
	})
	return &f, err
}

type MemberInput struct {
	Relation    string  `json:"relation"` // child, parent, spouse, other
	FullName    string  `json:"full_name"`
	DateOfBirth *string `json:"date_of_birth"`
	Sex         *string `json:"sex"`
	Phone       *string `json:"phone"`
	// Consent: for a child, the user confirms they are the parent or legal guardian.
	Consent bool `json:"consent"`
}

type AddResult struct {
	Member *Member `json:"member,omitempty"` // a child, added now
	Invite *Invite `json:"invite,omitempty"` // an adult, who must say yes
}

// AddMember adds a child the user looks after, or asks an adult by SMS.
func (s *Service) AddMember(ctx context.Context, userID string, in MemberInput) (*AddResult, error) {
	name, ok := text(in.FullName, 2, 80)
	if !ok {
		return nil, bad("bad_name", "Enter their full name (2 to 80 characters).")
	}
	if in.Sex != nil && *in.Sex != "female" && *in.Sex != "male" && *in.Sex != "other" {
		return nil, bad("bad_sex", "Choose female, male or other.")
	}
	switch in.Relation {
	case "child":
		return s.addChild(ctx, userID, name, in)
	case "parent", "spouse", "other":
		return s.invite(ctx, userID, name, in)
	}
	return nil, bad("bad_relation", "Choose child, parent, spouse or other.")
}

func (s *Service) countMembers(ctx context.Context, q querier, guardian string) error {
	var n int
	if err := q.QueryRow(ctx, `SELECT count(*) FROM patient_guardians WHERE guardian_id = $1 AND revoked_at IS NULL`, guardian).Scan(&n); err != nil {
		return err
	}
	if n >= maxMembers {
		return bad("too_many_members", "You can manage up to 10 people. Remove someone first.")
	}
	return nil
}

func (s *Service) addChild(ctx context.Context, userID, name string, in MemberInput) (*AddResult, error) {
	if !in.Consent {
		return nil, bad("consent_needed", "Confirm you are this child's parent or legal guardian.")
	}
	if in.DateOfBirth == nil {
		return nil, bad("dob_needed", "Add the child's date of birth.")
	}
	dob, ok := parseDate(*in.DateOfBirth)
	today := day(s.now())
	if !ok || dob.After(today) {
		return nil, bad("bad_dob", "Give the date of birth as YYYY-MM-DD.")
	}
	if ageOn(dob, today) >= 18 {
		return nil, bad("not_a_child", "They're 18 or older, so they need to agree. Add their phone number instead.")
	}
	var out Member
	err := s.tx(ctx, func(tx pgx.Tx) error {
		guardian, _, err := me(ctx, tx, userID)
		if err != nil {
			return err
		}
		if err := s.countMembers(ctx, tx, guardian); err != nil {
			return err
		}
		var dup bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM patient_guardians g JOIN patients p ON p.id = g.patient_id
			WHERE g.guardian_id = $1 AND g.revoked_at IS NULL AND lower(p.full_name) = lower($2) AND p.date_of_birth = $3)`,
			guardian, name, dob).Scan(&dup); err != nil {
			return err
		}
		if dup {
			return e(409, "already_family", "This child is already in your family list.")
		}
		pid, navid, err := newPatient(ctx, tx, name, dob, in.Sex, s.now())
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `INSERT INTO patient_guardians (patient_id, guardian_id, relation, consent_method, consented_at)
			VALUES ($1, $2, 'child', 'guardian', $3)`, pid, guardian, s.now()); err != nil {
			return err
		}
		d, a := dob.Format("2006-01-02"), ageOn(dob, today)
		out = Member{PatientID: pid, NavidID: navid, FullName: name, Relation: "child", DateOfBirth: &d, Age: &a, Sex: in.Sex, Since: s.now().UTC()}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return &AddResult{Member: &out}, nil
}

// newPatient makes a patient with no login of their own (a child).
func newPatient(ctx context.Context, tx pgx.Tx, name string, dob time.Time, sex *string, now time.Time) (id, navid string, err error) {
	for range 10 {
		n, err := rand.Int(rand.Reader, big.NewInt(100_000_000))
		if err != nil {
			return "", "", err
		}
		navid = fmt.Sprintf("NV-%08d", n.Int64())
		err = tx.QueryRow(ctx, `INSERT INTO patients (navid_id, full_name, date_of_birth, sex, created_at, updated_at)
			VALUES ($1, $2, $3, $4, $5, $5) ON CONFLICT (navid_id) DO NOTHING RETURNING id`, navid, name, dob, sex, now).Scan(&id)
		if err == nil {
			return id, navid, nil
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return "", "", err
		}
	}
	return "", "", errors.New("records: could not pick a free Navid ID")
}

func (s *Service) invite(ctx context.Context, userID, name string, in MemberInput) (*AddResult, error) {
	if in.Phone == nil || *in.Phone == "" {
		return nil, bad("phone_needed", "Add their phone number. We'll text them to agree.")
	}
	phone, err := auth.NormalizePhone(*in.Phone)
	if err != nil {
		return nil, bad("bad_phone", "Enter a Nigerian mobile number, like 0803 123 4567.")
	}
	var out Invite
	var from string
	err = s.tx(ctx, func(tx pgx.Tx) error {
		guardian, myPhone, err := me(ctx, tx, userID)
		if err != nil {
			return err
		}
		if phone == myPhone {
			return bad("own_phone", "That's your own number.")
		}
		if err := s.countMembers(ctx, tx, guardian); err != nil {
			return err
		}
		var linked bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM patient_guardians g JOIN patients p ON p.id = g.patient_id
			JOIN users u ON u.id = p.user_id WHERE g.guardian_id = $1 AND g.revoked_at IS NULL AND u.phone = $2)`,
			guardian, phone).Scan(&linked); err != nil {
			return err
		}
		if linked {
			return e(409, "already_family", "This person is already in your family list.")
		}
		// Old requests past their date no longer count.
		if _, err := tx.Exec(ctx, `UPDATE family_invites SET status = 'cancelled', decided_at = $2
			WHERE guardian_id = $1 AND status = 'pending' AND expires_at <= $2`, guardian, s.now()); err != nil {
			return err
		}
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM family_invites WHERE guardian_id = $1 AND status = 'pending'`, guardian).Scan(&n); err != nil {
			return err
		}
		if n >= maxPending {
			return bad("too_many_invites", "You have 5 requests waiting. Cancel one or wait for an answer.")
		}
		err = tx.QueryRow(ctx, `INSERT INTO family_invites (guardian_id, invited_by, phone, full_name, relation, expires_at, created_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING id, phone, full_name, relation, '', status, expires_at, created_at`,
			guardian, userID, phone, name, in.Relation, s.now().Add(inviteTTL), s.now()).
			Scan(&out.ID, &out.Phone, &out.FullName, &out.Relation, &out.From, &out.Status, &out.ExpiresAt, &out.CreatedAt)
		var pe *pgconn.PgError
		if errors.As(err, &pe) && pe.Code == "23505" {
			return e(409, "invite_pending", "You've already asked this number. Wait for them to answer.")
		}
		if err != nil {
			return err
		}
		return tx.QueryRow(ctx, `SELECT coalesce(nullif(full_name, ''), 'Someone') FROM patients WHERE id = $1`, guardian).Scan(&from)
	})
	if err != nil {
		return nil, err
	}
	out.ExpiresAt, out.CreatedAt = out.ExpiresAt.UTC(), out.CreatedAt.UTC()
	if s.sms != nil {
		msg := "Navid: " + from + " asked to help manage your Navid care. Open the Navid app with this number to say yes or no. Ignore this if you don't know them."
		if err := s.sms.Send(ctx, phone, msg); err != nil {
			slog.Warn("family invite sms", "invite", out.ID, "err", err)
		}
	}
	return &AddResult{Invite: &out}, nil
}

// decide loads an invite sent to the user's phone, locked.
func (s *Service) decide(ctx context.Context, tx pgx.Tx, userID, id string) (*struct {
	guardian, relation, name, myPatient string
	expires                             time.Time
}, error) {
	if !uuidRE.MatchString(id) {
		return nil, errInvite
	}
	pid, phone, err := me(ctx, tx, userID)
	if err != nil {
		return nil, err
	}
	v := &struct {
		guardian, relation, name, myPatient string
		expires                             time.Time
	}{myPatient: pid}
	err = tx.QueryRow(ctx, `SELECT guardian_id, relation, full_name, expires_at FROM family_invites
		WHERE id = $1 AND phone = $2 AND status = 'pending' FOR UPDATE`, id, phone).Scan(&v.guardian, &v.relation, &v.name, &v.expires)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errInvite
	}
	if err != nil {
		return nil, err
	}
	if !s.now().Before(v.expires) {
		return nil, errInviteOld
	}
	if v.guardian == pid {
		return nil, errInvite
	}
	return v, nil
}

// AcceptInvite lets the person who asked manage the user's care.
func (s *Service) AcceptInvite(ctx context.Context, userID, id string) error {
	return s.tx(ctx, func(tx pgx.Tx) error {
		v, err := s.decide(ctx, tx, userID, id)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO patient_guardians (patient_id, guardian_id, relation, consent_method, consented_at)
			VALUES ($1, $2, $3, 'sms', $4)
			ON CONFLICT (patient_id, guardian_id) DO UPDATE
			SET relation = EXCLUDED.relation, consent_method = 'sms', consented_at = EXCLUDED.consented_at, revoked_at = NULL`,
			v.myPatient, v.guardian, v.relation, s.now()); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE patients SET full_name = $2 WHERE id = $1 AND full_name = ''`, v.myPatient, v.name); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE family_invites SET status = 'accepted', decided_at = $2 WHERE id = $1`, id, s.now()); err != nil {
			return err
		}
		var guardianUser *string
		if err := tx.QueryRow(ctx, `SELECT user_id FROM patients WHERE id = $1`, v.guardian).Scan(&guardianUser); err != nil {
			return err
		}
		if guardianUser == nil {
			return nil
		}
		_, err = notify.Add(ctx, tx, *guardianUser, notify.Notice{
			Kind: notify.KindConsult, Title: "Family request accepted",
			Body:  firstName(v.name) + " said yes. You can now book and see records for them.",
			Route: "/family", Data: map[string]string{"patient_id": v.myPatient}, NoSMS: true,
			DedupeKey: "family:" + id + ":accepted",
		})
		return err
	})
}

func (s *Service) DeclineInvite(ctx context.Context, userID, id string) error {
	return s.tx(ctx, func(tx pgx.Tx) error {
		if _, err := s.decide(ctx, tx, userID, id); err != nil && !errors.Is(err, errInviteOld) {
			return err
		}
		_, err := tx.Exec(ctx, `UPDATE family_invites SET status = 'declined', decided_at = $2 WHERE id = $1`, id, s.now())
		return err
	})
}

func (s *Service) CancelInvite(ctx context.Context, userID, id string) error {
	if !uuidRE.MatchString(id) {
		return errInvite
	}
	tag, err := s.db.Exec(ctx, `UPDATE family_invites SET status = 'cancelled', decided_at = $3
		WHERE id = $2 AND status = 'pending' AND guardian_id = (SELECT id FROM patients WHERE user_id = $1)`, userID, id, s.now())
	if err == nil && tag.RowsAffected() == 0 {
		return errInvite
	}
	return err
}

// RemoveMember stops the user managing an adult. Children stay linked until
// support checks who else can look after them.
func (s *Service) RemoveMember(ctx context.Context, userID, patientID string) error {
	if !uuidRE.MatchString(patientID) {
		return errMember
	}
	return s.tx(ctx, func(tx pgx.Tx) error {
		guardian, _, err := me(ctx, tx, userID)
		if err != nil {
			return err
		}
		var ownAccount bool
		err = tx.QueryRow(ctx, `SELECT p.user_id IS NOT NULL FROM patient_guardians g JOIN patients p ON p.id = g.patient_id
			WHERE g.patient_id = $1 AND g.guardian_id = $2 AND g.revoked_at IS NULL FOR UPDATE OF g`, patientID, guardian).Scan(&ownAccount)
		if errors.Is(err, pgx.ErrNoRows) {
			return errMember
		}
		if err != nil {
			return err
		}
		if !ownAccount {
			return e(409, "child_needs_support", "To remove a child, contact Navid support so their records stay with someone who looks after them.")
		}
		_, err = tx.Exec(ctx, `UPDATE patient_guardians SET revoked_at = $3 WHERE patient_id = $1 AND guardian_id = $2`, patientID, guardian, s.now())
		return err
	})
}

// RevokeCarer stops someone managing the user's care.
func (s *Service) RevokeCarer(ctx context.Context, userID, guardianID string) error {
	if !uuidRE.MatchString(guardianID) {
		return errMember
	}
	tag, err := s.db.Exec(ctx, `UPDATE patient_guardians SET revoked_at = $3
		WHERE guardian_id = $2 AND revoked_at IS NULL AND patient_id = (SELECT id FROM patients WHERE user_id = $1)`, userID, guardianID, s.now())
	if err == nil && tag.RowsAffected() == 0 {
		return errMember
	}
	return err
}

type ChildPatch struct {
	FullName    *string `json:"full_name"`
	DateOfBirth *string `json:"date_of_birth"`
	Sex         *string `json:"sex"`
	BloodGroup  *string `json:"blood_group"`
}

var bloodGroups = map[string]bool{"A+": true, "A-": true, "B+": true, "B-": true, "AB+": true, "AB-": true, "O+": true, "O-": true}

// UpdateChild edits a child's details. Adults edit their own.
func (s *Service) UpdateChild(ctx context.Context, userID, patientID string, p ChildPatch) (*Member, error) {
	if !uuidRE.MatchString(patientID) {
		return nil, errMember
	}
	var name *string
	if p.FullName != nil {
		n, ok := text(*p.FullName, 2, 80)
		if !ok {
			return nil, bad("bad_name", "Enter their full name (2 to 80 characters).")
		}
		name = &n
	}
	var dob *time.Time
	if p.DateOfBirth != nil {
		d, ok := parseDate(*p.DateOfBirth)
		if !ok || d.After(day(s.now())) || ageOn(d, day(s.now())) >= 18 {
			return nil, bad("bad_dob", "Give a date of birth (YYYY-MM-DD) for someone under 18.")
		}
		dob = &d
	}
	if p.Sex != nil && *p.Sex != "female" && *p.Sex != "male" && *p.Sex != "other" {
		return nil, bad("bad_sex", "Choose female, male or other.")
	}
	if p.BloodGroup != nil && !bloodGroups[*p.BloodGroup] {
		return nil, bad("bad_blood_group", "Choose a blood group like O+ or AB-.")
	}
	var out *Member
	err := s.tx(ctx, func(tx pgx.Tx) error {
		guardian, _, err := me(ctx, tx, userID)
		if err != nil {
			return err
		}
		tag, err := tx.Exec(ctx, `UPDATE patients SET full_name = coalesce($3, full_name), date_of_birth = coalesce($4, date_of_birth),
			sex = coalesce($5, sex), blood_group = coalesce($6, blood_group)
			WHERE id = $1 AND user_id IS NULL AND id IN (SELECT patient_id FROM patient_guardians WHERE guardian_id = $2 AND revoked_at IS NULL)`,
			patientID, guardian, name, dob, p.Sex, p.BloodGroup)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return e(http.StatusNotFound, "member_not_found", "You can edit details only for children you look after.")
		}
		list, err := s.members(ctx, tx, guardian)
		if err != nil {
			return err
		}
		for i := range list {
			if list[i].PatientID == patientID {
				out = &list[i]
			}
		}
		return nil
	})
	return out, err
}
