// Package httpx holds the shared HTTP pieces: JSON replies, errors and middleware.
package httpx

import (
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
)

// Error is an error the API may show to the user. Code is stable and
// machine-readable; Message is plain and safe to display in the apps.
type Error struct {
	Status  int    `json:"-"`
	Code    string `json:"code"`
	Message string `json:"message"`
	Details any    `json:"details,omitempty"` // e.g. the safety checks that blocked a prescription
}

func (e *Error) Error() string { return e.Code + ": " + e.Message }

func NewError(status int, code, message string) *Error {
	return &Error{Status: status, Code: code, Message: message}
}

// With returns a copy carrying details for the app.
func (e *Error) With(details any) *Error {
	c := *e
	c.Details = details
	return &c
}

var (
	ErrNotFound     = NewError(http.StatusNotFound, "not_found", "We couldn't find that.")
	ErrUnauthorized = NewError(http.StatusUnauthorized, "unauthorized", "Please sign in again.")
	ErrForbidden    = NewError(http.StatusForbidden, "forbidden", "You don't have access to this.")
	ErrInternal     = NewError(http.StatusInternalServerError, "internal", "Something went wrong on our side. Please try again.")
)

// JSON writes v as JSON with the given status.
func JSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	if v != nil {
		_ = json.NewEncoder(w).Encode(v)
	}
}

// Fail writes an error reply. Errors that aren't *Error are logged and hidden
// behind a generic message, so internals never leak to the apps.
func Fail(w http.ResponseWriter, r *http.Request, err error) {
	var e *Error
	if !errors.As(err, &e) {
		slog.ErrorContext(r.Context(), "request failed", "err", err,
			"method", r.Method, "path", r.URL.Path, "request_id", RequestID(r.Context()))
		e = ErrInternal
	}
	JSON(w, e.Status, map[string]*Error{"error": e})
}

// HandlerFunc is an http handler that returns an error instead of writing it.
type HandlerFunc func(w http.ResponseWriter, r *http.Request) error

// Handle adapts a HandlerFunc to http.HandlerFunc.
func Handle(h HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if err := h(w, r); err != nil {
			Fail(w, r, err)
		}
	}
}
