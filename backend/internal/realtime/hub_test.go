package realtime

import (
	"context"
	"encoding/json"
	"errors"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/golang-jwt/jwt/v5"

	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/platform/database"
)

type fakeAuth struct{}

func (fakeAuth) Authenticate(_ context.Context, token string) (*auth.Claims, error) {
	uid, ok := strings.CutPrefix(token, "good-")
	if !ok {
		return nil, errors.New("bad token")
	}
	return &auth.Claims{Role: "patient", RegisteredClaims: jwt.RegisteredClaims{
		Subject: uid, ExpiresAt: jwt.NewNumericDate(time.Now().Add(time.Hour))}}, nil
}

func TestPublishLimits(t *testing.T) {
	big := strings.Repeat("x", maxPayload)
	if err := Publish(context.Background(), nil, []string{"u"}, "t", big); err == nil {
		t.Fatal("oversized event should fail")
	}
	// No recipients: nothing is sent (nil Execer is never touched).
	if err := Publish(context.Background(), nil, []string{"", ""}, "t", nil); err != nil {
		t.Fatal(err)
	}
}

func read(t *testing.T, ctx context.Context, ws *websocket.Conn) Message {
	t.Helper()
	_, data, err := ws.Read(ctx)
	if err != nil {
		t.Fatalf("read: %v", err)
	}
	var m Message
	if err := json.Unmarshal(data, &m); err != nil {
		t.Fatal(err)
	}
	return m
}

func send(t *testing.T, ctx context.Context, ws *websocket.Conn, v any) {
	t.Helper()
	b, _ := json.Marshal(v)
	if err := ws.Write(ctx, websocket.MessageText, b); err != nil {
		t.Fatal(err)
	}
}

func TestHubDelivers(t *testing.T) {
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	pool, err := database.Open(ctx, url, 4)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()

	hub := NewHub(pool, fakeAuth{}, []string{"https://app.navid.ng"})
	runCtx, stop := context.WithCancel(ctx)
	defer stop()
	go hub.Run(runCtx)
	// Wait for the hub's LISTEN so the first event isn't missed.
	for i := 0; ; i++ {
		var n int
		_ = pool.QueryRow(ctx, `SELECT count(*) FROM pg_stat_activity WHERE query = 'LISTEN navid_events'`).Scan(&n)
		if n > 0 {
			break
		}
		if i > 100 {
			t.Fatal("hub never listened")
		}
		time.Sleep(50 * time.Millisecond)
	}

	srv := httptest.NewServer(hub)
	defer srv.Close()
	wsURL := "ws" + strings.TrimPrefix(srv.URL, "http")

	// Bad token: closed with 4001.
	bad, _, err := websocket.Dial(ctx, wsURL, nil)
	if err != nil {
		t.Fatal(err)
	}
	send(t, ctx, bad, map[string]string{"type": "auth", "token": "nope"})
	if _, _, err := bad.Read(ctx); websocket.CloseStatus(err) != CodeAuthFailed {
		t.Fatalf("want 4001, got %v", err)
	}

	ws, _, err := websocket.Dial(ctx, wsURL, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer ws.CloseNow()
	send(t, ctx, ws, map[string]string{"type": "auth", "token": "good-user-1"})
	if m := read(t, ctx, ws); m.Type != "ready" {
		t.Fatalf("want ready, got %+v", m)
	}
	if hub.Connected("user-1") != 1 {
		t.Fatal("not registered")
	}
	send(t, ctx, ws, map[string]string{"type": "ping"})
	if m := read(t, ctx, ws); m.Type != "pong" {
		t.Fatalf("want pong, got %+v", m)
	}

	// A rolled-back change sends nothing; a committed one arrives.
	tx, _ := pool.Begin(ctx)
	if err := Publish(ctx, tx, []string{"user-1"}, ConsultStatus, map[string]string{"status": "rolled-back"}); err != nil {
		t.Fatal(err)
	}
	_ = tx.Rollback(ctx)
	if err := Publish(ctx, pool, []string{"user-2"}, ConsultStatus, map[string]string{"status": "not-for-you"}); err != nil {
		t.Fatal(err)
	}
	tx, _ = pool.Begin(ctx)
	if err := Publish(ctx, tx, []string{"user-1", "user-1"}, ConsultStatus, map[string]string{"status": "waiting"}); err != nil {
		t.Fatal(err)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	m := read(t, ctx, ws)
	var data map[string]string
	_ = json.Unmarshal(m.Data, &data)
	if m.Type != ConsultStatus || data["status"] != "waiting" {
		t.Fatalf("got %+v %v", m, data)
	}

	// A web page from another site is refused.
	_, _, err = websocket.Dial(ctx, wsURL, &websocket.DialOptions{HTTPHeader: map[string][]string{"Origin": {"https://evil.example"}}})
	if err == nil {
		t.Fatal("foreign origin should be refused")
	}

	ws.Close(websocket.StatusNormalClosure, "")
	for i := 0; hub.Connected("user-1") != 0; i++ {
		if i > 100 {
			t.Fatal("client not removed")
		}
		time.Sleep(20 * time.Millisecond)
	}
}
