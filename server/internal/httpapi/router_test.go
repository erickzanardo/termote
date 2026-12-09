package httpapi

import (
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/erickzanardo/termote/server/internal/auth"
)

const indexHTML = "<html>termote</html>"

const devOrigin = "http://localhost:3000"

func newTestRouterWith(devCORS string) http.Handler {
	static := fstest.MapFS{
		"index.html":    {Data: []byte(indexHTML)},
		"main.dart.js":  {Data: []byte("console.log('hi')")},
		"assets/a.json": {Data: []byte(`{"a":1}`)},
	}
	return NewRouter(Options{
		Logger:        slog.New(slog.NewTextHandler(io.Discard, nil)),
		Static:        static,
		Auth:          auth.New(auth.Options{Username: "admin", Password: "pw", SecureCookie: true}),
		DevCORSOrigin: devCORS,
	})
}

func newTestRouter() http.Handler { return newTestRouterWith("") }

func do(t *testing.T, h http.Handler, method, target string) *httptest.ResponseRecorder {
	t.Helper()
	return doReq(t, h, httptest.NewRequestWithContext(t.Context(), method, target, nil))
}

func doReq(t *testing.T, h http.Handler, r *http.Request) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, r)
	return rec
}

// loginCookie logs in through the router and returns the session cookie.
func loginCookie(t *testing.T, h http.Handler) *http.Cookie {
	t.Helper()
	return loginWith(t, h, "pw")
}

func loginWith(t *testing.T, h http.Handler, password string) *http.Cookie {
	t.Helper()
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/auth/login",
		strings.NewReader(`{"username":"admin","password":"`+password+`"}`))
	rec := doReq(t, h, r)
	if rec.Code != http.StatusOK {
		t.Fatalf("login: status = %d, body %s", rec.Code, rec.Body)
	}
	for _, c := range rec.Result().Cookies() {
		if c.Name == auth.CookieName {
			return c
		}
	}
	t.Fatal("login: no session cookie")
	return nil
}

func authed(t *testing.T, method, target string, c *http.Cookie) *http.Request {
	r := httptest.NewRequestWithContext(t.Context(), method, target, nil)
	r.AddCookie(&http.Cookie{Name: c.Name, Value: c.Value})
	return r
}

// decodeError checks that rec holds a JSON error body and returns its code and
// message.
func decodeError(t *testing.T, rec *httptest.ResponseRecorder) (code, message string) {
	t.Helper()
	if ct := rec.Header().Get("Content-Type"); ct != "application/json" {
		t.Errorf("Content-Type = %q, want application/json", ct)
	}
	var body struct {
		Error *struct {
			Code    string `json:"code"`
			Message string `json:"message"`
		} `json:"error"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || body.Error == nil || body.Error.Code == "" || body.Error.Message == "" {
		t.Fatalf("not an error body: %s", rec.Body)
	}
	return body.Error.Code, body.Error.Message
}

func TestErrorFormat(t *testing.T) {
	h := newTestRouter()
	for _, tc := range []struct {
		name   string
		req    *http.Request
		status int
		code   string
	}{
		{"no session", httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/auth/me", nil), http.StatusUnauthorized, "unauthorized"},
		{"login wrong method", httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/auth/login", nil), http.StatusMethodNotAllowed, "method_not_allowed"},
		{"login bad body", httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/auth/login", strings.NewReader("x")), http.StatusBadRequest, "invalid_request"},
		{"login wrong password", httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/auth/login", strings.NewReader(`{"username":"admin","password":"no"}`)), http.StatusUnauthorized, "invalid_credentials"},
	} {
		rec := doReq(t, h, tc.req)
		if rec.Code != tc.status {
			t.Errorf("%s: status = %d, want %d", tc.name, rec.Code, tc.status)
		}
		if code, _ := decodeError(t, rec); code != tc.code {
			t.Errorf("%s: code = %q, want %q", tc.name, code, tc.code)
		}
	}
}

func TestRequestLogOmitsSecrets(t *testing.T) {
	var logs strings.Builder
	h := NewRouter(Options{
		Logger: slog.New(slog.NewJSONHandler(&logs, nil)),
		Static: fstest.MapFS{"index.html": {Data: []byte(indexHTML)}},
		Auth:   auth.New(auth.Options{Username: "admin", Password: "pw-secret", SecureCookie: true}),
	})
	c := loginWith(t, h, "pw-secret")
	r := authed(t, http.MethodGet, "/api/auth/me?token=query-secret", c)
	r.Header.Set("Authorization", "Bearer header-secret")
	doReq(t, h, r)

	out := logs.String()
	for _, secret := range []string{"pw-secret", c.Value, "query-secret", "header-secret"} {
		if strings.Contains(out, secret) {
			t.Errorf("log contains %q:\n%s", secret, out)
		}
	}
	if !strings.Contains(out, `"path":"/api/auth/me"`) || !strings.Contains(out, `"status":200`) {
		t.Errorf("request not logged:\n%s", out)
	}
}

func TestHealth(t *testing.T) {
	rec := do(t, newTestRouter(), http.MethodGet, "/api/health")

	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", rec.Code)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/json" {
		t.Fatalf("content-type = %q", ct)
	}
	var body map[string]string
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("decode body: %v", err)
	}
	if body["status"] != "ok" || len(body) != 1 {
		t.Fatalf("body = %v, want {status: ok}", body)
	}
}

func TestHealthRejectsOtherMethods(t *testing.T) {
	rec := do(t, newTestRouter(), http.MethodPost, "/api/health")
	if rec.Code == http.StatusOK {
		t.Fatalf("POST /api/health returned 200")
	}
}

func TestUnknownAPIPathIsJSON404(t *testing.T) {
	h := newTestRouter()
	if rec := do(t, h, http.MethodGet, "/api/nope"); rec.Code != http.StatusUnauthorized {
		t.Fatalf("unauthenticated: status = %d, want 401", rec.Code)
	}
	rec := doReq(t, h, authed(t, http.MethodGet, "/api/nope", loginCookie(t, h)))
	if rec.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404", rec.Code)
	}
	if code, _ := decodeError(t, rec); code != "not_found" {
		t.Fatalf("code = %q, want not_found", code)
	}
	if strings.Contains(rec.Body.String(), indexHTML) {
		t.Fatal("API 404 must not fall back to index.html")
	}
}

func TestStaticFiles(t *testing.T) {
	h := newTestRouter()
	tests := []struct {
		path string
		want string
	}{
		{"/", indexHTML},
		{"/main.dart.js", "console.log('hi')"},
		{"/assets/a.json", `{"a":1}`},
		// SPA fallback for client-side routes and missing files.
		{"/login", indexHTML},
		{"/containers/abc/terminal", indexHTML},
		{"/assets", indexHTML},
		{"/nested/index.html", indexHTML},
	}
	for _, tt := range tests {
		t.Run(tt.path, func(t *testing.T) {
			rec := do(t, h, http.MethodGet, tt.path)
			if rec.Code != http.StatusOK {
				t.Fatalf("status = %d, want 200", rec.Code)
			}
			if got := rec.Body.String(); got != tt.want {
				t.Fatalf("body = %q, want %q", got, tt.want)
			}
		})
	}
}

func TestRedirects(t *testing.T) {
	h := newTestRouter()
	for path, want := range map[string]string{
		"/index.html":       "./",
		"/a/../../etc/pass": "/etc/pass",
	} {
		rec := do(t, h, http.MethodGet, path)
		if rec.Code < 300 || rec.Code > 399 {
			t.Fatalf("%s: status = %d, want redirect", path, rec.Code)
		}
		if loc := rec.Header().Get("Location"); loc != want {
			t.Fatalf("%s: location = %q, want %q", path, loc, want)
		}
	}
}

func TestStaticRejectsWrites(t *testing.T) {
	rec := do(t, newTestRouter(), http.MethodPost, "/login")
	if rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("status = %d, want 405", rec.Code)
	}
}

func TestAPIRequiresSession(t *testing.T) {
	h := newTestRouter()
	for _, tc := range []struct{ method, path string }{
		{http.MethodGet, "/api/auth/me"},
		{http.MethodPost, "/api/auth/logout"},
		{http.MethodGet, "/api/containers"},
		{http.MethodPost, "/api/containers"},
		{http.MethodGet, "/api/auth/login/extra"},
		{http.MethodPost, "/api/health"},
	} {
		if rec := do(t, h, tc.method, tc.path); rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s: status = %d, want 401", tc.method, tc.path, rec.Code)
		}
	}
	// Public routes.
	if rec := do(t, h, http.MethodGet, "/api/health"); rec.Code != http.StatusOK {
		t.Errorf("health: status = %d", rec.Code)
	}
	if rec := do(t, h, http.MethodGet, "/api/auth/login"); rec.Code != http.StatusMethodNotAllowed {
		t.Errorf("GET login: status = %d, want 405", rec.Code)
	}
	// Path tricks are cleaned by the mux (redirect) rather than served.
	for _, p := range []string{"/api/health/../containers", "/api/./auth/me"} {
		if rec := do(t, h, http.MethodGet, p); rec.Code < 300 || rec.Code > 399 {
			t.Errorf("%s: status = %d, want redirect", p, rec.Code)
		}
	}
}

func TestLoginMeLogoutFlow(t *testing.T) {
	h := newTestRouter()
	c := loginCookie(t, h)

	rec := doReq(t, h, authed(t, http.MethodGet, "/api/auth/me", c))
	if rec.Code != http.StatusOK || strings.TrimSpace(rec.Body.String()) != `{"username":"admin"}` {
		t.Fatalf("me: %d %s", rec.Code, rec.Body)
	}

	if rec := doReq(t, h, authed(t, http.MethodPost, "/api/auth/logout", c)); rec.Code != http.StatusNoContent {
		t.Fatalf("logout: status = %d", rec.Code)
	}

	if rec := doReq(t, h, authed(t, http.MethodGet, "/api/auth/me", c)); rec.Code != http.StatusUnauthorized {
		t.Fatalf("me after logout: status = %d, want 401", rec.Code)
	}
}

func TestDevCORS(t *testing.T) {
	h := newTestRouterWith(devOrigin)

	preflight := httptest.NewRequestWithContext(t.Context(), http.MethodOptions, "/api/auth/me", nil)
	preflight.Header.Set("Origin", devOrigin)
	preflight.Header.Set("Access-Control-Request-Method", http.MethodGet)
	rec := doReq(t, h, preflight)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("preflight: status = %d", rec.Code)
	}
	if rec.Header().Get("Access-Control-Allow-Origin") != devOrigin ||
		rec.Header().Get("Access-Control-Allow-Credentials") != "true" ||
		rec.Header().Get("Access-Control-Allow-Methods") == "" {
		t.Fatalf("preflight headers: %v", rec.Header())
	}

	r := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/health", nil)
	r.Header.Set("Origin", devOrigin)
	rec = doReq(t, h, r)
	if rec.Code != http.StatusOK || rec.Header().Get("Access-Control-Allow-Origin") != devOrigin {
		t.Fatalf("simple request: %d %v", rec.Code, rec.Header())
	}

	r = httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/health", nil)
	r.Header.Set("Origin", "https://evil.example")
	rec = doReq(t, h, r)
	if rec.Header().Get("Access-Control-Allow-Origin") != "" {
		t.Fatal("CORS headers sent to a foreign origin")
	}
}

func TestNoCORSByDefault(t *testing.T) {
	r := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/api/health", nil)
	r.Header.Set("Origin", devOrigin)
	rec := doReq(t, newTestRouter(), r)
	if rec.Header().Get("Access-Control-Allow-Origin") != "" {
		t.Fatal("CORS headers sent without dev mode")
	}
}
