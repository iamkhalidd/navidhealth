package auth

import (
	"net/http"
	"strings"

	"github.com/navid/backend/internal/platform/httpx"
)

var errBadPhone = httpx.NewError(http.StatusBadRequest, "bad_phone",
	"Enter a Nigerian mobile number, like 0803 555 0142.")

// NormalizePhone turns a Nigerian mobile number in any common form into
// +234XXXXXXXXXX. Spaces, dashes and brackets are ignored.
func NormalizePhone(in string) (string, error) {
	var b strings.Builder
	for i, r := range strings.TrimSpace(in) {
		switch {
		case r >= '0' && r <= '9':
			b.WriteRune(r)
		case r == '+' && i == 0:
		case r == ' ' || r == '-' || r == '(' || r == ')' || r == '.':
		default:
			return "", errBadPhone
		}
	}
	d := b.String()
	switch {
	case len(d) == 13 && strings.HasPrefix(d, "234"):
		d = d[3:]
	case len(d) == 11 && d[0] == '0':
		d = d[1:]
	case len(d) == 10:
	default:
		return "", errBadPhone
	}
	if d[0] != '7' && d[0] != '8' && d[0] != '9' {
		return "", errBadPhone
	}
	return "+234" + d, nil
}

// phoneHint shows only the last four digits: "•••• 0142".
func phoneHint(phone string) string {
	if len(phone) < 4 {
		return ""
	}
	return "•••• " + phone[len(phone)-4:]
}
