package httpapi

import (
	"bufio"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/erickzanardo/termote/server/internal/auth"
)

const testBodyTimeout = 200 * time.Millisecond

func newDeadlineServer(t *testing.T) *httptest.Server {
	t.Helper()
	srv := httptest.NewServer(NewRouter(Options{
		Logger:          slog.New(slog.NewTextHandler(io.Discard, nil)),
		Static:          fstest.MapFS{"index.html": {Data: []byte(indexHTML)}},
		Auth:            auth.New(auth.Options{Username: "admin", Password: "pw"}),
		BodyReadTimeout: testBodyTimeout,
	}))
	t.Cleanup(srv.Close)
	return srv
}

// stalledRequest promises a 100-byte body, sends only a prefix and returns the
// status code of the response, failing if none arrives promptly.
func stalledRequest(t *testing.T, srv *httptest.Server, method, path string) int {
	t.Helper()
	var d net.Dialer
	conn, err := d.DialContext(t.Context(), "tcp", srv.Listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	_, _ = fmt.Fprintf(conn, "%s %s HTTP/1.1\r\nHost: x\r\nContent-Type: application/json\r\n"+
		"Content-Length: 100\r\n\r\n{\"username\":", method, path)
	_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))

	start := time.Now()
	resp, err := http.ReadResponse(bufio.NewReader(conn), nil)
	if err != nil {
		t.Fatalf("%s %s: no response to a stalled body: %v", method, path, err)
	}
	defer resp.Body.Close()
	if elapsed := time.Since(start); elapsed > 3*time.Second {
		t.Fatalf("%s %s: took %v", method, path, elapsed)
	}
	return resp.StatusCode
}

func post(t *testing.T, srv *httptest.Server, path, body string) (*http.Response, error) {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, srv.URL+path, strings.NewReader(body))
	if err != nil {
		return nil, err
	}
	return srv.Client().Do(req)
}

func TestStalledBodiesAreBounded(t *testing.T) {
	srv := newDeadlineServer(t)
	for _, tc := range []struct {
		method, path string
		want         int
	}{
		{http.MethodPost, "/api/auth/login", http.StatusBadRequest},
		{http.MethodPut, "/api/auth/login", http.StatusMethodNotAllowed},
		{http.MethodPost, "/api/containers", http.StatusUnauthorized},
		{http.MethodPost, "/api/auth/logout", http.StatusUnauthorized},
		{http.MethodPost, "/login", http.StatusMethodNotAllowed},
	} {
		if got := stalledRequest(t, srv, tc.method, tc.path); got != tc.want {
			t.Errorf("%s %s: status = %d, want %d", tc.method, tc.path, got, tc.want)
		}
	}
}

func TestStalledBodyWhileRateLimited(t *testing.T) {
	srv := newDeadlineServer(t)
	for range 5 {
		resp, err := post(t, srv, "/api/auth/login", `{"username":"admin","password":"wrong"}`)
		if err != nil {
			t.Fatal(err)
		}
		_ = resp.Body.Close()
	}
	if got := stalledRequest(t, srv, http.MethodPost, "/api/auth/login"); got != http.StatusTooManyRequests {
		t.Fatalf("status = %d, want 429", got)
	}
}

// Once the body is fully read, the deadline must no longer apply: otherwise
// the server's background read fails at the deadline and cancels the request
// context of a slow handler (e.g. pulling an image). net/http clears it when
// the body hits EOF; this guards against relying on that silently breaking.
func TestDeadlineClearedAfterBody(t *testing.T) {
	h := boundBodyReads(testBodyTimeout, slog.New(slog.DiscardHandler), http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if _, err := io.ReadAll(r.Body); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		select {
		case <-r.Context().Done():
			http.Error(w, "context canceled", http.StatusInternalServerError)
		case <-time.After(3 * testBodyTimeout):
			_, _ = io.WriteString(w, "ok")
		}
	}))
	srv := httptest.NewServer(h)
	defer srv.Close()

	for range 2 { // second request reuses the keep-alive connection
		resp, err := post(t, srv, "/", "hello")
		if err != nil {
			t.Fatal(err)
		}
		body, _ := io.ReadAll(resp.Body)
		_ = resp.Body.Close()
		if resp.StatusCode != http.StatusOK || string(body) != "ok" {
			t.Fatalf("status = %d, body %q", resp.StatusCode, body)
		}
	}
}
