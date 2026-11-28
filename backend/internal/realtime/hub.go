package realtime

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/url"
	"sync"
	"time"

	"github.com/coder/websocket"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/navid/backend/internal/auth"
)

const (
	authWait    = 10 * time.Second // first message must arrive by then
	pingEvery   = 25 * time.Second
	writeWait   = 10 * time.Second
	sendBuffer  = 32 // a client this far behind is dropped; it resyncs on reconnect
	readLimit   = 4096
	retryListen = 2 * time.Second
)

// Close codes the app can act on.
const (
	CodeAuthFailed   websocket.StatusCode = 4001 // sign in again / refresh, then reconnect
	CodeTokenExpired websocket.StatusCode = 4002 // send a fresh token sooner next time
	CodeTooSlow      websocket.StatusCode = 4003 // just reconnect
)

// Authenticator checks an access token (the auth service).
type Authenticator interface {
	Authenticate(ctx context.Context, token string) (*auth.Claims, error)
}

type Hub struct {
	db      *pgxpool.Pool
	auth    Authenticator
	origins []string // web origins allowed to open sockets; apps send none
	now     func() time.Time

	mu      sync.RWMutex
	clients map[string]map[*client]struct{}
}

func NewHub(db *pgxpool.Pool, a Authenticator, origins []string) *Hub {
	// AcceptOptions wants host patterns ("app.navid.ng"), not full origins.
	var hosts []string
	for _, o := range origins {
		if u, err := url.Parse(o); err == nil && u.Host != "" {
			hosts = append(hosts, u.Host)
		} else if o != "" {
			hosts = append(hosts, o)
		}
	}
	return &Hub{db: db, auth: a, origins: hosts, now: time.Now, clients: map[string]map[*client]struct{}{}}
}

type client struct {
	userID string
	send   chan []byte
	kick   chan websocket.StatusCode
	once   sync.Once
}

func (c *client) drop(code websocket.StatusCode) {
	c.once.Do(func() { c.kick <- code })
}

// ---------- listening ----------

// Run listens for events until ctx ends, reconnecting if the database drops.
func (h *Hub) Run(ctx context.Context) {
	first := true
	for ctx.Err() == nil {
		err := h.listen(ctx, !first)
		if ctx.Err() != nil {
			return
		}
		first = false
		slog.Warn("realtime listener stopped, retrying", "err", err)
		select {
		case <-ctx.Done():
			return
		case <-time.After(retryListen):
		}
	}
}

func (h *Hub) listen(ctx context.Context, again bool) error {
	conn, err := h.db.Acquire(ctx)
	if err != nil {
		return err
	}
	pc := conn.Hijack() // a listening connection must not go back to the pool
	defer pc.Close(context.Background())
	if _, err := pc.Exec(ctx, "LISTEN "+channel); err != nil {
		return err
	}
	if again {
		h.broadcast(resync) // events may have been missed while down
	}
	for {
		n, err := pc.WaitForNotification(ctx)
		if err != nil {
			return err
		}
		e, err := decode(n.Payload)
		if err != nil {
			slog.Warn("realtime: dropped bad event", "err", err)
			continue
		}
		msg, _ := json.Marshal(Message{Type: e.Type, Data: e.Data})
		h.deliver(e.To, msg)
	}
}

func (h *Hub) deliver(to []string, msg []byte) {
	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, u := range to {
		for c := range h.clients[u] {
			select {
			case c.send <- msg:
			default:
				c.drop(CodeTooSlow)
			}
		}
	}
}

func (h *Hub) broadcast(typ string) {
	msg, _ := json.Marshal(Message{Type: typ})
	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, cs := range h.clients {
		for c := range cs {
			select {
			case c.send <- msg:
			default:
				c.drop(CodeTooSlow)
			}
		}
	}
}

func (h *Hub) add(c *client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.clients[c.userID] == nil {
		h.clients[c.userID] = map[*client]struct{}{}
	}
	h.clients[c.userID][c] = struct{}{}
}

func (h *Hub) remove(c *client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	delete(h.clients[c.userID], c)
	if len(h.clients[c.userID]) == 0 {
		delete(h.clients, c.userID)
	}
}

// Connected counts open sockets, for tests and metrics.
func (h *Hub) Connected(userID string) int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.clients[userID])
}

// ---------- sockets ----------

// inbound is what apps send: {"type":"auth","token":"..."} first and
// whenever they refresh their token, or {"type":"ping"}.
type inbound struct {
	Type  string `json:"type"`
	Token string `json:"token"`
}

// ServeHTTP is GET /v1/ws. The token comes in the first message, not the
// URL, so it doesn't end up in proxy logs.
func (h *Hub) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	// The server's read/write timeouts are for normal requests; a socket
	// stays open for hours and keeps itself alive with pings.
	rc := http.NewResponseController(w)
	_ = rc.SetReadDeadline(time.Time{})
	_ = rc.SetWriteDeadline(time.Time{})
	ws, err := websocket.Accept(w, r, &websocket.AcceptOptions{OriginPatterns: h.origins})
	if err != nil {
		return // Accept has already replied
	}
	ws.SetReadLimit(readLimit)
	ctx, cancel := context.WithCancel(r.Context())
	defer cancel()

	claims, err := h.firstAuth(ctx, ws)
	if err != nil {
		ws.Close(CodeAuthFailed, "sign-in needed")
		return
	}
	c := &client{userID: claims.UserID(), send: make(chan []byte, sendBuffer), kick: make(chan websocket.StatusCode, 1)}
	h.add(c)
	defer h.remove(c)

	expires := make(chan time.Time, 1)
	expires <- claims.ExpiresAt.Time
	ready, _ := json.Marshal(map[string]string{"type": "ready", "user_id": c.userID})
	c.send <- ready

	go h.readLoop(ctx, ws, c, expires)
	h.writeLoop(ctx, ws, c, expires)
}

func (h *Hub) firstAuth(ctx context.Context, ws *websocket.Conn) (*auth.Claims, error) {
	actx, cancel := context.WithTimeout(ctx, authWait)
	defer cancel()
	_, data, err := ws.Read(actx)
	if err != nil {
		return nil, err
	}
	var in inbound
	if err := json.Unmarshal(data, &in); err != nil || in.Type != "auth" {
		return nil, errBadEnvelope
	}
	return h.auth.Authenticate(ctx, in.Token)
}

func (h *Hub) readLoop(ctx context.Context, ws *websocket.Conn, c *client, expires chan time.Time) {
	for {
		_, data, err := ws.Read(ctx)
		if err != nil {
			c.drop(websocket.StatusNormalClosure)
			return
		}
		var in inbound
		if json.Unmarshal(data, &in) != nil {
			continue
		}
		switch in.Type {
		case "ping":
			pong, _ := json.Marshal(Message{Type: "pong"})
			select {
			case c.send <- pong:
			default:
			}
		case "auth":
			claims, err := h.auth.Authenticate(ctx, in.Token)
			if err != nil || claims.UserID() != c.userID {
				c.drop(CodeAuthFailed)
				return
			}
			select {
			case <-expires: // replace the pending expiry
			default:
			}
			expires <- claims.ExpiresAt.Time
		}
	}
}

func (h *Hub) writeLoop(ctx context.Context, ws *websocket.Conn, c *client, expires <-chan time.Time) {
	ping := time.NewTicker(pingEvery)
	defer ping.Stop()
	expiry := time.NewTimer(time.Until(<-expires))
	defer expiry.Stop()
	for {
		select {
		case <-ctx.Done():
			ws.Close(websocket.StatusGoingAway, "server stopping")
			return
		case code := <-c.kick:
			ws.Close(code, "")
			return
		case t := <-expires:
			expiry.Reset(time.Until(t))
		case <-expiry.C:
			ws.Close(CodeTokenExpired, "token expired")
			return
		case msg := <-c.send:
			wctx, cancel := context.WithTimeout(ctx, writeWait)
			err := ws.Write(wctx, websocket.MessageText, msg)
			cancel()
			if err != nil {
				return
			}
		case <-ping.C:
			wctx, cancel := context.WithTimeout(ctx, writeWait)
			err := ws.Ping(wctx)
			cancel()
			if err != nil {
				return
			}
		}
	}
}
