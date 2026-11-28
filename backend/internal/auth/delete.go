package auth

import (
	"context"
	"errors"
	"fmt"
	"net/http"

	"github.com/jackc/pgx/v5"
)

var errNoPhone = e(http.StatusConflict, "no_phone", "This account has no phone number to send a code to. Please contact support.")

// SendDeleteCode texts the code a patient types to confirm deleting their account.
func (s *Service) SendDeleteCode(ctx context.Context, userID string) (*CodeSent, error) {
	phone, err := s.patientPhone(ctx, userID)
	if err != nil {
		return nil, err
	}
	return s.sendCode(ctx, phone, "delete_account", func(code string) string {
		return fmt.Sprintf("Your Navid code to DELETE your account is %s. If you didn't ask for this, ignore this text and don't share the code.", code)
	})
}

// CheckDeleteCode uses up the delete code. Wrong tries count.
func (s *Service) CheckDeleteCode(ctx context.Context, userID, code string) error {
	phone, err := s.patientPhone(ctx, userID)
	if err != nil {
		return err
	}
	return s.useCode(ctx, phone, "delete_account", code)
}

func (s *Service) patientPhone(ctx context.Context, userID string) (string, error) {
	var phone *string
	err := s.db.QueryRow(ctx, `SELECT phone FROM users WHERE id = $1 AND role = 'patient'`, userID).Scan(&phone)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", errSessionEnded
	}
	if err != nil {
		return "", err
	}
	if phone == nil {
		return "", errNoPhone
	}
	return *phone, nil
}
