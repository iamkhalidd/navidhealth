package admin

import (
	"context"
	"net/netip"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"
)

// Requirements are what a partner sends before going live.
var Requirements = []string{"licence", "superintendent", "payout", "test_scan"}

type Partner struct {
	ID           string    `json:"id"`
	Type         string    `json:"type"` // pharmacy, lab
	Name         string    `json:"name"`
	Area         string    `json:"area"`
	Address      *string   `json:"address"`
	Phone        *string   `json:"phone"`
	Status       string    `json:"status"` // pending, active, paused
	Received     []string  `json:"received"`
	Missing      []string  `json:"missing"`
	PausedReason *string   `json:"paused_reason"`
	Staff        int       `json:"staff"`
	CreatedAt    time.Time `json:"created_at"`
}

const partnerCols = `p.id, p.type::text, p.name, p.area, p.address, p.phone, p.status::text, p.received, p.paused_reason,
	(SELECT count(*) FROM partner_staff s WHERE s.partner_id = p.id), p.created_at`

func scanPartner(r pgx.Row) (*Partner, error) {
	var p Partner
	if err := r.Scan(&p.ID, &p.Type, &p.Name, &p.Area, &p.Address, &p.Phone, &p.Status, &p.Received, &p.PausedReason, &p.Staff, &p.CreatedAt); err != nil {
		return nil, err
	}
	p.CreatedAt = p.CreatedAt.UTC()
	p.Missing = []string{}
	for _, r := range Requirements {
		if !slices.Contains(p.Received, r) {
			p.Missing = append(p.Missing, r)
		}
	}
	return &p, nil
}

// Partners lists pharmacies or labs (or both when kind is empty).
func (s *Service) Partners(ctx context.Context, kind string) ([]*Partner, error) {
	if kind != "" && kind != "pharmacy" && kind != "lab" {
		return nil, bad("bad_type", "Choose pharmacy or lab.")
	}
	rows, err := s.db.Query(ctx, `SELECT `+partnerCols+` FROM partners p
		WHERE $1 = '' OR p.type::text = $1 ORDER BY p.type, p.area, p.name`, kind)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []*Partner{}
	for rows.Next() {
		p, err := scanPartner(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, rows.Err()
}

type NewPartner struct {
	Type    string `json:"type"`
	Name    string `json:"name"`
	Area    string `json:"area"`
	Address string `json:"address"`
	Phone   string `json:"phone"`
}

// AddPartner adds a pharmacy or lab. It stays pending until all four items are in.
func (s *Service) AddPartner(ctx context.Context, adminID string, in NewPartner, ip netip.Addr) (*Partner, error) {
	if in.Type != "pharmacy" && in.Type != "lab" {
		return nil, bad("bad_type", "Choose pharmacy or lab.")
	}
	name, area := clean(in.Name, 120), clean(in.Area, 80)
	if name == "" || area == "" {
		return nil, bad("name_required", "Add the partner's name and area.")
	}
	var out *Partner
	err := s.tx(ctx, func(tx pgx.Tx) error {
		var id string
		if err := tx.QueryRow(ctx, `INSERT INTO partners (type, name, area, address, phone, created_at, updated_at)
			VALUES ($1, $2, $3, nullif($4, ''), nullif($5, ''), $6, $6) RETURNING id`,
			in.Type, name, area, clean(in.Address, 200), clean(in.Phone, 30), s.now()).Scan(&id); err != nil {
			return err
		}
		if err := logAccess(ctx, tx, adminID, "", "partner", "change", "partner", id, ip, "added"); err != nil {
			return err
		}
		var err error
		out, err = scanPartner(tx.QueryRow(ctx, `SELECT `+partnerCols+` FROM partners p WHERE p.id = $1`, id))
		return err
	})
	return out, err
}

type PartnerChange struct {
	Name     *string   `json:"name"`
	Area     *string   `json:"area"`
	Address  *string   `json:"address"`
	Phone    *string   `json:"phone"`
	Received *[]string `json:"received"`
	Status   *string   `json:"status"` // active, paused
	Reason   string    `json:"reason"` // why it's paused
}

// UpdatePartner edits a partner, ticks off what's been received, and
// activates, pauses or resumes it. A pause hides it from patients at once:
// the lab list and the pharmacist and lab sign-ins only see active partners.
func (s *Service) UpdatePartner(ctx context.Context, adminID, id string, in PartnerChange, ip netip.Addr) (*Partner, error) {
	if !isUUID(id) {
		return nil, errNotFound
	}
	var out *Partner
	err := s.tx(ctx, func(tx pgx.Tx) error {
		p, err := scanPartner(tx.QueryRow(ctx, `SELECT `+partnerCols+` FROM partners p WHERE p.id = $1 FOR UPDATE`, id))
		if err != nil {
			return notFound(err)
		}
		what := "edited"
		if in.Name != nil {
			if p.Name = clean(*in.Name, 120); p.Name == "" {
				return bad("name_required", "Add the partner's name.")
			}
		}
		if in.Area != nil {
			if p.Area = clean(*in.Area, 80); p.Area == "" {
				return bad("name_required", "Add the partner's area.")
			}
		}
		address, phone := deref(p.Address), deref(p.Phone)
		if in.Address != nil {
			address = clean(*in.Address, 200)
		}
		if in.Phone != nil {
			phone = clean(*in.Phone, 30)
		}
		if in.Received != nil {
			got := []string{}
			for _, r := range *in.Received {
				if !slices.Contains(Requirements, r) {
					return bad("bad_item", "That item isn't one of licence, superintendent, payout or test scan.")
				}
				if !slices.Contains(got, r) {
					got = append(got, r)
				}
			}
			p.Received = got
		}
		var paused *string = p.PausedReason
		if in.Status != nil {
			switch *in.Status {
			case "active":
				for _, r := range Requirements {
					if !slices.Contains(p.Received, r) {
						return conflict("partner_incomplete", "This partner stays pending until licence, superintendent, payout and test scan are all in.")
					}
				}
				if p.Status == "paused" {
					what = "resumed"
				} else if p.Status == "pending" {
					what = "activated"
				}
				paused = nil
			case "paused":
				if p.Status == "pending" {
					return conflict("not_active", "Only an active partner can be paused.")
				}
				reason := clean(in.Reason, 300)
				if reason == "" {
					return bad("reason_required", "Say why this partner is paused.")
				}
				paused, what = &reason, "paused"
			default:
				return bad("bad_status", "Choose active or paused.")
			}
			p.Status = *in.Status
		} else if p.Status == "active" && in.Received != nil {
			for _, r := range Requirements {
				if !slices.Contains(p.Received, r) {
					return conflict("partner_incomplete", "An active partner needs all four items. Pause it instead.")
				}
			}
		}
		if _, err := tx.Exec(ctx, `UPDATE partners SET name = $2, area = $3, address = nullif($4, ''), phone = nullif($5, ''),
			received = $6, status = $7, paused_reason = $8 WHERE id = $1`,
			id, p.Name, p.Area, address, phone, p.Received, p.Status, paused); err != nil {
			return err
		}
		if err := logAccess(ctx, tx, adminID, "", "partner", "change", "partner", id, ip, what); err != nil {
			return err
		}
		out, err = scanPartner(tx.QueryRow(ctx, `SELECT `+partnerCols+` FROM partners p WHERE p.id = $1`, id))
		return err
	})
	return out, err
}

func deref(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}
