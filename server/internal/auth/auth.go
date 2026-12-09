package auth

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"math"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

// CookieName is the name of the session cookie.
const CookieName = "termote_session"

const (
	// DefaultSessionTTL is how long a session lasts when Options.SessionTTL is 0.
	DefaultSessionTTL = 24 * time.Hour
	// Login attempts: a burst of loginBurst, then one every loginInterval per
	// client IP.
	loginBurst    = 5
	loginInterval = 12 * time.Second
	// maxLoginBody caps the size of a login request body.
	maxLoginBody = 4 << 10
	// loginReadTimeout bounds how long reading a login body may take, so slow
	// or stalled clients cannot hold connections open indefinitely.
	loginReadTimeout = 10 * time.Second
)

// Options configures a Service.
type Options struct {
	Username string
	Password string
	// SessionTTL is the session lifetime; DefaultSessionTTL when 0.
	SessionTTL time.Duration
	// SecureCookie sets the Secure attribute on the session cookie. Only turn
	// it off for local development over plain HTTP.
	SecureCookie bool
	// TrustProxy makes the client IP used for rate limiting come from the last
	// X-Forwarded-For entry, as appended by the reverse proxy in front of
	// Termote. Leave it off when Termote is reachable directly.
	TrustProxy bool
	// AllowedOrigins are extra origins (besides the request's own host)
	// accepted by CheckOrigin, such as the dev-mode CORS origin.
	AllowedOrigins []string
	Logger         *slog.Logger
	// Now overrides the clock in tests.
	Now func() time.Time
}

// Service provides the authentication handlers and middleware.
type Service struct {
	userHash       [sha256.Size]byte
	passHash       [sha256.Size]byte
	username       string
	ttl            time.Duration
	secureCookie   bool
	trustProxy     bool
	allowedOrigins []string
	logger         *slog.Logger
	readTimeout    time.Duration
	now            func() time.Time
	sessions       *Store
	limiter        *Limiter
}

// New returns a Service for the configured single user.
func New(opts Options) *Service {
	ttl := opts.SessionTTL
	if ttl <= 0 {
		ttl = DefaultSessionTTL
	}
	now := opts.Now
	if now == nil {
		now = time.Now
	}
	logger := opts.Logger
	if logger == nil {
		logger = slog.New(slog.DiscardHandler)
	}
	origins := make([]string, 0, len(opts.AllowedOrigins))
	for _, o := range opts.AllowedOrigins {
		if n, ok := normalizeOrigin(o); ok {
			origins = append(origins, n)
		}
	}
	return &Service{
		userHash:       sha256.Sum256([]byte(opts.Username)),
		passHash:       sha256.Sum256([]byte(opts.Password)),
		username:       opts.Username,
		ttl:            ttl,
		secureCookie:   opts.SecureCookie,
		trustProxy:     opts.TrustProxy,
		allowedOrigins: origins,
		logger:         logger,
		readTimeout:    loginReadTimeout,
		now:            now,
		sessions:       NewStore(ttl, now),
		limiter:        NewLimiter(loginInterval, loginBurst, now),
	}
}

type loginRequest struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

type userResponse struct {
	Username string `json:"username"`
}

// HandleLogin handles POST /api/auth/login.
func (s *Service) HandleLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		w.Header().Set("Allow", http.MethodPost)
		writeError(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}

	ip := s.clientIP(r)
	if ok, wait := s.limiter.Allow(ip); !ok {
		secs := int(math.Ceil(wait.Seconds()))
		w.Header().Set("Retry-After", strconv.Itoa(max(secs, 1)))
		s.logger.Warn("login rate limited", slog.String("ip", ip))
		writeError(w, http.StatusTooManyRequests, "too many login attempts")
		return
	}

	// The server only sets ReadHeaderTimeout (a global ReadTimeout would cut
	// WebSocket sessions), so bound the body read here. Uses the real clock:
	// deadlines are enforced by the network stack.
	if err := http.NewResponseController(w).SetReadDeadline(time.Now().Add(s.readTimeout)); err != nil {
		s.logger.Warn("cannot set login read deadline", slog.Any("error", err))
	}

	var req loginRequest
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxLoginBody))
	if err := dec.Decode(&req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid request body")
		return
	}
	// The body must hold exactly one JSON value: anything after it (other
	// than whitespace within the size limit) is rejected.
	if err := dec.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		writeError(w, http.StatusBadRequest, "invalid request body")
		return
	}

	if !s.credentialsMatch(req.Username, req.Password) {
		s.logger.Warn("login failed", slog.String("ip", ip))
		writeError(w, http.StatusUnauthorized, "invalid credentials")
		return
	}

	// Replace any session the client already had.
	if c, err := r.Cookie(CookieName); err == nil {
		s.sessions.Delete(c.Value)
	}
	sess, err := s.sessions.Create(s.username)
	if err != nil {
		s.logger.Error("create session", slog.Any("error", err))
		writeError(w, http.StatusInternalServerError, "internal error")
		return
	}
	// Round MaxAge up so sub-second TTLs never yield MaxAge 0 (omitted); the
	// store still enforces the exact expiry.
	maxAge := int(math.Ceil(s.ttl.Seconds()))
	http.SetCookie(w, s.cookie(sess.ID, sess.ExpiresAt, maxAge))
	s.logger.Info("login succeeded", slog.String("ip", ip))
	writeJSON(w, http.StatusOK, userResponse{Username: sess.Username})
}

// HandleLogout handles POST /api/auth/logout.
func (s *Service) HandleLogout(w http.ResponseWriter, r *http.Request) {
	if c, err := r.Cookie(CookieName); err == nil {
		s.sessions.Delete(c.Value)
	}
	http.SetCookie(w, s.cookie("", time.Unix(0, 0), -1))
	w.WriteHeader(http.StatusNoContent)
}

// HandleMe handles GET /api/auth/me.
func (s *Service) HandleMe(w http.ResponseWriter, r *http.Request) {
	sess, ok := s.session(r)
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized")
		return
	}
	writeJSON(w, http.StatusOK, userResponse{Username: sess.Username})
}

type contextKey struct{}

// Require rejects requests without a valid session with 401 and otherwise
// passes them to next with the session available via FromContext.
func (s *Service) Require(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		sess, ok := s.session(r)
		if !ok {
			writeError(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		next.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), contextKey{}, sess)))
	})
}

// FromContext returns the session attached by Require.
func FromContext(ctx context.Context) (Session, bool) {
	sess, ok := ctx.Value(contextKey{}).(Session)
	return sess, ok
}

// CheckOrigin reports whether a WebSocket upgrade request comes from an
// allowed origin: the Origin header must be present and either match the
// request's Host or one of the configured allowed origins. Browsers always
// send Origin on WebSocket handshakes, so a missing header is rejected to
// prevent cross-site WebSocket hijacking.
func (s *Service) CheckOrigin(r *http.Request) bool {
	u, err := url.Parse(r.Header.Get("Origin"))
	if err != nil || u.Host == "" || (u.Scheme != "http" && u.Scheme != "https") {
		return false
	}
	if strings.EqualFold(u.Host, r.Host) {
		return true
	}
	normalized, ok := normalizeOrigin(u.Scheme + "://" + u.Host)
	if !ok {
		return false
	}
	for _, allowed := range s.allowedOrigins {
		if normalized == allowed {
			return true
		}
	}
	return false
}

// normalizeOrigin lowercases an http(s) origin and drops the scheme's default
// port, matching how browsers serialize the Origin header.
func normalizeOrigin(raw string) (string, bool) {
	u, err := url.Parse(strings.TrimSuffix(raw, "/"))
	if err != nil || u.Host == "" || (u.Scheme != "http" && u.Scheme != "https") {
		return "", false
	}
	scheme := strings.ToLower(u.Scheme)
	host := strings.ToLower(u.Host)
	if (scheme == "http" && u.Port() == "80") || (scheme == "https" && u.Port() == "443") {
		host = strings.TrimSuffix(host, ":"+u.Port())
	}
	return scheme + "://" + host, true
}

func (s *Service) session(r *http.Request) (Session, bool) {
	c, err := r.Cookie(CookieName)
	if err != nil || c.Value == "" {
		return Session{}, false
	}
	return s.sessions.Get(c.Value)
}

// credentialsMatch compares fixed-size hashes so neither the result nor the
// time taken reveals the credentials' contents or lengths. Both comparisons
// always run.
func (s *Service) credentialsMatch(username, password string) bool {
	u := sha256.Sum256([]byte(username))
	p := sha256.Sum256([]byte(password))
	userOK := subtle.ConstantTimeCompare(u[:], s.userHash[:])
	passOK := subtle.ConstantTimeCompare(p[:], s.passHash[:])
	return userOK&passOK == 1
}

func (s *Service) cookie(value string, expires time.Time, maxAge int) *http.Cookie {
	return &http.Cookie{ //nolint:gosec // Secure is configurable on purpose for local HTTP dev; on by default.
		Name:     CookieName,
		Value:    value,
		Path:     "/",
		Expires:  expires,
		MaxAge:   maxAge,
		HttpOnly: true,
		Secure:   s.secureCookie,
		SameSite: http.SameSiteStrictMode,
	}
}

// clientIP returns the IP used as the rate limiting key.
func (s *Service) clientIP(r *http.Request) string {
	if s.trustProxy {
		if xff := r.Header.Values("X-Forwarded-For"); len(xff) > 0 {
			parts := strings.Split(xff[len(xff)-1], ",")
			if ip := strings.TrimSpace(parts[len(parts)-1]); ip != "" {
				return ip
			}
		}
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func writeError(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]string{"error": msg})
}
