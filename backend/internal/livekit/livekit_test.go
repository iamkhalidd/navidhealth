package livekit

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

func TestToken(t *testing.T) {
	c := New("wss://video.test", "APIkey", "a-very-long-secret-for-tests-only!")
	now := time.Now()
	tok, exp, err := c.Token(Grant{Room: "nv-1", Identity: "user-1", Name: "Ayo", Audio: true, TTL: time.Hour}, now)
	if err != nil || !exp.Equal(now.Add(time.Hour)) {
		t.Fatal(err)
	}
	var got claims
	if _, err := jwt.ParseWithClaims(tok, &got, func(*jwt.Token) (any, error) { return []byte(c.APISecret), nil }); err != nil {
		t.Fatal(err)
	}
	v := got.Video
	if got.Issuer != "APIkey" || got.Subject != "user-1" || got.Name != "Ayo" || v.Room != "nv-1" || !v.RoomJoin ||
		!*v.CanPublish || !*v.CanSubscribe || len(v.CanPublishSources) != 1 || v.CanPublishSources[0] != "microphone" {
		t.Fatalf("claims: %+v %+v", got, v)
	}
	if _, _, err := New("", "", "").Token(Grant{}, now); err == nil {
		t.Fatal("no key should fail")
	}
}

func TestCloseRoom(t *testing.T) {
	var path, authz string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		path, authz = r.URL.Path, r.Header.Get("Authorization")
		w.WriteHeader(http.StatusNotFound) // room already gone: fine
	}))
	defer srv.Close()
	c := New("ws"+strings.TrimPrefix(srv.URL, "http"), "k", "secret")
	if err := c.CloseRoom(context.Background(), "nv-1"); err != nil {
		t.Fatal(err)
	}
	if path != "/twirp/livekit.RoomService/DeleteRoom" || !strings.HasPrefix(authz, "Bearer ") {
		t.Fatalf("%s %s", path, authz)
	}
	if err := New("", "k", "s").CloseRoom(context.Background(), "nv-1"); err != nil {
		t.Fatal("no URL should be a no-op")
	}
}
