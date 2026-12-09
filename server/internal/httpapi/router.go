// Package httpapi wires Termote's HTTP routes: the REST API under /api and the
// static web portal everywhere else.
package httpapi

import (
	"bytes"
	"encoding/json"
	"errors"
	"io/fs"
	"log/slog"
	"net/http"
	"path"
	"strings"
	"time"

	"github.com/erickzanardo/termote/server/internal/apierror"
	"github.com/erickzanardo/termote/server/internal/auth"
)

// Options configures the router.
type Options struct {
	Logger *slog.Logger
	// Static holds the web portal build and must contain index.html, which is
	// served for unknown non-API paths so the single-page app can handle
	// client-side routes.
	Static fs.FS
	Auth   *auth.Service
	// Containers backs the /api/containers routes; they are not registered
	// when nil.
	Containers ContainerService
	// Terminals backs GET /api/containers/{id}/terminal; it is not
	// registered unless both Containers and Terminals are set.
	Terminals TerminalService
	// DevCORSOrigin, when set, is allowed to call the API cross-origin with
	// credentials. Meant for local development only.
	DevCORSOrigin string
	// BodyReadTimeout bounds how long reading a request body may take;
	// DefaultBodyReadTimeout when 0.
	BodyReadTimeout time.Duration
}

// DefaultBodyReadTimeout is the default for Options.BodyReadTimeout.
const DefaultBodyReadTimeout = 10 * time.Second

// NewRouter returns the root handler.
func NewRouter(opts Options) http.Handler {
	// Every route on api requires a session.
	api := http.NewServeMux()
	api.HandleFunc("POST /api/auth/logout", opts.Auth.HandleLogout)
	api.HandleFunc("GET /api/auth/me", opts.Auth.HandleMe)
	if opts.Containers != nil {
		containerHandlers{svc: opts.Containers, logger: opts.Logger}.register(api)
		if opts.Terminals != nil {
			th := terminalHandler{auth: opts.Auth, containers: opts.Containers, terminals: opts.Terminals, logger: opts.Logger}
			api.HandleFunc("GET /api/containers/{id}/terminal", th.serve)
		}
	}
	api.HandleFunc("/api/", func(w http.ResponseWriter, _ *http.Request) {
		apierror.Write(w, http.StatusNotFound, apierror.CodeNotFound, "not found")
	})

	// Public routes are registered with more specific patterns than "/api/",
	// so anything else under /api goes through the auth middleware.
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/health", handleHealth)
	mux.HandleFunc("/api/auth/login", opts.Auth.HandleLogin)
	mux.Handle("/api/", opts.Auth.Require(api))
	mux.Handle("/", spaHandler(opts.Static))

	var h http.Handler = mux
	if opts.DevCORSOrigin != "" {
		h = devCORS(opts.DevCORSOrigin, h)
	}
	timeout := opts.BodyReadTimeout
	if timeout <= 0 {
		timeout = DefaultBodyReadTimeout
	}
	return boundBodyReads(timeout, opts.Logger, logRequests(opts.Logger, h))
}

// boundBodyReads sets a read deadline on requests that carry a body.
//
// The server only sets ReadHeaderTimeout: a global ReadTimeout would also cut
// long-lived WebSocket connections. Without a deadline, a client that declares
// a body and stalls can hold a connection forever, even when the handler
// rejects the request without reading the body, because net/http drains the
// unread body before replying. Once the body has been read to EOF, net/http
// clears the deadline itself when it starts its background read, so slow
// handlers are not canceled. Requests without a body (including WebSocket
// upgrades) are left untouched.
func boundBodyReads(timeout time.Duration, logger *slog.Logger, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Body != nil && r.Body != http.NoBody {
			if err := http.NewResponseController(w).SetReadDeadline(time.Now().Add(timeout)); err != nil {
				logger.Warn("cannot set request read deadline", slog.Any("error", err))
			}
		}
		next.ServeHTTP(w, r)
	})
}

// devCORS lets the configured origin call the API with credentials and answers
// its preflight requests. Requests from other origins get no CORS headers.
func devCORS(origin string, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Add("Vary", "Origin")
		if !strings.EqualFold(r.Header.Get("Origin"), origin) {
			next.ServeHTTP(w, r)
			return
		}
		h := w.Header()
		h.Set("Access-Control-Allow-Origin", r.Header.Get("Origin"))
		h.Set("Access-Control-Allow-Credentials", "true")
		if r.Method == http.MethodOptions && r.Header.Get("Access-Control-Request-Method") != "" {
			h.Set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE")
			h.Set("Access-Control-Allow-Headers", "Content-Type")
			h.Set("Access-Control-Max-Age", "600")
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func handleHealth(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

// spaHandler serves files from static, falling back to index.html for paths
// that do not name an existing file.
func spaHandler(static fs.FS) http.Handler {
	files := http.FileServerFS(static)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			w.Header().Set("Allow", "GET, HEAD")
			http.Error(w, http.StatusText(http.StatusMethodNotAllowed), http.StatusMethodNotAllowed)
			return
		}

		name := strings.TrimPrefix(path.Clean("/"+r.URL.Path), "/")
		if name != "" {
			if info, err := fs.Stat(static, name); err == nil && !info.IsDir() {
				files.ServeHTTP(w, r)
				return
			} else if err != nil && !errors.Is(err, fs.ErrNotExist) {
				http.Error(w, http.StatusText(http.StatusInternalServerError), http.StatusInternalServerError)
				return
			}
		}

		serveIndex(w, r, static)
	})
}

// serveIndex writes index.html without the "/index.html" redirect that
// http.ServeFileFS applies, so any client-side route can receive it.
func serveIndex(w http.ResponseWriter, r *http.Request, static fs.FS) {
	data, err := fs.ReadFile(static, "index.html")
	if err != nil {
		http.Error(w, http.StatusText(http.StatusNotFound), http.StatusNotFound)
		return
	}
	var modTime time.Time
	if info, err := fs.Stat(static, "index.html"); err == nil {
		modTime = info.ModTime()
	}
	http.ServeContent(w, r, "index.html", modTime, bytes.NewReader(data))
}

type statusRecorder struct {
	http.ResponseWriter
	status int
}

func (s *statusRecorder) WriteHeader(code int) {
	s.status = code
	s.ResponseWriter.WriteHeader(code)
}

// Unwrap lets http.ResponseController and the WebSocket library reach the
// underlying writer to hijack the connection.
func (s *statusRecorder) Unwrap() http.ResponseWriter { return s.ResponseWriter }

func logRequests(logger *slog.Logger, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		rec := &statusRecorder{ResponseWriter: w, status: http.StatusOK}
		next.ServeHTTP(rec, r)
		logger.Info("http request",
			slog.String("method", r.Method),
			slog.String("path", r.URL.Path),
			slog.Int("status", rec.status),
			slog.Duration("duration", time.Since(start)),
		)
	})
}
