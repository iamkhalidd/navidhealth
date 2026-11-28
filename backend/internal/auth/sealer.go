package auth

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
)

// sealer encrypts small secrets (TOTP keys) before they go in the database,
// so a leaked backup alone can't be used to pass 2FA.
type sealer struct {
	aead   cipher.AEAD
	otpKey []byte // HMAC key for one-time codes, derived from the data key
}

func newSealer(dataKey []byte) (*sealer, error) {
	if len(dataKey) != 32 {
		return nil, errors.New("data key must be 32 bytes")
	}
	block, err := aes.NewCipher(dataKey)
	if err != nil {
		return nil, err
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	mac := hmac.New(sha256.New, dataKey)
	mac.Write([]byte("navid otp codes v1"))
	return &sealer{aead: aead, otpKey: mac.Sum(nil)}, nil
}

// seal returns nonce || ciphertext.
func (s *sealer) seal(plain []byte) ([]byte, error) {
	nonce := make([]byte, s.aead.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return nil, err
	}
	return s.aead.Seal(nonce, nonce, plain, nil), nil
}

func (s *sealer) open(sealed []byte) ([]byte, error) {
	n := s.aead.NonceSize()
	if len(sealed) < n {
		return nil, errors.New("sealed value too short")
	}
	return s.aead.Open(nil, sealed[:n], sealed[n:], nil)
}

// codeHash ties a one-time code to who it was for and why, so a code can't
// be moved to another row.
func (s *sealer) codeHash(subject, purpose, code string) string {
	mac := hmac.New(sha256.New, s.otpKey)
	mac.Write([]byte(subject + "|" + purpose + "|" + code))
	return hex.EncodeToString(mac.Sum(nil))
}

func (s *sealer) codeMatches(hash, subject, purpose, code string) bool {
	return hmac.Equal([]byte(hash), []byte(s.codeHash(subject, purpose, code)))
}

// newCode returns a random 6-digit code.
func newCode() (string, error) {
	b := make([]byte, 4)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	n := (uint32(b[0])<<24 | uint32(b[1])<<16 | uint32(b[2])<<8 | uint32(b[3])) % 1_000_000
	const digits = "0123456789"
	out := make([]byte, 6)
	for i := 5; i >= 0; i-- {
		out[i] = digits[n%10]
		n /= 10
	}
	return string(out), nil
}
