// Package booking covers the doctors directory, free slots, booking holds
// and the consult list, plus the doctor's own hours and time blocks.
package booking

import (
	"net/http"
	"time"

	"github.com/navid/backend/internal/platform/httpx"
)

// Nigeria has no daylight saving, so a fixed zone is exact and needs no tzdata.
var wat = time.FixedZone("WAT", 60*60)

const (
	holdFor        = 5 * time.Minute  // a tapped slot is kept this long for payment
	bookingLead    = 10 * time.Minute // earliest a slot can start from now
	freeChangeLead = 15 * time.Minute // free cancel or move up to this long before
	maxHoldsAtOnce = 3
	maxSlotRange   = 14 * 24 * time.Hour
	bookAhead      = 60 * 24 * time.Hour
	serviceFeeKobo = 50_000 // ₦500, added to every consult
)

var modes = map[string]bool{"video": true, "audio": true, "chat": true}

// consultFee is the doctor's share for a mode. fee_kobo is the video price;
// audio is 90% and chat 60%, rounded to whole naira.
func consultFee(videoFeeKobo int64, mode string) int64 {
	pct := int64(100)
	switch mode {
	case "audio":
		pct = 90
	case "chat":
		pct = 60
	}
	return (videoFeeKobo*pct/100 + 50) / 100 * 100
}

// Price is what the patient pays for one mode. Prices include fees.
type Price struct {
	Mode       string `json:"mode"`
	FeeKobo    int64  `json:"consult_fee_kobo"`
	ServiceFee int64  `json:"service_fee_kobo"`
	TotalKobo  int64  `json:"total_kobo"`
}

func priceFor(videoFeeKobo int64, mode string) Price {
	f := consultFee(videoFeeKobo, mode)
	return Price{Mode: mode, FeeKobo: f, ServiceFee: serviceFeeKobo, TotalKobo: f + serviceFeeKobo}
}

// RefundQuote says what cancelling now would give back.
type RefundQuote struct {
	RefundKobo int64  `json:"refund_kobo"`
	PaidKobo   int64  `json:"paid_kobo"`
	Rule       string `json:"rule"`
}

// refundFor applies the rule the app shows: free to cancel up to 15 minutes
// before the start, 50% after that.
func refundFor(paid int64, start, now time.Time) RefundQuote {
	if paid == 0 {
		return RefundQuote{Rule: "Nothing has been paid, so there's nothing to refund."}
	}
	if !now.After(start.Add(-freeChangeLead)) {
		return RefundQuote{RefundKobo: paid, PaidKobo: paid, Rule: "Full refund: it's more than 15 minutes before the start."}
	}
	return RefundQuote{RefundKobo: paid / 2, PaidKobo: paid, Rule: "50% refund: it's less than 15 minutes before the start."}
}

// Red flags from the safety check. Any one means: don't book, get help now.
var redFlags = map[string]string{
	"chest_pain":      "Chest pain, pressure or tightness",
	"breathing":       "Struggling to breathe",
	"stroke_signs":    "Face drooping, weak arm or slurred speech",
	"fainted_seizure": "Fainted, very confused, or had a seizure",
	"heavy_bleeding":  "Heavy bleeding that won't stop",
	"swelling":        "Swelling of the lips, tongue or throat",
	"pregnancy":       "Pregnant with bleeding, severe pain or fewer baby movements",
	"self_harm":       "Thoughts of ending your life or harming yourself",
}

func e(status int, code, msg string) *httpx.Error { return httpx.NewError(status, code, msg) }

var (
	errDoctorNotFound = e(http.StatusNotFound, "doctor_not_found", "We couldn't find that doctor.")
	errBadMode        = e(http.StatusBadRequest, "mode_not_offered", "This doctor doesn't offer that kind of consult.")
	errSlotNotOffered = e(http.StatusBadRequest, "slot_not_offered", "That time isn't one of the doctor's slots.")
	errSlotTaken      = e(http.StatusConflict, "slot_taken", "That time was just booked. Please pick another.")
	errSlotTooSoon    = e(http.StatusBadRequest, "slot_too_soon", "That time is too soon. Please pick a later slot.")
	errSlotTooFar     = e(http.StatusBadRequest, "slot_too_far", "You can book up to 60 days ahead.")
	errPatientBusy    = e(http.StatusConflict, "patient_busy", "This patient already has a consult at that time.")
	errTooManyHolds   = e(http.StatusTooManyRequests, "too_many_holds", "You're holding too many slots. Pay for one or let them go first.")
	errAccountClosing = e(http.StatusConflict, "account_closing", "This account is set to be deleted. Keep the account first to book a visit.")
	errRedFlag        = e(http.StatusUnprocessableEntity, "red_flag", "This needs urgent care, not a booking. Call 112 or go to the nearest emergency unit now.")
	errUnknownFlag    = e(http.StatusBadRequest, "bad_triage", "The safety answers couldn't be read.")
	errNoName         = e(http.StatusConflict, "profile_incomplete", "Add the patient's full name before booking.")
	errBadReason      = e(http.StatusBadRequest, "bad_reason", "Tell the doctor briefly why you're booking (up to 500 characters).")
	errBadTime        = e(http.StatusBadRequest, "bad_time", "Times must look like 2026-11-26T09:00:00Z.")
	errBadRange       = e(http.StatusBadRequest, "bad_range", "Pick a range of up to 14 days.")
	errConsultGone    = e(http.StatusNotFound, "not_found", "We couldn't find that consult.")
	errCannotCancel   = e(http.StatusConflict, "cannot_cancel", "This consult can't be cancelled any more.")
	errTooLateToMove  = e(http.StatusConflict, "too_late_to_move", "It's too close to the start to move this consult. You can still cancel.")
	errCannotRate     = e(http.StatusConflict, "cannot_rate", "You can rate a consult once it's finished.")
	errAlreadyRated   = e(http.StatusConflict, "already_rated", "You've already rated this consult.")
	errBadStars       = e(http.StatusBadRequest, "bad_stars", "Pick 1 to 5 stars.")
	errBlockOverlap   = e(http.StatusConflict, "block_overlap", "That overlaps time you've already blocked.")
	errBadHours       = e(http.StatusBadRequest, "bad_hours", "Check your hours: each day's times must not overlap, and slots are 10 to 60 minutes.")
	errBadProfile     = e(http.StatusBadRequest, "bad_profile", "Check your profile details.")
)
