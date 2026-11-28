// Package livekit issues room tokens for the self-hosted LiveKit server and
// closes rooms when a consult ends. Media never passes through the API.
package livekit

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

type Client struct {
	URL       string // what apps connect to, e.g. wss://video.navid.ng
	APIKey    string
	APISecret string
	HTTP      *http.Client
}

func New(url, key, secret string) *Client {
	return &Client{URL: url, APIKey: key, APISecret: secret, HTTP: &http.Client{Timeout: 10 * time.Second}}
}

// Grant says who joins which room and what they may send.
type Grant struct {
	Room     string
	Identity string // our user id
	Name     string // shown to the other side
	Audio    bool   // audio-only consult: no camera
	TTL      time.Duration
}

type videoGrant struct {
	Room              string   `json:"room,omitempty"`
	RoomJoin          bool     `json:"roomJoin,omitempty"`
	RoomCreate        bool     `json:"roomCreate,omitempty"`
	CanPublish        *bool    `json:"canPublish,omitempty"`
	CanSubscribe      *bool    `json:"canSubscribe,omitempty"`
	CanPublishData    *bool    `json:"canPublishData,omitempty"`
	CanPublishSources []string `json:"canPublishSources,omitempty"`
}

type claims struct {
	Name  string      `json:"name,omitempty"`
	Video *videoGrant `json:"video"`
	jwt.RegisteredClaims
}

func yes() *bool { t := true; return &t }

// Token makes a join token. LiveKit checks it when the app connects.
func (c *Client) Token(g Grant, now time.Time) (string, time.Time, error) {
	if c.APIKey == "" || c.APISecret == "" {
		return "", time.Time{}, fmt.Errorf("livekit: API key and secret are not set")
	}
	ttl := g.TTL
	if ttl <= 0 {
		ttl = time.Hour
	}
	sources := []string{"camera", "microphone"}
	if g.Audio {
		sources = []string{"microphone"}
	}
	exp := now.Add(ttl)
	tok := jwt.NewWithClaims(jwt.SigningMethodHS256, claims{
		Name: g.Name,
		Video: &videoGrant{Room: g.Room, RoomJoin: true, CanPublish: yes(), CanSubscribe: yes(),
			CanPublishData: yes(), CanPublishSources: sources},
		RegisteredClaims: jwt.RegisteredClaims{
			Issuer: c.APIKey, Subject: g.Identity, ID: g.Identity,
			NotBefore: jwt.NewNumericDate(now.Add(-10 * time.Second)), ExpiresAt: jwt.NewNumericDate(exp),
		},
	})
	s, err := tok.SignedString([]byte(c.APISecret))
	return s, exp, err
}

// CloseRoom ends a room so nobody stays connected after the consult ends.
// With no server URL set (local dev) it does nothing.
func (c *Client) CloseRoom(ctx context.Context, room string) error {
	if c.URL == "" || room == "" {
		return nil
	}
	now := time.Now()
	tok := jwt.NewWithClaims(jwt.SigningMethodHS256, claims{
		Video: &videoGrant{RoomCreate: true},
		RegisteredClaims: jwt.RegisteredClaims{Issuer: c.APIKey, NotBefore: jwt.NewNumericDate(now.Add(-10 * time.Second)),
			ExpiresAt: jwt.NewNumericDate(now.Add(time.Minute))},
	})
	bearer, err := tok.SignedString([]byte(c.APISecret))
	if err != nil {
		return err
	}
	body, _ := json.Marshal(map[string]string{"room": room})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, httpBase(c.URL)+"/twirp/livekit.RoomService/DeleteRoom", bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+bearer)
	req.Header.Set("Content-Type", "application/json")
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	// 404: the room was already gone (everyone left), which is fine.
	if resp.StatusCode >= 300 && resp.StatusCode != http.StatusNotFound {
		return fmt.Errorf("livekit: close room: HTTP %d", resp.StatusCode)
	}
	return nil
}

// The server API lives on the same host as the socket URL, over http(s).
func httpBase(u string) string {
	u = strings.TrimRight(u, "/")
	switch {
	case strings.HasPrefix(u, "wss://"):
		return "https://" + strings.TrimPrefix(u, "wss://")
	case strings.HasPrefix(u, "ws://"):
		return "http://" + strings.TrimPrefix(u, "ws://")
	}
	return u
}
