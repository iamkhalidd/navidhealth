package auth

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"
)

// SMSSender delivers a text message. phone is in +234… form.
type SMSSender interface {
	Send(ctx context.Context, phone, text string) error
}

// LogSender writes messages to the log instead of sending them. Dev and test only.
type LogSender struct{}

func (LogSender) Send(ctx context.Context, phone, text string) error {
	slog.InfoContext(ctx, "sms (not sent, log provider)", "to", phone, "text", text)
	return nil
}

// Termii sends through the Termii SMS API.
type Termii struct {
	APIKey   string
	SenderID string
	BaseURL  string // e.g. https://v3.api.termii.com
	Client   *http.Client
}

func (t Termii) Send(ctx context.Context, phone, text string) error {
	body, _ := json.Marshal(map[string]string{
		"to":      strings.TrimPrefix(phone, "+"),
		"from":    t.SenderID,
		"sms":     text,
		"type":    "plain",
		"channel": "dnd", // reaches numbers on Do-Not-Disturb, needed for codes
		"api_key": t.APIKey,
	})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, strings.TrimRight(t.BaseURL, "/")+"/api/sms/send", bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	c := t.Client
	if c == nil {
		c = &http.Client{Timeout: 10 * time.Second}
	}
	res, err := c.Do(req)
	if err != nil {
		return fmt.Errorf("termii: %w", err)
	}
	defer res.Body.Close()
	if res.StatusCode >= 300 {
		msg, _ := io.ReadAll(io.LimitReader(res.Body, 512))
		return fmt.Errorf("termii: status %d: %s", res.StatusCode, msg)
	}
	return nil
}
