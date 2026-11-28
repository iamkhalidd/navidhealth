// Package realtime pushes small events to signed-in apps over one WebSocket
// each. Any server instance can publish: events go through Postgres
// LISTEN/NOTIFY, so every instance delivers to the sockets it holds.
//
// Events are nudges, not data: they say what changed (ids, statuses) and the
// app refetches what it shows. After a reconnect the server sends "resync".
package realtime

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5/pgconn"
)

const channel = "navid_events"

// Event types.
const (
	ConsultStatus    = "consult.status"
	QueueUpdated     = "queue.updated"
	PaymentUpdated   = "payment.updated"
	RecordingAsked   = "recording.requested"
	RecordingDecided = "recording.decided"
	PrescriptionNew  = "prescription.signed"
	PrescriptionUsed = "prescription.dispensed"
	NoteSigned       = "note.signed"
	Escalated        = "consult.escalated"
	MessageNew       = "message.new"
	ConversationRead = "conversation.read"
	NotificationNew  = "notification.new"
	maxPayload       = 7900 // NOTIFY payloads must stay under 8000 bytes
	resync           = "resync"
)

type Execer interface {
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

type envelope struct {
	To   []string        `json:"to"`
	Type string          `json:"type"`
	Data json.RawMessage `json:"data,omitempty"`
}

// Publish sends an event to users. Run it inside the transaction that made
// the change: Postgres only delivers it if that transaction commits.
func Publish(ctx context.Context, q Execer, to []string, typ string, data any) error {
	seen := map[string]bool{}
	var users []string
	for _, u := range to {
		if u != "" && !seen[u] {
			seen[u] = true
			users = append(users, u)
		}
	}
	if len(users) == 0 {
		return nil
	}
	raw, err := json.Marshal(data)
	if err != nil {
		return err
	}
	payload, err := json.Marshal(envelope{To: users, Type: typ, Data: raw})
	if err != nil {
		return err
	}
	if len(payload) > maxPayload {
		return fmt.Errorf("realtime: %s event too big (%d bytes)", typ, len(payload))
	}
	_, err = q.Exec(ctx, `SELECT pg_notify($1, $2)`, channel, string(payload))
	return err
}

// Message is what an app receives.
type Message struct {
	Type string          `json:"type"`
	Data json.RawMessage `json:"data,omitempty"`
}

var errBadEnvelope = errors.New("realtime: bad event payload")

func decode(payload string) (*envelope, error) {
	var e envelope
	if err := json.Unmarshal([]byte(payload), &e); err != nil || e.Type == "" {
		return nil, errBadEnvelope
	}
	return &e, nil
}
