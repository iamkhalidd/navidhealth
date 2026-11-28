// Package ratelimit is a small in-memory limiter per client IP. It is enough
// for one API instance; with several instances, move it to Redis or Postgres.
package ratelimit

import (
	"net"
	"net/http"
	"strconv"
	"sync"
	"time"

	"github.com/navid/backend/internal/platform/httpx"
)

// Limiter allows Max requests per Window for each key (fixed window).
type Limiter struct {
	Max    int
	Window time.Duration
	Now    func() time.Time

	mu      sync.Mutex
	buckets map[string]*bucket
	swept   time.Time
}

type bucket struct {
	start time.Time
	count int
}

func New(max int, window time.Duration) *Limiter {
	return &Limiter{Max: max, Window: window, Now: time.Now, buckets: map[string]*bucket{}}
}

// Allow counts one request for key and reports whether it is within the
// limit, and if not, how long until it is.
func (l *Limiter) Allow(key string) (bool, time.Duration) {
	now := l.Now()
	l.mu.Lock()
	defer l.mu.Unlock()

	if now.Sub(l.swept) > l.Window {
		for k, b := range l.buckets {
			if now.Sub(b.start) >= l.Window {
				delete(l.buckets, k)
			}
		}
		l.swept = now
	}
	b, ok := l.buckets[key]
	if !ok || now.Sub(b.start) >= l.Window {
		b = &bucket{start: now}
		l.buckets[key] = b
	}
	if b.count >= l.Max {
		return false, b.start.Add(l.Window).Sub(now)
	}
	b.count++
	return true, 0
}

var errTooMany = httpx.NewError(http.StatusTooManyRequests, "rate_limited", "Too many requests. Please wait a minute and try again.")

// Middleware limits by the peer IP.
func (l *Limiter) Middleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		host, _, err := net.SplitHostPort(r.RemoteAddr)
		if err != nil {
			host = r.RemoteAddr
		}
		if ok, wait := l.Allow(host); !ok {
			w.Header().Set("Retry-After", strconv.Itoa(int(wait.Seconds())+1))
			httpx.Fail(w, r, errTooMany)
			return
		}
		next.ServeHTTP(w, r)
	})
}
