package booking

import (
	"testing"
	"time"
)

func at(s string) time.Time {
	t, err := time.ParseInLocation("2006-01-02 15:04", s, wat)
	if err != nil {
		panic(err)
	}
	return t
}

func TestConsultFee(t *testing.T) {
	cases := []struct {
		fee  int64
		mode string
		want int64
	}{
		{1_500_000, "video", 1_500_000},
		{1_500_000, "audio", 1_350_000},
		{1_500_000, "chat", 900_000},
		{1_234_500, "audio", 1_111_100}, // 11,110.50 naira rounds to 11,111
		{0, "chat", 0},
	}
	for _, c := range cases {
		if got := consultFee(c.fee, c.mode); got != c.want {
			t.Errorf("consultFee(%d, %s) = %d, want %d", c.fee, c.mode, got, c.want)
		}
	}
	p := priceFor(1_500_000, "video")
	if p.TotalKobo != 1_550_000 || p.ServiceFee != 50_000 {
		t.Errorf("price %+v", p)
	}
}

func TestRefund(t *testing.T) {
	start := at("2026-11-30 10:00")
	if q := refundFor(1_000_000, start, start.Add(-15*time.Minute)); q.RefundKobo != 1_000_000 {
		t.Errorf("15 min before: %+v", q)
	}
	if q := refundFor(1_000_000, start, start.Add(-14*time.Minute)); q.RefundKobo != 500_000 {
		t.Errorf("14 min before: %+v", q)
	}
	if q := refundFor(0, start, start); q.RefundKobo != 0 {
		t.Errorf("unpaid: %+v", q)
	}
}

func TestGenerateAndSubtract(t *testing.T) {
	// Monday 09:00-10:00 in 20 min slots, plus Tuesday 14:00-14:50 in 25 min (one 25 fits twice).
	rules := []rule{
		{Weekday: 1, Starts: 9 * 3600, Ends: 10 * 3600, SlotMins: 20},
		{Weekday: 2, Starts: 14 * 3600, Ends: 14*3600 + 50*60, SlotMins: 25},
		{Weekday: 1, Starts: 9 * 3600, Ends: 9*3600 + 20*60, SlotMins: 20}, // duplicate of the first slot
	}
	got := generate(rules, at("2026-11-30 00:00"), at("2026-12-01 23:59"))
	want := []string{"2026-11-30 09:00", "2026-11-30 09:20", "2026-11-30 09:40", "2026-12-01 14:00", "2026-12-01 14:25"}
	if len(got) != len(want) {
		t.Fatalf("got %d slots: %v", len(got), got)
	}
	for i, w := range want {
		if !got[i].Start.Equal(at(w)) {
			t.Errorf("slot %d = %v, want %s", i, got[i].Start.In(wat), w)
		}
	}

	// A range that starts mid-morning drops earlier slots.
	if n := len(generate(rules, at("2026-11-30 09:10"), at("2026-11-30 12:00"))); n != 2 {
		t.Errorf("mid-range: %d slots", n)
	}

	busy := []span{{at("2026-11-30 09:25"), at("2026-11-30 09:30")}}
	free := subtract(got, busy, at("2026-11-30 09:10"))
	if len(free) != 3 || !free[0].Start.Equal(at("2026-11-30 09:40")) {
		t.Errorf("free: %v", free)
	}
}

func TestCheckHours(t *testing.T) {
	ok := []Hours{{1, "09:00", "12:00", 20}, {1, "13:00", "17:00", 30}, {7, "10:00", "11:00", 60}}
	if _, err := checkHours(ok); err != nil {
		t.Fatal(err)
	}
	bad := [][]Hours{
		{{1, "09:00", "12:00", 20}, {1, "11:00", "13:00", 20}}, // overlap
		{{8, "09:00", "12:00", 20}},                            // weekday
		{{1, "12:00", "09:00", 20}},                            // backwards
		{{1, "09:00", "12:00", 25}},                            // slot size
		{{1, "9am", "12:00", 20}},                              // format
		{{1, "09:00", "09:30", 45}},                            // window shorter than a slot
	}
	for i, b := range bad {
		if _, err := checkHours(b); err != errBadHours {
			t.Errorf("case %d: got %v", i, err)
		}
	}
}

func TestTriage(t *testing.T) {
	r, err := CheckTriage(Triage{RedFlags: []string{"chest_pain"}})
	if err != nil || !r.RedFlag || r.Route != "emergency" {
		t.Fatal(err, r)
	}
	r, err = CheckTriage(Triage{})
	if err != nil || r.RedFlag || r.Route != "book" {
		t.Fatal(err, r)
	}
	if _, err := CheckTriage(Triage{RedFlags: []string{"made_up"}}); err != errUnknownFlag {
		t.Fatal(err)
	}
}
