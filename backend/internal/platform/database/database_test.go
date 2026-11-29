package database

import (
	"context"
	"os"
	"testing"
)

// Runs only when TEST_DATABASE_URL points at a throwaway database.
func TestMigrateTwice(t *testing.T) {
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	ctx := context.Background()
	pool, err := Open(ctx, url, 2)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()

	v1, err := Migrate(pool)
	if err != nil {
		t.Fatal(err)
	}
	v2, err := Migrate(pool) // second run must be a no-op
	if err != nil || v1 != v2 || v1 < 1 {
		t.Fatalf("versions %d then %d, err %v", v1, v2, err)
	}

	var n int
	if err := pool.QueryRow(ctx,
		`select count(*) from information_schema.tables where table_schema = 'public' and table_name <> 'schema_migrations'`,
	).Scan(&n); err != nil {
		t.Fatal(err)
	}
	if n != 52 {
		t.Fatalf("expected 52 tables, got %d", n)
	}
}
