// Package db holds the SQL migrations, embedded so the binary carries them.
package db

import "embed"

//go:embed migrations/*.sql
var Migrations embed.FS
