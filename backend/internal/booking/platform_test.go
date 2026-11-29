package booking

import (
	"context"
	"errors"
	"testing"

	"github.com/navid/backend/internal/platform/httpx"
)

// Runs in a rolled-back transaction: the settings row is shared by every
// test using this database.
func TestPlatformRules(t *testing.T) {
	setup(t)
	ctx := context.Background()
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)

	code := func(err error) string {
		var he *httpx.Error
		if errors.As(err, &he) {
			return he.Code + ": " + he.Message
		}
		if err != nil {
			return err.Error()
		}
		return ""
	}

	if _, err := tx.Exec(ctx, `UPDATE platform_settings SET bookings_paused = false, fee_min_kobo = 0, fee_max_kobo = 10000000`); err != nil {
		t.Fatal(err)
	}
	if err := checkBookingsOpen(ctx, tx); err != nil {
		t.Fatal(err)
	}
	if err := checkFeeRange(ctx, tx, 2_500_000); err != nil {
		t.Fatal(err)
	}

	if _, err := tx.Exec(ctx, `UPDATE platform_settings SET bookings_paused = true, pause_message = 'Back at 6pm.',
		fee_min_kobo = 500000, fee_max_kobo = 5000000`); err != nil {
		t.Fatal(err)
	}
	if got := code(checkBookingsOpen(ctx, tx)); got != "bookings_paused: Back at 6pm." {
		t.Fatalf("paused: %q", got)
	}
	if got := code(checkFeeRange(ctx, tx, 400_000)); got != "fee_out_of_range: Fees must be between ₦5,000 and ₦50,000." {
		t.Fatalf("too low: %q", got)
	}
	if err := checkFeeRange(ctx, tx, 5_000_000); err != nil {
		t.Fatalf("top of range: %v", err)
	}

	if _, err := tx.Exec(ctx, `UPDATE platform_settings SET pause_message = NULL`); err != nil {
		t.Fatal(err)
	}
	if got := code(checkBookingsOpen(ctx, tx)); got != "bookings_paused: "+defaultPauseMessage {
		t.Fatalf("default message: %q", got)
	}
}
