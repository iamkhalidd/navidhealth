// Command navid-seed fills a development database with the demo doctors the
// apps were designed with, so the real API has someone to show and book.
// It refuses to run unless NAVID_ENV=dev, and running it twice changes nothing.
//
//	NAVID_ENV=dev DATABASE_URL=... navid-seed
//
// Every seeded doctor signs in with their folio number and the password
// "navid-demo-pass" (second step by SMS code, printed in the API log in dev).
package main

import (
	"context"
	"errors"
	"fmt"
	"os"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/database"
)

type doctor struct {
	folio, phone, name, specialty, credentials, bio string
	years                                           int
	languages, modes                                []string
	feeKobo                                         int64
	online                                          bool
	ratingSum, ratingCount                          int
}

var doctors = []doctor{
	{"MDCN/DEV/0001", "+2348090000001", "Tunde Bello", "Cardiology", "MBBS, FWACP",
		"Heart and blood pressure care for adults.", 12, []string{"en", "yo"}, []string{"video", "audio", "chat"}, 2500000, true, 1568, 320},
	{"MDCN/DEV/0002", "+2348090000002", "Kemi Adeyemi", "General", "MBBS",
		"Family doctor for everyday health worries.", 8, []string{"en", "yo"}, []string{"video", "audio", "chat"}, 1000000, true, 2458, 512},
	{"MDCN/DEV/0003", "+2348090000003", "Sarah Lin", "Cardiology", "MBBS, FMCP",
		"Heart rhythm problems and chest pain.", 15, []string{"en"}, []string{"video", "audio"}, 3000000, false, 931, 190},
	{"MDCN/DEV/0004", "+2348090000004", "Chidi Eze", "Dermatology", "MBBS, FMCP",
		"Skin, hair and nail problems.", 10, []string{"en", "ig"}, []string{"video", "chat"}, 1800000, true, 1176, 245},
	{"MDCN/DEV/0005", "+2348090000005", "Halima Yusuf", "Pediatrics", "MBBS, FWACP",
		"Care for babies, children and teenagers.", 9, []string{"en", "ha"}, []string{"video", "audio", "chat"}, 1500000, false, 1372, 280},
}

const password = "navid-demo-pass"

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "navid-seed:", err)
		os.Exit(1)
	}
}

func run() error {
	if os.Getenv("NAVID_ENV") != "dev" {
		return errors.New("only runs with NAVID_ENV=dev")
	}
	url := os.Getenv("DATABASE_URL")
	if url == "" {
		return errors.New("set DATABASE_URL")
	}
	ctx := context.Background()
	pool, err := database.Open(ctx, url, 2)
	if err != nil {
		return err
	}
	defer pool.Close()
	if _, err := database.Migrate(pool); err != nil {
		return err
	}
	hash, err := auth.HashPassword(password)
	if err != nil {
		return err
	}
	added := 0
	for _, d := range doctors {
		tx, err := pool.Begin(ctx)
		if err != nil {
			return err
		}
		var id string
		err = tx.QueryRow(ctx, `SELECT user_id FROM doctors WHERE folio_number = $1`, d.folio).Scan(&id)
		if err == nil {
			_ = tx.Rollback(ctx)
			continue
		}
		if err := tx.QueryRow(ctx, `INSERT INTO users (role, status, phone, password_hash) VALUES ('doctor', 'active', $1, $2) RETURNING id`,
			d.phone, hash).Scan(&id); err != nil {
			_ = tx.Rollback(ctx)
			return fmt.Errorf("%s: %w", d.name, err)
		}
		if _, err := tx.Exec(ctx, `INSERT INTO doctors (user_id, folio_number, full_name, specialty, credentials, bio, years,
				languages, modes, fee_kobo, status, approved_at, online, rating_sum, rating_count)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9::consult_mode[], $10, 'approved', now(), $11, $12, $13)`,
			id, d.folio, d.name, d.specialty, d.credentials, d.bio, d.years, d.languages, d.modes, d.feeKobo,
			d.online, d.ratingSum, d.ratingCount); err != nil {
			_ = tx.Rollback(ctx)
			return fmt.Errorf("%s: %w", d.name, err)
		}
		// Every day, 8 am to 8 pm Lagos time, 20-minute slots.
		if _, err := tx.Exec(ctx, `INSERT INTO availability_rules (doctor_id, weekday, starts, ends)
			SELECT $1, w, '08:00', '20:00' FROM generate_series(1, 7) w`, id); err != nil {
			_ = tx.Rollback(ctx)
			return err
		}
		if err := tx.Commit(ctx); err != nil {
			return err
		}
		added++
	}
	fmt.Printf("seeded %d doctors (%d already there); doctor password: %s\n", added, len(doctors)-added, password)
	return nil
}
