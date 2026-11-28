// Package storage keeps files (exports, lab reports, photos). Every file is
// encrypted with a key derived from the app data key before it is written,
// so a copied disk or bucket gives away nothing.
//
// Only a local-disk store exists for now. An S3-compatible store goes behind
// the same interface before launch.
package storage

import (
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/sha256"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
)

// ErrNotFound means no file has that key.
var ErrNotFound = errors.New("storage: file not found")

type Store interface {
	Put(ctx context.Context, key string, data []byte) error
	Get(ctx context.Context, key string) ([]byte, error)
	Delete(ctx context.Context, key string) error // no error if already gone
}

var keyRE = regexp.MustCompile(`^[a-z0-9_-]+(/[a-zA-Z0-9_-][a-zA-Z0-9_.-]*)+$`) // no segment starts with a dot

// Local stores files under a folder.
type Local struct {
	dir  string
	aead cipher.AEAD
}

// NewLocal makes the folder if needed. dataKey is the 32-byte app data key.
func NewLocal(dir string, dataKey []byte) (*Local, error) {
	if len(dataKey) != 32 {
		return nil, errors.New("storage: data key must be 32 bytes")
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	sub := sha256.Sum256(append([]byte("navid-files-v1:"), dataKey...))
	block, err := aes.NewCipher(sub[:])
	if err != nil {
		return nil, err
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	return &Local{dir: dir, aead: aead}, nil
}

func (l *Local) path(key string) (string, error) {
	if !keyRE.MatchString(key) {
		return "", fmt.Errorf("storage: bad key %q", key)
	}
	return filepath.Join(l.dir, filepath.FromSlash(key)), nil
}

func (l *Local) Put(_ context.Context, key string, data []byte) error {
	p, err := l.path(key)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(p), 0o700); err != nil {
		return err
	}
	nonce := make([]byte, l.aead.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return err
	}
	// The key is bound in as extra data, so a file can't be swapped for another.
	sealed := l.aead.Seal(nonce, nonce, data, []byte(key))
	tmp := p + ".tmp"
	if err := os.WriteFile(tmp, sealed, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, p)
}

func (l *Local) Get(_ context.Context, key string) ([]byte, error) {
	p, err := l.path(key)
	if err != nil {
		return nil, err
	}
	sealed, err := os.ReadFile(p)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	n := l.aead.NonceSize()
	if len(sealed) < n {
		return nil, errors.New("storage: file is damaged")
	}
	plain, err := l.aead.Open(nil, sealed[:n], sealed[n:], []byte(key))
	if err != nil {
		return nil, errors.New("storage: file is damaged or was written with another key")
	}
	return plain, nil
}

func (l *Local) Delete(_ context.Context, key string) error {
	p, err := l.path(key)
	if err != nil {
		return err
	}
	if err := os.Remove(p); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	return nil
}
