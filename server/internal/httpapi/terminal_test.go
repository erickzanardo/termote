package httpapi

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"testing/fstest"
	"time"

	"github.com/coder/websocket"

	"github.com/erickzanardo/termote/server/internal/auth"
	"github.com/erickzanardo/termote/server/internal/containers"
	"github.com/erickzanardo/termote/server/internal/terminal"
)

// echoShell echoes input back as output until closed.
type echoShell struct {
	r         *io.PipeReader
	w         *io.PipeWriter
	closeOnce sync.Once
	closed    chan struct{}
}

func newEchoShell() *echoShell {
	r, w := io.Pipe()
	return &echoShell{r: r, w: w, closed: make(chan struct{})}
}

func (s *echoShell) Read(p []byte) (int, error)                  { return s.r.Read(p) }
func (s *echoShell) Write(p []byte) (int, error)                 { return s.w.Write(p) }
func (s *echoShell) Resize(context.Context, terminal.Size) error { return nil }
func (s *echoShell) ExitCode(context.Context) (int, error)       { return 0, nil }
func (s *echoShell) Close() error {
	s.closeOnce.Do(func() {
		close(s.closed)
		s.w.CloseWithError(errors.New("closed"))
	})
	return nil
}

// fakeTerminals opens echo shells and serves them with a real terminal.Server.
type fakeTerminals struct {
	srv *terminal.Server

	mu      sync.Mutex
	openErr error
	gotID   string
	gotSize terminal.Size
	opened  []*echoShell
}

func (f *fakeTerminals) Open(_ context.Context, id string, size terminal.Size) (terminal.Shell, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.gotID, f.gotSize = id, size
	if f.openErr != nil {
		return nil, f.openErr
	}
	sh := newEchoShell()
	f.opened = append(f.opened, sh)
	return sh, nil
}

func (f *fakeTerminals) Serve(ctx context.Context, ws *websocket.Conn, sh terminal.Shell) {
	f.srv.Serve(ctx, ws, sh)
}

func (f *fakeTerminals) CloseShell(sh terminal.Shell) { f.srv.CloseShell(sh) }

func (f *fakeTerminals) openCount() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return len(f.opened)
}

func newTerminalRouter(svc ContainerService, terms *fakeTerminals) http.Handler {
	if terms.srv == nil {
		terms.srv = terminal.New(terminal.Options{})
	}
	return NewRouter(Options{
		Logger:     slog.New(slog.NewTextHandler(io.Discard, nil)),
		Static:     fstest.MapFS{"index.html": {Data: []byte(indexHTML)}},
		Auth:       auth.New(auth.Options{Username: "admin", Password: "pw", SecureCookie: true}),
		Containers: svc,
		Terminals:  terms,
	})
}

// upgradeReq is a WebSocket handshake request from the page's own origin
// (httptest requests use Host example.com).
func upgradeReq(t *testing.T, target string, c *http.Cookie) *http.Request {
	r := httptest.NewRequestWithContext(t.Context(), http.MethodGet, target, nil)
	if c != nil {
		r.AddCookie(&http.Cookie{Name: c.Name, Value: c.Value})
	}
	r.Header.Set("Origin", "http://example.com")
	r.Header.Set("Connection", "Upgrade")
	r.Header.Set("Upgrade", "websocket")
	r.Header.Set("Sec-WebSocket-Version", "13")
	r.Header.Set("Sec-WebSocket-Key", "dGhlIHNhbXBsZSBub25jZQ==")
	return r
}

func TestTerminalRejectionsHappenBeforeUpgrade(t *testing.T) {
	stopped := sample
	stopped.Status = containers.StatusStopped
	paused := sample
	paused.Status = "paused"

	for _, tc := range []struct {
		name   string
		svc    *fakeContainers
		terms  *fakeTerminals
		mutate func(*http.Request)
		target string
		noAuth bool
		want   int
		code   string
	}{
		{name: "no session", noAuth: true, want: http.StatusUnauthorized, code: "unauthorized"},
		{name: "foreign origin", mutate: func(r *http.Request) { r.Header.Set("Origin", "https://evil.example") }, want: http.StatusForbidden, code: "origin_not_allowed"},
		{name: "missing origin", mutate: func(r *http.Request) { r.Header.Del("Origin") }, want: http.StatusForbidden, code: "origin_not_allowed"},
		{name: "not an upgrade", mutate: func(r *http.Request) { r.Header.Del("Upgrade") }, want: http.StatusUpgradeRequired, code: "upgrade_required"},
		{name: "only cols", target: "/api/containers/abc/terminal?cols=80", want: http.StatusBadRequest, code: "invalid_request"},
		{name: "zero rows", target: "/api/containers/abc/terminal?cols=80&rows=0", want: http.StatusBadRequest, code: "invalid_request"},
		{name: "huge cols", target: "/api/containers/abc/terminal?cols=5000&rows=40", want: http.StatusBadRequest, code: "invalid_request"},
		{name: "not a number", target: "/api/containers/abc/terminal?cols=x&rows=40", want: http.StatusBadRequest, code: "invalid_request"},
		{name: "unknown container", svc: &fakeContainers{err: containers.ErrNotFound}, want: http.StatusNotFound, code: "container_not_found"},
		{name: "stopped container", svc: &fakeContainers{get: stopped}, want: http.StatusConflict, code: "container_not_running"},
		{name: "paused container", svc: &fakeContainers{get: paused}, want: http.StatusConflict, code: "container_not_running"},
		{name: "exec fails", terms: &fakeTerminals{openErr: errors.New("boom")}, want: http.StatusBadGateway, code: "shell_failed"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			svc, terms := tc.svc, tc.terms
			if svc == nil {
				svc = &fakeContainers{}
			}
			if terms == nil {
				terms = &fakeTerminals{}
			}
			h := newTerminalRouter(svc, terms)
			var c *http.Cookie
			if !tc.noAuth {
				c = loginCookie(t, h)
			}
			target := tc.target
			if target == "" {
				target = "/api/containers/abc/terminal"
			}
			r := upgradeReq(t, target, c)
			if tc.mutate != nil {
				tc.mutate(r)
			}
			rec := doReq(t, h, r)
			if rec.Code != tc.want {
				t.Fatalf("status = %d, want %d (body %s)", rec.Code, tc.want, rec.Body)
			}
			if code, _ := decodeError(t, rec); code != tc.code {
				t.Errorf("code = %q, want %q", code, tc.code)
			}
			if n := terms.openCount(); n != 0 {
				t.Errorf("opened %d shells", n)
			}
		})
	}
}

func TestTerminalSession(t *testing.T) {
	svc := &fakeContainers{}
	terms := &fakeTerminals{}
	h := newTerminalRouter(svc, terms)
	cookie := loginCookie(t, h)
	hs := httptest.NewServer(h)
	defer hs.Close()

	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	header := http.Header{}
	header.Set("Origin", hs.URL)
	header.Set("Cookie", cookie.Name+"="+cookie.Value)
	url := "ws" + strings.TrimPrefix(hs.URL, "http") + "/api/containers/dev/terminal?cols=120&rows=40"
	ws, resp, err := websocket.Dial(ctx, url, &websocket.DialOptions{HTTPHeader: header})
	if resp != nil && resp.Body != nil {
		resp.Body.Close()
	}
	if err != nil {
		t.Fatalf("dial: %v (response %v)", err, resp)
	}
	defer func() { _ = ws.CloseNow() }()

	if svc.gotID != "dev" {
		t.Errorf("looked up %q", svc.gotID)
	}
	terms.mu.Lock()
	gotID, gotSize := terms.gotID, terms.gotSize
	terms.mu.Unlock()
	// The shell is opened on the resolved container ID, not the path value.
	if gotID != sample.ID || gotSize != (terminal.Size{Cols: 120, Rows: 40}) {
		t.Errorf("Open(%q, %+v)", gotID, gotSize)
	}

	if err := ws.Write(ctx, websocket.MessageBinary, []byte("echo hi\r")); err != nil {
		t.Fatal(err)
	}
	typ, data, err := ws.Read(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if typ != websocket.MessageBinary || string(data) != "echo hi\r" {
		t.Fatalf("got %v %q", typ, data)
	}

	if err := ws.Close(websocket.StatusNormalClosure, ""); err != nil {
		t.Fatal(err)
	}
	select {
	case <-terms.opened[0].closed:
	case <-time.After(5 * time.Second):
		t.Fatal("shell not closed after the client left")
	}
}
