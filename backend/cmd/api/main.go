// Command api runs the Navid HTTP API.
package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/navid/backend/internal/admin"
	"github.com/navid/backend/internal/auth"
	"github.com/navid/backend/internal/booking"
	"github.com/navid/backend/internal/clinical"
	"github.com/navid/backend/internal/livekit"
	"github.com/navid/backend/internal/messages"
	"github.com/navid/backend/internal/notify"
	"github.com/navid/backend/internal/payments"
	"github.com/navid/backend/internal/platform/config"
	"github.com/navid/backend/internal/platform/database"
	"github.com/navid/backend/internal/platform/storage"
	"github.com/navid/backend/internal/privacy"
	"github.com/navid/backend/internal/realtime"
	"github.com/navid/backend/internal/records"
	"github.com/navid/backend/internal/server"
)

// version is set at build time: go build -ldflags "-X main.version=$(git rev-parse --short HEAD)"
var version = "dev"

func main() {
	if err := run(); err != nil {
		slog.Error("api stopped", "err", err)
		os.Exit(1)
	}
}

func run() error {
	cfg, err := config.Load()
	if err != nil {
		return fmt.Errorf("config: %w", err)
	}
	setupLogging(cfg)

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	pool, err := database.Open(ctx, cfg.DatabaseURL, cfg.DBMaxConns)
	if err != nil {
		return err
	}
	defer pool.Close()

	if cfg.MigrateOnStart {
		v, err := database.Migrate(pool)
		if err != nil {
			return err
		}
		slog.Info("schema ready", "version", v)
	}

	if cfg.Env == config.EnvProd && (cfg.SMSProvider == "log" || cfg.PaymentsProvider == "fake" || cfg.PushProvider == "log") {
		slog.Warn("TEST PROVIDERS ON: sign-in codes and push messages go to the log and payments always succeed; not for real patients",
			"sms", cfg.SMSProvider, "payments", cfg.PaymentsProvider, "push", cfg.PushProvider)
	}

	var sms auth.SMSSender = auth.LogSender{}
	if cfg.SMSProvider == "termii" {
		sms = auth.Termii{APIKey: cfg.TermiiAPIKey, SenderID: cfg.TermiiSender, BaseURL: cfg.TermiiBaseURL}
	}
	authSvc, err := auth.NewService(pool, auth.Config{JWTSecret: cfg.JWTSecret, DataKey: cfg.DataKey, SMS: sms})
	if err != nil {
		return fmt.Errorf("auth: %w", err)
	}

	video := livekit.New(cfg.LiveKitURL, cfg.LiveKitAPIKey, cfg.LiveKitAPISecret)
	bookingSvc := booking.New(pool, nil).WithVideo(video, cfg.LiveKitURL)
	go sweepHolds(ctx, bookingSvc)

	var gw payments.Gateway = payments.NewFake("fake-webhook-secret")
	if cfg.PaymentsProvider == "paystack" {
		gw = payments.NewPaystack(cfg.PaystackSecretKey, cfg.PaystackBaseURL)
	}
	paySvc := payments.New(pool, payments.Config{Gateway: gw, SMS: sms, CallbackURL: cfg.PaystackCallback, EmailDomain: cfg.PayerEmailDomain})
	go sendRefunds(ctx, paySvc)

	clinicalSvc := clinical.New(pool, sms, nil)
	go expirePrescriptions(ctx, clinicalSvc)

	var push notify.Pusher = notify.LogPush{}
	if cfg.PushProvider == "fcm" {
		fcm, err := notify.NewFCM(cfg.FCMCredentials)
		if err != nil {
			return err
		}
		push = fcm
	}
	notifySvc := notify.New(pool, nil)
	go notify.NewWorker(pool, sms, push, nil).Run(ctx, 3*time.Second)
	go notifySvc.RunReminders(ctx, time.Minute)
	messagesSvc := messages.New(pool, nil)
	recordsSvc := records.New(pool, sms, nil)
	go recordsSvc.RunReminders(ctx, time.Minute)

	store, err := storage.NewLocal(cfg.StorageDir, cfg.DataKey)
	if err != nil {
		return fmt.Errorf("storage: %w", err)
	}
	privacySvc := privacy.New(pool, store, authSvc, nil)
	go privacySvc.RunExports(ctx, 15*time.Second)
	go privacySvc.RunClosures(ctx, time.Hour)

	hub := realtime.NewHub(pool, authSvc, cfg.CORSOrigins)
	go hub.Run(ctx)

	srv := &http.Server{
		Addr:              cfg.Addr,
		Handler:           server.New(server.Deps{DB: pool, Version: version, CORSOrigins: cfg.CORSOrigins, TrustedProxies: cfg.TrustedProxies, Auth: authSvc, Booking: bookingSvc, Payments: paySvc, Clinical: clinicalSvc, Notify: notifySvc, Messages: messagesSvc, Records: recordsSvc, Privacy: privacySvc, Admin: admin.New(pool, nil), Realtime: hub}),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       120 * time.Second,
	}

	errc := make(chan error, 1)
	go func() {
		slog.Info("listening", "addr", cfg.Addr, "env", cfg.Env, "version", version)
		errc <- srv.ListenAndServe()
	}()

	select {
	case err := <-errc:
		if !errors.Is(err, http.ErrServerClosed) {
			return err
		}
	case <-ctx.Done():
		slog.Info("shutting down")
	}

	shutdownCtx, cancel := context.WithTimeout(context.Background(), cfg.ShutdownTimeout)
	defer cancel()
	return srv.Shutdown(shutdownCtx)
}

// sweepHolds marks unpaid holds as expired every 30 seconds. Reads already
// ignore stale holds; this keeps the table tidy.
func sweepHolds(ctx context.Context, b *booking.Service) {
	t := time.NewTicker(30 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			if n, err := b.ExpireHolds(ctx); err != nil {
				slog.Warn("hold sweep failed", "err", err)
			} else if n > 0 {
				slog.Info("holds expired", "count", n)
			}
		}
	}
}

func setupLogging(cfg config.Config) {
	var level slog.Level
	_ = level.UnmarshalText([]byte(cfg.LogLevel))
	opts := &slog.HandlerOptions{Level: level}
	var h slog.Handler = slog.NewJSONHandler(os.Stdout, opts)
	if cfg.Env == config.EnvDev {
		h = slog.NewTextHandler(os.Stdout, opts)
	}
	slog.SetDefault(slog.New(h))
}

// sendRefunds sends approved refunds to Paystack every minute.
func sendRefunds(ctx context.Context, p *payments.Service) {
	t := time.NewTicker(time.Minute)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			if n, err := p.SendRefunds(ctx); err != nil {
				slog.Warn("refund send failed", "err", err, "sent", n)
			} else if n > 0 {
				slog.Info("refunds sent", "count", n)
			}
		}
	}
}

// expirePrescriptions marks past-date prescriptions every hour. Reads already
// treat them as expired; this keeps the status column right.
func expirePrescriptions(ctx context.Context, c *clinical.Service) {
	t := time.NewTicker(time.Hour)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			if n, err := c.ExpirePrescriptions(ctx); err != nil {
				slog.Warn("prescription expiry failed", "err", err)
			} else if n > 0 {
				slog.Info("prescriptions expired", "count", n)
			}
		}
	}
}
