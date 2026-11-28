package auth

import (
	"context"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/navid/backend/internal/platform/httpx"
)

// ProfileUpdate changes the signed-in user's basics. Nil fields are left alone.
// Name, birth date and sex apply to patients only.
type ProfileUpdate struct {
	FullName    *string `json:"full_name"`
	DateOfBirth *string `json:"date_of_birth"` // YYYY-MM-DD
	Sex         *string `json:"sex"`           // female, male, other
	Language    *string `json:"language"`      // en, pcm, yo, ha, ig
}

var languages = map[string]bool{"en": true, "pcm": true, "yo": true, "ha": true, "ig": true}

func bad(code, msg string) *httpx.Error { return httpx.NewError(http.StatusBadRequest, code, msg) }

func (s *Service) UpdateProfile(ctx context.Context, c *Claims, u ProfileUpdate) error {
	now := s.now()
	var dob *time.Time
	if u.FullName != nil {
		n := strings.Join(strings.Fields(*u.FullName), " ")
		if l := utf8.RuneCountInString(n); l < 2 || l > 100 {
			return bad("bad_name", "Enter your full name.")
		}
		u.FullName = &n
	}
	if u.DateOfBirth != nil {
		d, err := time.Parse("2006-01-02", *u.DateOfBirth)
		if err != nil || d.After(now) || d.Before(now.AddDate(-130, 0, 0)) {
			return bad("bad_date_of_birth", "Enter a real date of birth.")
		}
		dob = &d
	}
	if u.Sex != nil && *u.Sex != "female" && *u.Sex != "male" && *u.Sex != "other" {
		return bad("bad_sex", "Choose female, male or other.")
	}
	if u.Language != nil && !languages[*u.Language] {
		return bad("bad_language", "Choose English, Pidgin, Yoruba, Hausa or Igbo.")
	}
	patientOnly := u.FullName != nil || u.DateOfBirth != nil || u.Sex != nil
	if patientOnly && c.Role != "patient" {
		return httpx.NewError(http.StatusForbidden, "forbidden", "Clinician details are changed in the doctor profile.")
	}

	return s.tx(ctx, func(tx pgx.Tx) error {
		if u.Language != nil {
			if _, err := tx.Exec(ctx, `UPDATE users SET language = $2, updated_at = $3 WHERE id = $1`, c.UserID(), *u.Language, now); err != nil {
				return err
			}
		}
		if !patientOnly {
			return nil
		}
		_, err := tx.Exec(ctx, `
			UPDATE patients SET
			  full_name     = coalesce($2, full_name),
			  date_of_birth = coalesce($3, date_of_birth),
			  sex           = coalesce($4, sex),
			  updated_at    = $5
			WHERE user_id = $1`, c.UserID(), u.FullName, dob, u.Sex, now)
		return err
	})
}

func (s *Service) handleUpdateProfile(w http.ResponseWriter, r *http.Request) error {
	var in ProfileUpdate
	if err := decode(r, &in); err != nil {
		return err
	}
	c := ClaimsFrom(r.Context())
	if err := s.UpdateProfile(r.Context(), c, in); err != nil {
		return err
	}
	return s.handleMe(w, r)
}
