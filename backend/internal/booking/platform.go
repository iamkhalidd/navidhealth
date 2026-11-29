package booking

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"
)

// Platform-wide rules the admins set in Settings.

const defaultPauseMessage = "New bookings are paused for a short while. Please try again later."

// checkBookingsOpen fails when an admin has paused new bookings.
func checkBookingsOpen(ctx context.Context, q querier) error {
	var paused bool
	var msg *string
	err := q.QueryRow(ctx, `SELECT bookings_paused, pause_message FROM platform_settings WHERE id`).Scan(&paused, &msg)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	if !paused {
		return nil
	}
	text := defaultPauseMessage
	if msg != nil && strings.TrimSpace(*msg) != "" {
		text = strings.TrimSpace(*msg)
	}
	return e(http.StatusServiceUnavailable, "bookings_paused", text)
}

// checkFeeRange fails when a fee is outside the range the admins allow.
func checkFeeRange(ctx context.Context, q querier, fee int64) error {
	var lo, hi int64
	err := q.QueryRow(ctx, `SELECT fee_min_kobo, fee_max_kobo FROM platform_settings WHERE id`).Scan(&lo, &hi)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	if fee < lo || fee > hi {
		return e(http.StatusBadRequest, "fee_out_of_range",
			fmt.Sprintf("Fees must be between %s and %s.", naira(lo), naira(hi)))
	}
	return nil
}

func naira(kobo int64) string {
	n := strconv.FormatInt(kobo/100, 10)
	var b strings.Builder
	for i, c := range n {
		if i > 0 && (len(n)-i)%3 == 0 {
			b.WriteByte(',')
		}
		b.WriteRune(c)
	}
	return "₦" + b.String()
}
