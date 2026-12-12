// Command termote runs the Termote server.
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

	"github.com/erickzanardo/termote/server/internal/auth"
	"github.com/erickzanardo/termote/server/internal/config"
	"github.com/erickzanardo/termote/server/internal/containers"
	"github.com/erickzanardo/termote/server/internal/httpapi"
	"github.com/erickzanardo/termote/server/internal/terminal"
	"github.com/moby/moby/client"
)

const shutdownTimeout = 15 * time.Second

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	if err := run(logger); err != nil {
		logger.Error("termote stopped", slog.Any("error", err))
		os.Exit(1)
	}
}

func run(logger *slog.Logger) error {
	cfg, err := config.Load()
	if err != nil {
		return err
	}

	info, err := os.Stat(cfg.StaticDir)
	if err != nil || !info.IsDir() {
		return fmt.Errorf("%s: static directory %q not found", config.EnvStaticDir, cfg.StaticDir)
	}

	var allowedOrigins []string
	if cfg.DevCORSOrigin != "" {
		allowedOrigins = append(allowedOrigins, cfg.DevCORSOrigin)
		logger.Warn("dev CORS enabled", slog.String("origin", cfg.DevCORSOrigin))
	}
	if !cfg.CookieSecure {
		logger.Warn("session cookie Secure attribute disabled; use only for local development")
	}
	authSvc := auth.New(auth.Options{
		Username:       cfg.Username,
		Password:       cfg.Password,
		SessionTTL:     cfg.SessionTTL,
		SecureCookie:   cfg.CookieSecure,
		TrustProxy:     cfg.TrustProxy,
		AllowedOrigins: allowedOrigins,
		Logger:         logger,
	})

	docker, err := client.New(client.FromEnv)
	if err != nil {
		return fmt.Errorf("docker client: %w", err)
	}
	defer docker.Close()
	containerSvc := containers.New(containers.Options{
		Docker:       docker,
		DefaultImage: cfg.DefaultImage,
		Memory:       cfg.ContainerMemory,
		MemoryMax:    cfg.ContainerMemoryMax,
		CPUs:         cfg.ContainerCPUs,
		Logger:       logger,
	})

	terminals := terminal.New(terminal.Options{Docker: docker, Logger: logger})

	// No WriteTimeout: it would cut terminal WebSockets, and requests such as
	// clones (a docker commit) can take minutes for big containers.
	srv := &http.Server{
		Addr: cfg.ListenAddr,
		Handler: httpapi.NewRouter(httpapi.Options{
			Logger:        logger,
			Static:        os.DirFS(cfg.StaticDir),
			Auth:          authSvc,
			Containers:    containerSvc,
			Terminals:     terminals,
			DevCORSOrigin: cfg.DevCORSOrigin,
		}),
		ReadHeaderTimeout: 10 * time.Second,
		ErrorLog:          slog.NewLogLogger(logger.Handler(), slog.LevelError),
	}

	// Shutdown does not close hijacked connections such as terminal
	// WebSockets: close them as soon as shutdown starts.
	srv.RegisterOnShutdown(terminals.CloseAll)

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	serveErr := make(chan error, 1)
	go func() {
		logger.Info("termote listening", slog.String("addr", cfg.ListenAddr), slog.String("static_dir", cfg.StaticDir))
		serveErr <- srv.ListenAndServe()
	}()

	select {
	case err := <-serveErr:
		return err
	case <-ctx.Done():
	}

	logger.Info("shutting down")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), shutdownTimeout)
	defer cancel()
	shutdownErr := srv.Shutdown(shutdownCtx)
	// Wait for terminal sessions to hang up their shells before the Docker
	// client is closed.
	if err := terminals.Wait(shutdownCtx); err != nil {
		logger.Warn("terminal sessions still open at shutdown", slog.Any("error", err))
	}
	if shutdownErr != nil {
		return fmt.Errorf("graceful shutdown: %w", shutdownErr)
	}
	if err := <-serveErr; err != nil && !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	logger.Info("termote stopped")
	return nil
}
