package server

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/go-chi/chi/v5"

	"github.com/navid/backend/internal/platform/httpx"
)

type fakeDB struct{ err error }

func (f fakeDB) Ping(context.Context) error { return f.err }

func do(t *testing.T, h http.Handler, method, path string, hdr map[string]string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequest(method, path, nil)
	for k, v := range hdr {
		req.Header.Set(k, v)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

func TestHealth(t *testing.T) {
	h := New(Deps{DB: fakeDB{}, Version: "abc123"})

	rec := do(t, h, "GET", "/healthz", nil)
	if rec.Code != 200 || !json.Valid(rec.Body.Bytes()) {
		t.Fatalf("healthz: %d %s", rec.Code, rec.Body)
	}
	if rec.Header().Get("X-Request-ID") == "" || rec.Header().Get("X-Content-Type-Options") != "nosniff" {
		t.Fatal("missing request id or security headers")
	}

	if rec := do(t, h, "GET", "/readyz", nil); rec.Code != 200 {
		t.Fatalf("readyz with db up: %d", rec.Code)
	}
	down := New(Deps{DB: fakeDB{err: errors.New("down")}})
	if rec := do(t, down, "GET", "/readyz", nil); rec.Code != 503 {
		t.Fatalf("readyz with db down: %d", rec.Code)
	}
	// Liveness must not depend on the database.
	if rec := do(t, down, "GET", "/healthz", nil); rec.Code != 200 {
		t.Fatalf("healthz with db down: %d", rec.Code)
	}
}

func TestNotFoundIsJSONError(t *testing.T) {
	rec := do(t, New(Deps{DB: fakeDB{}}), "GET", "/v1/nothing", nil)
	var body struct {
		Error httpx.Error `json:"error"`
	}
	if rec.Code != 404 || json.Unmarshal(rec.Body.Bytes(), &body) != nil || body.Error.Code != "not_found" {
		t.Fatalf("got %d %s", rec.Code, rec.Body)
	}
}

func TestRequestID(t *testing.T) {
	h := New(Deps{DB: fakeDB{}})
	if got := do(t, h, "GET", "/healthz", map[string]string{"X-Request-ID": "client-req-1234"}).Header().Get("X-Request-ID"); got != "client-req-1234" {
		t.Fatalf("safe id should be kept, got %q", got)
	}
	if got := do(t, h, "GET", "/healthz", map[string]string{"X-Request-ID": "bad id\nwith newline"}).Header().Get("X-Request-ID"); got == "bad id\nwith newline" || len(got) != 24 {
		t.Fatalf("unsafe id should be replaced, got %q", got)
	}
}

func TestCORS(t *testing.T) {
	h := New(Deps{DB: fakeDB{}, CORSOrigins: []string{"https://app.navid.ng"}})
	rec := do(t, h, "OPTIONS", "/v1/anything", map[string]string{"Origin": "https://app.navid.ng"})
	if rec.Code != 204 || rec.Header().Get("Access-Control-Allow-Origin") != "https://app.navid.ng" {
		t.Fatalf("allowed origin: %d %q", rec.Code, rec.Header().Get("Access-Control-Allow-Origin"))
	}
	rec = do(t, h, "GET", "/healthz", map[string]string{"Origin": "https://evil.example"})
	if rec.Header().Get("Access-Control-Allow-Origin") != "" {
		t.Fatal("unknown origin must not be allowed")
	}
}

func TestErrorsAndPanicsHideInternals(t *testing.T) {
	r := chi.NewRouter()
	r.Use(httpx.Recover)
	r.Get("/boom", func(http.ResponseWriter, *http.Request) { panic("secret detail") })
	r.Get("/err", httpx.Handle(func(http.ResponseWriter, *http.Request) error {
		return errors.New("pq: password=hunter2")
	}))
	r.Get("/user", httpx.Handle(func(http.ResponseWriter, *http.Request) error {
		return httpx.NewError(409, "slot_taken", "That time was just booked.")
	}))

	for _, p := range []string{"/boom", "/err"} {
		rec := do(t, r, "GET", p, nil)
		if rec.Code != 500 || !json.Valid(rec.Body.Bytes()) {
			t.Fatalf("%s: %d", p, rec.Code)
		}
		if b := rec.Body.String(); contains(b, "secret") || contains(b, "hunter2") {
			t.Fatalf("%s leaked internals: %s", p, b)
		}
	}
	rec := do(t, r, "GET", "/user", nil)
	if rec.Code != 409 || !contains(rec.Body.String(), "slot_taken") {
		t.Fatalf("user error: %d %s", rec.Code, rec.Body)
	}
}

func contains(s, sub string) bool { return strings.Contains(s, sub) }
