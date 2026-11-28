package httpx

import (
	"net/http"
	"net/http/httptest"
	"net/netip"
	"testing"
)

func TestTrustedProxies(t *testing.T) {
	mw := TrustedProxies([]netip.Prefix{netip.MustParsePrefix("10.0.0.0/8")})
	var got string
	h := mw(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { got = r.RemoteAddr }))

	cases := []struct {
		name, peer, xff, want string
	}{
		{"from proxy", "10.0.1.5:4000", "102.89.1.7", "102.89.1.7:0"},
		{"client tries to fake its IP", "10.0.1.5:4000", "1.1.1.1, 102.89.1.7", "102.89.1.7:0"},
		{"two proxies", "10.0.1.5:4000", "102.89.1.7, 10.0.2.2", "102.89.1.7:0"},
		{"not from proxy: header ignored", "102.89.1.7:5555", "1.1.1.1", "102.89.1.7:5555"},
		{"no header", "10.0.1.5:4000", "", "10.0.1.5:4000"},
		{"garbage header", "10.0.1.5:4000", "nonsense", "10.0.1.5:4000"},
	}
	for _, c := range cases {
		req := httptest.NewRequest("GET", "/", nil)
		req.RemoteAddr = c.peer
		if c.xff != "" {
			req.Header.Set("X-Forwarded-For", c.xff)
		}
		h.ServeHTTP(httptest.NewRecorder(), req)
		if got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
}

func TestTrustedProxiesOffByDefault(t *testing.T) {
	var got string
	h := TrustedProxies(nil)(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { got = r.RemoteAddr }))
	req := httptest.NewRequest("GET", "/", nil)
	req.RemoteAddr = "10.0.1.5:4000"
	req.Header.Set("X-Forwarded-For", "1.1.1.1")
	h.ServeHTTP(httptest.NewRecorder(), req)
	if got != "10.0.1.5:4000" {
		t.Fatalf("got %q", got)
	}
}
