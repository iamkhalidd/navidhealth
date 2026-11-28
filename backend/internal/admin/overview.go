package admin

import (
	"context"
	"fmt"
	"math"
	"time"
)

// Metric is one number on the overview, with the same definition as the
// success metrics board.
type Metric struct {
	Key     string   `json:"key"`
	Label   string   `json:"label"`
	Value   *float64 `json:"value"`   // nil when there's nothing to measure yet
	Display string   `json:"display"` // "412", "18%", "6 min", "4.7", "—"
	Target  string   `json:"target"`
	OnTrack *bool    `json:"on_track"`
}

type FunnelStep struct {
	Step  string `json:"step"`
	Count int64  `json:"count"`
}

type Queue struct {
	Key   string `json:"key"`
	Label string `json:"label"`
	Count int64  `json:"count"`
	Route string `json:"route"`
}

type Overview struct {
	Period string       `json:"period"` // today, week, month
	From   time.Time    `json:"from"`
	To     time.Time    `json:"to"`
	KPIs   []Metric     `json:"kpis"`
	Funnel []FunnelStep `json:"funnel"`
	// BiggestDrop is the index of the funnel step that loses the most people.
	BiggestDrop int     `json:"biggest_drop"`
	Queues      []Queue `json:"queues"`
}

// window is the period being shown: today (from midnight in Lagos), the last
// 7 days or the last 30.
func (s *Service) window(period string) (from, to time.Time, err error) {
	to = s.now()
	switch period {
	case "", "today":
		l := to.In(lagos)
		from = time.Date(l.Year(), l.Month(), l.Day(), 0, 0, 0, 0, lagos)
	case "week":
		from = to.Add(-7 * 24 * time.Hour)
	case "month":
		from = to.Add(-30 * 24 * time.Hour)
	default:
		err = bad("bad_period", "Choose today, week or month.")
	}
	return
}

// Overview is the admin home: key numbers against targets, the booking
// funnel and the queues waiting for a person.
func (s *Service) Overview(ctx context.Context, period string) (*Overview, error) {
	from, to, err := s.window(period)
	if err != nil {
		return nil, err
	}
	if period == "" {
		period = "today"
	}
	out := &Overview{Period: period, From: from.UTC(), To: to.UTC()}

	// Consults whose slot starts in the window.
	var completed, completedBefore int64
	var held, paid, joined, completedFunnel int64
	var waitSecs, rating *float64
	var paidPayments, refundsN int64
	span := to.Sub(from)
	err = s.db.QueryRow(ctx, `
		WITH c AS (
		  -- Each funnel step counts only consults that passed the step before it.
		  -- A free consult (price 0) counts as paid.
		  SELECT c.*, (c.price_kobo = 0 OR EXISTS (SELECT 1 FROM payments p WHERE p.consult_id = c.id AND p.paid_at IS NOT NULL)) AS paid
		  FROM consults c WHERE c.created_at >= $1 AND c.created_at < $2)
		SELECT
		  (SELECT count(*) FROM consults WHERE status = 'completed' AND lower(during) >= $1 AND lower(during) < $2),
		  (SELECT count(*) FROM consults WHERE status = 'completed' AND lower(during) >= $3 AND lower(during) < $1),
		  (SELECT count(*) FROM c),
		  (SELECT count(*) FROM c WHERE paid),
		  (SELECT count(*) FROM c WHERE paid AND started_at IS NOT NULL),
		  (SELECT count(*) FROM c WHERE paid AND started_at IS NOT NULL AND status = 'completed'),
		  (SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM started_at - waiting_since))
		     FROM consults WHERE started_at >= $1 AND started_at < $2 AND waiting_since IS NOT NULL AND started_at >= waiting_since),
		  (SELECT count(*) FROM payments WHERE paid_at >= $1 AND paid_at < $2),
		  (SELECT count(*) FROM refunds WHERE created_at >= $1 AND created_at < $2 AND status <> 'rejected'),
		  (SELECT avg(stars)::float8 FROM ratings WHERE created_at >= $1 AND created_at < $2)`,
		from, to, from.Add(-span)).Scan(&completed, &completedBefore, &held, &paid, &joined, &completedFunnel, &waitSecs, &paidPayments, &refundsN, &rating)
	if err != nil {
		return nil, err
	}

	yes := func(b bool) *bool { return &b }
	f := func(v float64) *float64 { return &v }

	done := Metric{Key: "completed_consults", Label: "Completed consults", Value: f(float64(completed)),
		Display: withCommas(completed), Target: "Goal: up each period", OnTrack: yes(completed >= completedBefore)}

	drop := Metric{Key: "payment_drop_off", Label: "Drop-off at payment", Target: "Target under 15%", Display: "—"}
	if held > 0 {
		v := 100 * float64(held-paid) / float64(held)
		drop.Value, drop.Display, drop.OnTrack = f(round1(v)), pct(v), yes(v < 15)
	}

	wait := Metric{Key: "median_wait", Label: "Median wait to join", Target: "Target under 5 min", Display: "—"}
	if waitSecs != nil {
		m := *waitSecs / 60
		wait.Value, wait.Display, wait.OnTrack = f(round1(m)), fmt.Sprintf("%.0f min", math.Round(m)), yes(m < 5)
	}

	refund := Metric{Key: "refund_rate", Label: "Refund rate", Target: "Target under 3%", Display: "—"}
	if paidPayments > 0 {
		v := 100 * float64(refundsN) / float64(paidPayments)
		refund.Value, refund.Display, refund.OnTrack = f(round1(v)), pct(v), yes(v < 3)
	}

	stars := Metric{Key: "average_rating", Label: "Average rating", Target: "Target 4.5 or more", Display: "—"}
	if rating != nil {
		stars.Value, stars.Display, stars.OnTrack = f(round1(*rating)), fmt.Sprintf("%.1f", *rating), yes(round1(*rating) >= 4.5)
	}
	out.KPIs = []Metric{done, drop, wait, refund, stars}

	// "Started booking" needs app events, which the API doesn't collect yet:
	// the funnel starts when a time is picked (the slot hold).
	out.Funnel = []FunnelStep{
		{"Picked a time", held},
		{"Paid", paid},
		{"Joined the call", joined},
		{"Completed", completedFunnel},
	}
	out.BiggestDrop = biggestDrop(out.Funnel)

	var applicants, refundsWaiting, tickets, clinical, pending int64
	if err := s.db.QueryRow(ctx, `SELECT
		  (SELECT count(*) FROM doctors WHERE status IN ('applied', 'more_info')),
		  (SELECT count(*) FROM refunds WHERE status IN ('requested', 'awaiting_second_approval')),
		  (SELECT count(*) FROM support_tickets WHERE status IN ('open', 'waiting') AND kind <> 'clinical_complaint'),
		  (SELECT count(*) FROM support_tickets WHERE kind = 'clinical_complaint' AND status <> 'resolved'),
		  (SELECT count(*) FROM partners WHERE status = 'pending')`).
		Scan(&applicants, &refundsWaiting, &tickets, &clinical, &pending); err != nil {
		return nil, err
	}
	out.Queues = []Queue{
		{"applicants", "Doctor applications", applicants, "/admin/doctors"},
		{"refunds", "Refunds to approve", refundsWaiting, "/admin/support?f=refunds"},
		{"tickets", "Open support tickets", tickets, "/admin/support"},
		{"clinical", "Clinical complaints (medical director)", clinical, "/admin/support?f=complaints"},
		{"partners", "Partners waiting for documents", pending, "/admin/partners"},
	}
	return out, nil
}

// biggestDrop is the step (from the second on) that keeps the smallest share.
func biggestDrop(steps []FunnelStep) int {
	at, worst := 1, -1.0
	for i := 1; i < len(steps); i++ {
		lost := 0.0
		if steps[i-1].Count > 0 {
			lost = 1 - float64(steps[i].Count)/float64(steps[i-1].Count)
		}
		if lost > worst {
			at, worst = i, lost
		}
	}
	return at
}

func round1(v float64) float64 { return math.Round(v*10) / 10 }

func pct(v float64) string {
	if v != 0 && math.Abs(v) < 10 {
		return fmt.Sprintf("%.1f%%", v)
	}
	return fmt.Sprintf("%.0f%%", v)
}

func withCommas(n int64) string { return naira(n * 100)[len("₦"):] }
