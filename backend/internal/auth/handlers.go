package auth

import (
	"context"
	"net"
	"net/http"
	"net/netip"
	"strings"

	"github.com/go-chi/chi/v5"

	"github.com/navid/backend/internal/platform/httpx"
)

// Routes mounts the sign-in endpoints. limit wraps the endpoints that take
// a code or password, to slow down guessing.
func (s *Service) Routes(r chi.Router, limit func(http.Handler) http.Handler) {
	r.Group(func(r chi.Router) {
		r.Use(limit)
		r.Post("/auth/otp", httpx.Handle(s.handleRequestOTP))
		r.Post("/auth/otp/verify", httpx.Handle(s.handleVerifyOTP))
		r.Post("/auth/login", httpx.Handle(s.handleLogin))
		r.Post("/auth/2fa", httpx.Handle(s.handle2FA))
		r.Post("/auth/refresh", httpx.Handle(s.handleRefresh))
	})
	r.Group(func(r chi.Router) {
		r.Use(s.RequireAuth)
		r.Post("/auth/logout", httpx.Handle(s.handleLogout))
		r.Get("/me", httpx.Handle(s.handleMe))
		r.Patch("/me", httpx.Handle(s.handleUpdateProfile))
		r.With(limit).Post("/me/totp", httpx.Handle(s.handleStartTOTP))
		r.With(limit).Post("/me/totp/confirm", httpx.Handle(s.handleConfirmTOTP))
	})
}

type deviceFields struct {
	DeviceName string `json:"device_name"`
	Platform   string `json:"platform"`
}

func (d deviceFields) device(r *http.Request) Device {
	return Device{Name: d.DeviceName, Platform: d.Platform, IP: clientIP(r)}
}

func (s *Service) handleRequestOTP(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Phone string `json:"phone"`
	}
	if err := decode(r, &in); err != nil {
		return err
	}
	out, err := s.RequestOTP(r.Context(), in.Phone)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, out)
	return nil
}

func (s *Service) handleVerifyOTP(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Phone string `json:"phone"`
		Code  string `json:"code"`
		deviceFields
	}
	if err := decode(r, &in); err != nil {
		return err
	}
	t, newUser, err := s.VerifyOTP(r.Context(), in.Phone, in.Code, in.device(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, struct {
		*Tokens
		NewUser bool `json:"new_user"`
	}{t, newUser})
	return nil
}

func (s *Service) handleLogin(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Identifier string `json:"identifier"`
		Password   string `json:"password"`
	}
	if err := decode(r, &in); err != nil {
		return err
	}
	ch, err := s.Login(r.Context(), in.Identifier, in.Password)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, ch)
	return nil
}

func (s *Service) handle2FA(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		ChallengeID string `json:"challenge_id"`
		Code        string `json:"code"`
		deviceFields
	}
	if err := decode(r, &in); err != nil {
		return err
	}
	t, err := s.VerifySecondStep(r.Context(), in.ChallengeID, in.Code, in.device(r))
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, t)
	return nil
}

func (s *Service) handleRefresh(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		RefreshToken string `json:"refresh_token"`
	}
	if err := decode(r, &in); err != nil {
		return err
	}
	t, err := s.Refresh(r.Context(), in.RefreshToken)
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, t)
	return nil
}

func (s *Service) handleLogout(w http.ResponseWriter, r *http.Request) error {
	if err := s.Logout(r.Context(), ClaimsFrom(r.Context())); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (s *Service) handleMe(w http.ResponseWriter, r *http.Request) error {
	m, err := s.Me(r.Context(), ClaimsFrom(r.Context()).UserID())
	if err != nil {
		return err
	}
	httpx.JSON(w, http.StatusOK, m)
	return nil
}

func (s *Service) handleStartTOTP(w http.ResponseWriter, r *http.Request) error {
	out, err := s.StartTOTP(r.Context(), ClaimsFrom(r.Context()).UserID())
	if err != nil {
		return err
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, out)
	return nil
}

func (s *Service) handleConfirmTOTP(w http.ResponseWriter, r *http.Request) error {
	var in struct {
		Code string `json:"code"`
	}
	if err := decode(r, &in); err != nil {
		return err
	}
	if err := s.ConfirmTOTP(r.Context(), ClaimsFrom(r.Context()).UserID(), in.Code); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

// ---------- middleware ----------

type ctxKey struct{}

// ClaimsFrom returns the signed-in user's claims. Only valid behind RequireAuth.
func ClaimsFrom(ctx context.Context) *Claims {
	c, _ := ctx.Value(ctxKey{}).(*Claims)
	return c
}

// RequireAuth needs a valid "Authorization: Bearer <access token>" whose
// session is still open.
func (s *Service) RequireAuth(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := r.Header.Get("Authorization")
		token, ok := strings.CutPrefix(h, "Bearer ")
		if !ok || token == "" {
			httpx.Fail(w, r, httpx.ErrUnauthorized)
			return
		}
		c, err := s.Authenticate(r.Context(), token)
		if err != nil {
			httpx.Fail(w, r, err)
			return
		}
		next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), ctxKey{}, c)))
	})
}

// RequireRole lets through only the given roles. Use after RequireAuth.
func RequireRole(roles ...string) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			c := ClaimsFrom(r.Context())
			for _, role := range roles {
				if c != nil && c.Role == role {
					next.ServeHTTP(w, r)
					return
				}
			}
			httpx.Fail(w, r, httpx.ErrForbidden)
		})
	}
}

// ---------- helpers ----------

func decode(r *http.Request, v any) error { return httpx.Decode(r, v) }

// clientIP is the direct peer address. When the API runs behind a proxy,
// the proxy must be trusted to set RemoteAddr (see server setup).
func clientIP(r *http.Request) netip.Addr {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	a, err := netip.ParseAddr(host)
	if err != nil {
		return netip.Addr{}
	}
	return a.Unmap()
}
