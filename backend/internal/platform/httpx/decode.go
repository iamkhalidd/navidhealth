package httpx

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
)

var ErrBadBody = NewError(http.StatusBadRequest, "bad_request", "The request couldn't be read.")

// Decode reads one JSON object from the body into v. Unknown fields and
// trailing data are refused, so typos in app code show up early.
func Decode(r *http.Request, v any) error {
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		var tooBig *http.MaxBytesError
		if errors.As(err, &tooBig) {
			return NewError(http.StatusRequestEntityTooLarge, "too_large", "That request is too big.")
		}
		return ErrBadBody
	}
	if dec.Decode(&struct{}{}) != io.EOF {
		return ErrBadBody
	}
	return nil
}
