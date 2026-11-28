package booking

import (
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"math"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type Service struct {
	db       *pgxpool.Pool
	now      func() time.Time
	video    Video  // LiveKit; see WithVideo
	videoURL string // what apps connect to
}

// New makes the booking service. now may be nil (time.Now).
func New(db *pgxpool.Pool, now func() time.Time) *Service {
	if now == nil {
		now = time.Now
	}
	return &Service{db: db, now: func() time.Time { return now().UTC() }}
}

type doctorRow struct {
	ID      string
	Modes   []string
	FeeKobo int64
}

func (d doctorRow) offers(mode string) bool { return slices.Contains(d.Modes, mode) }

// doctorBasics loads an approved doctor. lock takes a share lock for the
// rest of the transaction, so hours and fee can't change mid-booking.
func (s *Service) doctorBasics(ctx context.Context, q querier, id string, lock bool) (*doctorRow, error) {
	if !uuidRE.MatchString(id) {
		return nil, errDoctorNotFound
	}
	sql := `SELECT user_id, modes::text[], fee_kobo FROM doctors WHERE user_id = $1 AND status = 'approved'`
	if lock {
		sql += ` FOR SHARE`
	}
	var d doctorRow
	err := q.QueryRow(ctx, sql, id).Scan(&d.ID, &d.Modes, &d.FeeKobo)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errDoctorNotFound
	}
	return &d, err
}

// Doctor is a directory entry.
type Doctor struct {
	ID          string   `json:"id"`
	FullName    string   `json:"full_name"`
	Title       string   `json:"title"`
	Specialty   string   `json:"specialty"`
	Years       int      `json:"years"`
	Languages   []string `json:"languages"`
	Modes       []string `json:"modes"`
	Prices      []Price  `json:"prices"`
	Rating      *float64 `json:"rating"` // nil until rated
	RatingCount int      `json:"rating_count"`
	Online      bool     `json:"available_now"`

	// Profile only.
	Bio         *string `json:"bio,omitempty"`
	Credentials *string `json:"credentials,omitempty"`
}

func (d *Doctor) finish(fee int64, sum int) {
	for _, m := range []string{"video", "audio", "chat"} {
		if slices.Contains(d.Modes, m) {
			d.Prices = append(d.Prices, priceFor(fee, m))
		}
	}
	if d.RatingCount > 0 {
		r := math.Round(float64(sum)/float64(d.RatingCount)*10) / 10
		d.Rating = &r
	}
}

type DoctorFilter struct {
	Q, Specialty, Mode, Language string
	AvailableNow                 bool
	Limit                        int
	Cursor                       string
}

type DoctorPage struct {
	Doctors    []Doctor `json:"doctors"`
	NextCursor *string  `json:"next_cursor"`
}

// ListDoctors shows approved doctors, online ones first, then by name.
func (s *Service) ListDoctors(ctx context.Context, f DoctorFilter) (*DoctorPage, error) {
	if f.Limit <= 0 || f.Limit > 50 {
		f.Limit = 20
	}
	if f.Mode != "" && !modes[f.Mode] {
		return nil, errBadMode
	}
	var cOffline bool
	var cName, cID string
	hasCursor := f.Cursor != ""
	if hasCursor {
		var err error
		if cOffline, cName, cID, err = decodeDoctorCursor(f.Cursor); err != nil {
			return nil, errBadCursor
		}
	}
	like := "%" + strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(strings.TrimSpace(f.Q)) + "%"

	rows, err := s.db.Query(ctx, `
		SELECT user_id, full_name, title, specialty, years, languages, modes::text[], fee_kobo,
		       rating_sum, rating_count, online
		FROM doctors
		WHERE status = 'approved'
		  AND ($1 = '%%' OR full_name ILIKE $1 OR specialty ILIKE $1)
		  AND ($2 = '' OR specialty = $2)
		  AND ($3 = '' OR $3::consult_mode = ANY (modes))
		  AND ($4 = '' OR $4 = ANY (languages))
		  AND (NOT $5 OR online)
		  AND (NOT $6 OR (NOT online, full_name, user_id) > ($7, $8, $9::uuid))
		ORDER BY NOT online, full_name, user_id
		LIMIT $10`,
		like, f.Specialty, f.Mode, f.Language, f.AvailableNow, hasCursor, cOffline, cName, nullUUID(cID), f.Limit+1)
	if err != nil {
		return nil, err
	}
	page := &DoctorPage{Doctors: []Doctor{}}
	for rows.Next() {
		var d Doctor
		var fee int64
		var sum int
		if err := rows.Scan(&d.ID, &d.FullName, &d.Title, &d.Specialty, &d.Years, &d.Languages, &d.Modes, &fee,
			&sum, &d.RatingCount, &d.Online); err != nil {
			rows.Close()
			return nil, err
		}
		d.finish(fee, sum)
		page.Doctors = append(page.Doctors, d)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	if len(page.Doctors) > f.Limit {
		page.Doctors = page.Doctors[:f.Limit]
		last := page.Doctors[f.Limit-1]
		c := encodeDoctorCursor(!last.Online, last.FullName, last.ID)
		page.NextCursor = &c
	}
	return page, nil
}

func nullUUID(id string) *string {
	if id == "" {
		return nil
	}
	return &id
}

func encodeDoctorCursor(offline bool, name, id string) string {
	return base64.RawURLEncoding.EncodeToString([]byte(strconv.FormatBool(offline) + "\x00" + name + "\x00" + id))
}

func decodeDoctorCursor(c string) (bool, string, string, error) {
	b, err := base64.RawURLEncoding.DecodeString(c)
	if err != nil {
		return false, "", "", err
	}
	parts := strings.Split(string(b), "\x00")
	if len(parts) != 3 || !uuidRE.MatchString(parts[2]) {
		return false, "", "", fmt.Errorf("bad cursor")
	}
	off, err := strconv.ParseBool(parts[0])
	return off, parts[1], parts[2], err
}

// GetDoctor is the full profile of an approved doctor.
func (s *Service) GetDoctor(ctx context.Context, id string) (*Doctor, error) {
	if !uuidRE.MatchString(id) {
		return nil, errDoctorNotFound
	}
	var d Doctor
	var fee int64
	var sum int
	err := s.db.QueryRow(ctx, `
		SELECT user_id, full_name, title, specialty, years, languages, modes::text[], fee_kobo,
		       rating_sum, rating_count, online, bio, credentials
		FROM doctors WHERE user_id = $1 AND status = 'approved'`, id).
		Scan(&d.ID, &d.FullName, &d.Title, &d.Specialty, &d.Years, &d.Languages, &d.Modes, &fee,
			&sum, &d.RatingCount, &d.Online, &d.Bio, &d.Credentials)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, errDoctorNotFound
	}
	if err != nil {
		return nil, err
	}
	d.finish(fee, sum)
	return &d, nil
}
