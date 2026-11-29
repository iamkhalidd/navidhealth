// Command navid-admin adds an admin account. The admin signs in on the web
// with email and password, gets an SMS code the first time, and must set up
// an authenticator app (/v1/me/totp) before the console opens.
//
//	DATABASE_URL=... NAVID_ADMIN_PASSWORD=... navid-admin -email ops@navid.ng -name "Funke Adebayo" -phone 08035550142
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"os"
	"strings"

	"github.com/navid/backend/internal/admin"
	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/database"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "navid-admin:", err)
		os.Exit(1)
	}
}

func run() error {
	email := flag.String("email", "", "sign-in email (required)")
	name := flag.String("name", "", "name shown on decisions (required)")
	phone := flag.String("phone", "", "phone for the first SMS code (required)")
	role := flag.String("role", "super", "admin role: super, medical, support or finance")
	flag.Parse()

	url := os.Getenv("DATABASE_URL")
	password := os.Getenv("NAVID_ADMIN_PASSWORD")
	switch {
	case url == "":
		return errors.New("set DATABASE_URL")
	case !strings.Contains(*email, "@"), strings.TrimSpace(*name) == "", *phone == "":
		flag.Usage()
		return errors.New("-email, -name and -phone are required")
	case !admin.Can(*role, admin.PermOverview):
		return errors.New("-role must be super, medical, support or finance")
	case len(password) < auth.MinPasswordLen:
		return fmt.Errorf("set NAVID_ADMIN_PASSWORD (at least %d characters)", auth.MinPasswordLen)
	}
	p, err := auth.NormalizePhone(*phone)
	if err != nil {
		return err
	}
	hash, err := auth.HashPassword(password)
	if err != nil {
		return err
	}
	ctx := context.Background()
	pool, err := database.Open(ctx, url, 2)
	if err != nil {
		return err
	}
	defer pool.Close()
	var id string
	err = pool.QueryRow(ctx, `INSERT INTO users (role, email, phone, password_hash, display_name, admin_role)
		VALUES ('admin', $1, $2, $3, $4, $5) RETURNING id`, strings.TrimSpace(*email), p, hash, strings.TrimSpace(*name), *role).Scan(&id)
	if err != nil {
		return err
	}
	fmt.Println("admin created:", id)
	return nil
}
