package auth

import (
	"bufio"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"
)

func newTestService(t *testing.T, clock *fakeClock, opts Options) *Service {
	t.Helper()
	if opts.Username == "" {
		opts.Username = "admin"
	}
	if opts.Password == "" {
		opts.Password = "s3cret"
	}
	opts.Now = clock.Now
	return New(opts)
}

func loginReq(t *testing.T, body string) *http.Request {
	t.Helper()
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/auth/login", strings.NewReader(body))
	r.RemoteAddr = "203.0.113.7:5555"
	return r
}

func login(t *testing.T, s *Service, user, pass string) *httptest.ResponseRecorder {
	t.Helper()
	body, _ := json.Marshal(loginRequest{Username: user, Password: pass})
	rec := httptest.NewRecorder()
	s.HandleLogin(rec, loginReq(t, string(body)))
	return rec
}

func sessionCookie(t *testing.T, rec *httptest.ResponseRecorder) *http.Cookie {
	t.Helper()
	for _, c := range rec.Result().Cookies() {
		if c.Name == CookieName {
			return c
		}
	}
	t.Fatal("no session cookie set")
	return nil
}

func withCookie(r *http.Request, c *http.Cookie) *http.Request {
	r.AddCookie(&http.Cookie{Name: c.Name, Value: c.Value})
	return r
}

func TestLoginSuccess(t *testing.T) {
	s := newTestService(t, newFakeClock(), Options{SecureCookie: true, SessionTTL: 2 * time.Hour})
	rec := login(t, s, "admin", "s3cret")

	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rec.Code, rec.Body)
	}
	var body userResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || body.Username != "admin" {
		t.Fatalf("body = %s", rec.Body)
	}

	c := sessionCookie(t, rec)
	if !c.HttpOnly || !c.Secure || c.SameSite != http.SameSiteStrictMode || c.Path != "/" {
		t.Fatalf("cookie attributes wrong: %+v", c)
	}
	if c.MaxAge != int((2 * time.Hour).Seconds()) {
		t.Fatalf("MaxAge = %d", c.MaxAge)
	}
	if _, ok := s.sessions.Get(c.Value); !ok {
		t.Fatal("session not stored")
	}
}

func TestLoginInsecureCookie(t *testing.T) {
	s := newTestService(t, newFakeClock(), Options{SecureCookie: false})
	if c := sessionCookie(t, login(t, s, "admin", "s3cret")); c.Secure {
		t.Fatal("cookie should not be Secure when disabled")
	}
}

func TestLoginFailure(t *testing.T) {
	s := newTestService(t, newFakeClock(), Options{})
	for _, tc := range []struct{ user, pass string }{
		{"admin", "wrong"},
		{"root", "s3cret"},
		{"", ""},
		{"admin", "s3cret "},
	} {
		rec := login(t, s, tc.user, tc.pass)
		if rec.Code != http.StatusUnauthorized {
			t.Fatalf("%q/%q: status = %d", tc.user, tc.pass, rec.Code)
		}
		if len(rec.Result().Cookies()) != 0 {
			t.Fatalf("%q/%q: cookie set on failure", tc.user, tc.pass)
		}
	}
	if s.sessions.Len() != 0 {
		t.Fatal("sessions created on failed login")
	}
}

func TestLoginSubSecondTTLRoundsMaxAgeUp(t *testing.T) {
	for ttl, want := range map[time.Duration]int{
		500 * time.Millisecond:  1,
		1500 * time.Millisecond: 2,
		time.Second:             1,
	} {
		s := newTestService(t, newFakeClock(), Options{SessionTTL: ttl})
		if c := sessionCookie(t, login(t, s, "admin", "s3cret")); c.MaxAge != want {
			t.Errorf("ttl %v: MaxAge = %d, want %d", ttl, c.MaxAge, want)
		}
	}
}

func TestLoginStalledBodyTimesOut(t *testing.T) {
	s := New(Options{Username: "admin", Password: "s3cret"})
	s.readTimeout = 200 * time.Millisecond
	srv := httptest.NewServer(http.HandlerFunc(s.HandleLogin))
	defer srv.Close()

	var d net.Dialer
	conn, err := d.DialContext(t.Context(), "tcp", srv.Listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	// Promise a 100-byte body and send only part of it.
	_, _ = io.WriteString(conn, "POST /api/auth/login HTTP/1.1\r\nHost: x\r\n"+
		"Content-Type: application/json\r\nContent-Length: 100\r\n\r\n{\"username\":")
	_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))

	start := time.Now()
	resp, err := http.ReadResponse(bufio.NewReader(conn), nil)
	if err != nil {
		t.Fatalf("no response to a stalled body: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusBadRequest {
		t.Fatalf("status = %d, want 400", resp.StatusCode)
	}
	if elapsed := time.Since(start); elapsed > 3*time.Second {
		t.Fatalf("took %v to give up on the body", elapsed)
	}
}

func TestLoginBadRequests(t *testing.T) {
	s := newTestService(t, newFakeClock(), Options{})

	valid := `{"username":"admin","password":"s3cret"}`
	bodies := []string{
		"", "not json", `{"username": 1}`,
		`{"username":"` + strings.Repeat("a", maxLoginBody) + `"}`,
		valid + " not json",
		valid + valid,
		valid + strings.Repeat(" ", maxLoginBody),
	}
	for i, body := range bodies {
		// Separate IPs so the rate limiter does not interfere.
		r := loginReq(t, body)
		r.RemoteAddr = "192.0.2." + strconv.Itoa(i) + ":1"
		rec := httptest.NewRecorder()
		s.HandleLogin(rec, r)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("body %.60q: status = %d", body, rec.Code)
		}
	}
	if s.sessions.Len() != 0 {
		t.Fatal("session created from a malformed body")
	}

	rec := httptest.NewRecorder()
	s.HandleLogin(rec, loginReq(t, valid+"\n  "))
	if rec.Code != http.StatusOK {
		t.Fatalf("trailing whitespace: status = %d", rec.Code)
	}

	rec = httptest.NewRecorder()
	s.HandleLogin(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/auth/login", nil))
	if rec.Code != http.StatusMethodNotAllowed || rec.Header().Get("Allow") != http.MethodPost {
		t.Fatalf("GET: status = %d", rec.Code)
	}
}

func TestLoginRateLimit(t *testing.T) {
	clock := newFakeClock()
	s := newTestService(t, clock, Options{})

	for i := range loginBurst {
		if rec := login(t, s, "admin", "wrong"); rec.Code != http.StatusUnauthorized {
			t.Fatalf("attempt %d: status = %d", i, rec.Code)
		}
	}
	// Even correct credentials are refused while limited.
	rec := login(t, s, "admin", "s3cret")
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("status = %d, want 429", rec.Code)
	}
	if got := rec.Header().Get("Retry-After"); got != "12" {
		t.Fatalf("Retry-After = %q, want 12", got)
	}

	// Another IP is unaffected.
	r := loginReq(t, `{"username":"admin","password":"s3cret"}`)
	r.RemoteAddr = "198.51.100.1:1"
	rec = httptest.NewRecorder()
	s.HandleLogin(rec, r)
	if rec.Code != http.StatusOK {
		t.Fatalf("other IP: status = %d", rec.Code)
	}

	clock.Advance(loginInterval)
	if rec := login(t, s, "admin", "s3cret"); rec.Code != http.StatusOK {
		t.Fatalf("after refill: status = %d", rec.Code)
	}
}

func TestLoginReplacesExistingSession(t *testing.T) {
	s := newTestService(t, newFakeClock(), Options{})
	first := sessionCookie(t, login(t, s, "admin", "s3cret"))

	rec := httptest.NewRecorder()
	s.HandleLogin(rec, withCookie(loginReq(t, `{"username":"admin","password":"s3cret"}`), first))
	second := sessionCookie(t, rec)

	if first.Value == second.Value {
		t.Fatal("session id reused")
	}
	if _, ok := s.sessions.Get(first.Value); ok {
		t.Fatal("old session still valid")
	}
}

func TestClientIP(t *testing.T) {
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/", nil)
	r.RemoteAddr = "10.0.0.2:1234"
	r.Header.Add("X-Forwarded-For", "1.1.1.1, 2.2.2.2")
	r.Header.Add("X-Forwarded-For", "3.3.3.3")

	if got := New(Options{}).clientIP(r); got != "10.0.0.2" {
		t.Fatalf("untrusted proxy: ip = %q", got)
	}
	if got := New(Options{TrustProxy: true}).clientIP(r); got != "3.3.3.3" {
		t.Fatalf("trusted proxy: ip = %q", got)
	}
	r.Header.Del("X-Forwarded-For")
	if got := New(Options{TrustProxy: true}).clientIP(r); got != "10.0.0.2" {
		t.Fatalf("trusted proxy without header: ip = %q", got)
	}
}

func TestMe(t *testing.T) {
	clock := newFakeClock()
	s := newTestService(t, clock, Options{SessionTTL: time.Hour})
	c := sessionCookie(t, login(t, s, "admin", "s3cret"))

	me := func(cookie *http.Cookie) *httptest.ResponseRecorder {
		r := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/auth/me", nil)
		if cookie != nil {
			r = withCookie(r, cookie)
		}
		rec := httptest.NewRecorder()
		s.HandleMe(rec, r)
		return rec
	}

	rec := me(c)
	if rec.Code != http.StatusOK || strings.TrimSpace(rec.Body.String()) != `{"username":"admin"}` {
		t.Fatalf("me: %d %s", rec.Code, rec.Body)
	}
	if rec := me(nil); rec.Code != http.StatusUnauthorized {
		t.Fatalf("no cookie: status = %d", rec.Code)
	}
	if rec := me(&http.Cookie{Name: CookieName, Value: "forged"}); rec.Code != http.StatusUnauthorized {
		t.Fatalf("forged cookie: status = %d", rec.Code)
	}
	clock.Advance(time.Hour)
	if rec := me(c); rec.Code != http.StatusUnauthorized {
		t.Fatalf("expired: status = %d", rec.Code)
	}
}

func TestLogout(t *testing.T) {
	s := newTestService(t, newFakeClock(), Options{SecureCookie: true})
	c := sessionCookie(t, login(t, s, "admin", "s3cret"))

	rec := httptest.NewRecorder()
	s.HandleLogout(rec, withCookie(httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/auth/logout", nil), c))
	if rec.Code != http.StatusNoContent {
		t.Fatalf("status = %d", rec.Code)
	}
	cleared := sessionCookie(t, rec)
	if cleared.Value != "" || cleared.MaxAge >= 0 || !cleared.HttpOnly || !cleared.Secure || cleared.Path != "/" {
		t.Fatalf("cookie not cleared properly: %+v", cleared)
	}
	if _, ok := s.sessions.Get(c.Value); ok {
		t.Fatal("session still valid after logout")
	}

	// Logging out without a cookie still clears it.
	rec = httptest.NewRecorder()
	s.HandleLogout(rec, httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/auth/logout", nil))
	if rec.Code != http.StatusNoContent {
		t.Fatalf("status = %d", rec.Code)
	}
}

func TestRequire(t *testing.T) {
	s := newTestService(t, newFakeClock(), Options{})
	c := sessionCookie(t, login(t, s, "admin", "s3cret"))

	var gotUser string
	h := s.Require(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		sess, ok := FromContext(r.Context())
		if !ok {
			t.Error("no session in context")
		}
		gotUser = sess.Username
		w.WriteHeader(http.StatusTeapot)
	}))

	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/x", nil))
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("no cookie: status = %d", rec.Code)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/json" {
		t.Fatalf("content-type = %q", ct)
	}

	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, withCookie(httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/x", nil), &http.Cookie{Name: CookieName, Value: ""}))
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("empty cookie: status = %d", rec.Code)
	}

	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, withCookie(httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/x", nil), c))
	if rec.Code != http.StatusTeapot || gotUser != "admin" {
		t.Fatalf("valid cookie: status = %d user = %q", rec.Code, gotUser)
	}

	if _, ok := FromContext(t.Context()); ok {
		t.Fatal("FromContext on a bare context")
	}
}

func TestCheckOrigin(t *testing.T) {
	s := New(Options{AllowedOrigins: []string{"http://localhost:3000/", "https://[::1]:443", "not an origin"}})
	tests := []struct {
		origin string
		want   bool
	}{
		{"https://termote.example.com", true},
		{"https://TERMOTE.example.com", true},
		{"http://termote.example.com", true},
		{"http://localhost:3000", true},
		{"http://LOCALHOST:3000", true},
		{"", false},
		{"null", false},
		{"https://evil.example.com", false},
		{"https://termote.example.com.evil.com", false},
		{"https://termote.example.com:8443", false},
		{"http://localhost:3001", false},
		{"https://[::1]", true},
		{"https://[::1]:443", true},
		{"http://[::1]", false},
		{"ws://termote.example.com", false},
		{"%zz", false},
	}
	for _, tt := range tests {
		r := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/containers/1/terminal", nil)
		r.Host = "termote.example.com"
		if tt.origin != "" {
			r.Header.Set("Origin", tt.origin)
		}
		if got := s.CheckOrigin(r); got != tt.want {
			t.Errorf("CheckOrigin(%q) = %v, want %v", tt.origin, got, tt.want)
		}
	}
}
