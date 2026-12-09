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
)

const indexHTML = "<html>termote</html>"

func newTestRouter() http.Handler {
	static := fstest.MapFS{
		"index.html":    {Data: []byte(indexHTML)},
		"main.dart.js":  {Data: []byte("console.log('hi')")},
		"assets/a.json": {Data: []byte(`{"a":1}`)},
	}
	return NewRouter(slog.New(slog.NewTextHandler(io.Discard, nil)), static)
}

func do(t *testing.T, h http.Handler, method, target string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), method, target, nil))
	return rec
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
	rec := do(t, newTestRouter(), http.MethodGet, "/api/nope")
	if rec.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404", rec.Code)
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
