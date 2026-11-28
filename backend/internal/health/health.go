// Package health answers load balancer and uptime checks.
package health

import (
	"context"
	"net/http"
	"time"

	"github.com/navid/backend/internal/platform/httpx"
)

// Pinger is anything that can say the database is reachable (pgxpool.Pool).
type Pinger interface {
	Ping(ctx context.Context) error
}

type Handler struct {
	DB      Pinger
	Version string // build version, e.g. a git sha
}

// Live: the process is up. Never touches the database, so a slow database
// doesn't get healthy servers restarted.
func (h Handler) Live(w http.ResponseWriter, r *http.Request) {
	httpx.JSON(w, http.StatusOK, map[string]string{"status": "ok", "version": h.Version})
}

// Ready: the server can take traffic (database answers within 2 s).
func (h Handler) Ready(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()
	if err := h.DB.Ping(ctx); err != nil {
		httpx.JSON(w, http.StatusServiceUnavailable, map[string]string{"status": "unavailable", "database": "down"})
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]string{"status": "ok", "database": "up"})
}
