package storage

import (
	"bytes"
	"context"
	"errors"
	"os"
	"path/filepath"
	"testing"
)

func TestLocal(t *testing.T) {
	ctx := context.Background()
	dir := t.TempDir()
	key := bytes.Repeat([]byte{7}, 32)
	s, err := NewLocal(dir, key)
	if err != nil {
		t.Fatal(err)
	}
	if err := s.Put(ctx, "exports/a.pdf", []byte("hello")); err != nil {
		t.Fatal(err)
	}
	raw, _ := os.ReadFile(filepath.Join(dir, "exports", "a.pdf"))
	if bytes.Contains(raw, []byte("hello")) {
		t.Fatal("file is not encrypted on disk")
	}
	got, err := s.Get(ctx, "exports/a.pdf")
	if err != nil || string(got) != "hello" {
		t.Fatalf("got %q, %v", got, err)
	}
	// A file moved to another key doesn't open.
	_ = os.WriteFile(filepath.Join(dir, "exports", "b.pdf"), raw, 0o600)
	if _, err := s.Get(ctx, "exports/b.pdf"); err == nil {
		t.Fatal("swapped file opened")
	}
	other, _ := NewLocal(dir, bytes.Repeat([]byte{8}, 32))
	if _, err := other.Get(ctx, "exports/a.pdf"); err == nil {
		t.Fatal("opened with the wrong key")
	}
	for _, bad := range []string{"../x", "exports/../../x", "/abs", "exports"} {
		if err := s.Put(ctx, bad, nil); err == nil {
			t.Fatalf("key %q allowed", bad)
		}
	}
	if err := s.Delete(ctx, "exports/a.pdf"); err != nil {
		t.Fatal(err)
	}
	if err := s.Delete(ctx, "exports/a.pdf"); err != nil {
		t.Fatal("second delete:", err)
	}
	if _, err := s.Get(ctx, "exports/a.pdf"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("after delete: %v", err)
	}
}
