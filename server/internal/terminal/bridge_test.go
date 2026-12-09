package terminal

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"
)

// fakeShell is a Shell whose output is written by the test through out and
// whose input and resizes are recorded on channels.
type fakeShell struct {
	outR *io.PipeReader
	out  *io.PipeWriter

	input   chan []byte
	resizes chan Size

	exitCode int
	exitErr  error

	// blockWrites, when set, makes Write block until the shell is closed,
	// like a shell that does not read its input.
	blockWrites bool
	// releaseClose, when set, makes Close block until it is closed, like a
	// slow hangup.
	releaseClose chan struct{}

	closeOnce sync.Once
	closed    chan struct{}
}

func newFakeShell() *fakeShell {
	r, w := io.Pipe()
	return &fakeShell{
		outR:    r,
		out:     w,
		input:   make(chan []byte, 16),
		resizes: make(chan Size, 16),
		closed:  make(chan struct{}),
	}
}

func (f *fakeShell) Read(p []byte) (int, error) { return f.outR.Read(p) }

func (f *fakeShell) Write(p []byte) (int, error) {
	select {
	case <-f.closed:
		return 0, errors.New("closed")
	default:
	}
	if f.blockWrites {
		<-f.closed
		return 0, errors.New("closed")
	}
	f.input <- append([]byte(nil), p...)
	return len(p), nil
}

func (f *fakeShell) Resize(_ context.Context, size Size) error {
	f.resizes <- size
	return nil
}

func (f *fakeShell) ExitCode(context.Context) (int, error) { return f.exitCode, f.exitErr }

func (f *fakeShell) Close() error {
	f.closeOnce.Do(func() {
		if f.releaseClose != nil {
			<-f.releaseClose
		}
		close(f.closed)
		f.outR.CloseWithError(errors.New("shell closed"))
	})
	return nil
}

// exit simulates the shell exiting: its output reaches EOF.
func (f *fakeShell) exit() { f.out.Close() }

func (f *fakeShell) waitClosed(t *testing.T) {
	t.Helper()
	select {
	case <-f.closed:
	case <-time.After(5 * time.Second):
		t.Fatal("shell was not closed")
	}
}

type harness struct {
	srv    *Server
	shell  *fakeShell
	ws     *websocket.Conn
	served chan struct{}
}

// start runs a Server behind an httptest server and dials it.
func start(t *testing.T, opts Options) *harness {
	t.Helper()
	return startWith(t, New(opts), newFakeShell())
}

func startWith(t *testing.T, srv *Server, shell *fakeShell) *harness {
	t.Helper()
	h := &harness{srv: srv, shell: shell, served: make(chan struct{})}
	hs := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ws, err := websocket.Accept(w, r, nil)
		if err != nil {
			t.Errorf("accept: %v", err)
			return
		}
		h.srv.Serve(r.Context(), ws, h.shell)
		close(h.served)
	}))
	t.Cleanup(hs.Close)

	h.ws = dial(t, hs.URL)
	return h
}

// dial opens a WebSocket to the httptest server at url.
func dial(t *testing.T, url string) *websocket.Conn {
	t.Helper()
	ws, resp, err := websocket.Dial(ctx(t), "ws"+strings.TrimPrefix(url, "http"), nil)
	if resp != nil && resp.Body != nil {
		resp.Body.Close()
	}
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	t.Cleanup(func() { _ = ws.CloseNow() })
	return ws
}

func (h *harness) waitServed(t *testing.T) {
	t.Helper()
	select {
	case <-h.served:
	case <-time.After(5 * time.Second):
		t.Fatal("Serve did not return")
	}
}

func ctx(t *testing.T) context.Context {
	c, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	t.Cleanup(cancel)
	return c
}

func readUntilClose(t *testing.T, ws *websocket.Conn) websocket.StatusCode {
	t.Helper()
	for {
		_, _, err := ws.Read(ctx(t))
		if err != nil {
			return websocket.CloseStatus(err)
		}
	}
}

func TestOutputIsSentAsBinary(t *testing.T) {
	h := start(t, Options{})
	go func() { _, _ = h.shell.out.Write([]byte("hello\r\n")) }()

	typ, data, err := h.ws.Read(ctx(t))
	if err != nil {
		t.Fatal(err)
	}
	if typ != websocket.MessageBinary || string(data) != "hello\r\n" {
		t.Fatalf("got %v %q", typ, data)
	}
}

func TestBinaryInputGoesToShell(t *testing.T) {
	h := start(t, Options{})
	if err := h.ws.Write(ctx(t), websocket.MessageBinary, []byte("ls\r")); err != nil {
		t.Fatal(err)
	}
	select {
	case got := <-h.shell.input:
		if string(got) != "ls\r" {
			t.Fatalf("shell got %q", got)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("no input reached the shell")
	}
}

func TestResizeControlMessage(t *testing.T) {
	h := start(t, Options{})
	// Unknown types are ignored without closing the session.
	for _, msg := range []string{`{"type":"future"}`, `{"type":"resize","cols":120,"rows":40}`} {
		if err := h.ws.Write(ctx(t), websocket.MessageText, []byte(msg)); err != nil {
			t.Fatal(err)
		}
	}
	select {
	case got := <-h.shell.resizes:
		if got != (Size{Cols: 120, Rows: 40}) {
			t.Fatalf("resize = %+v", got)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("no resize")
	}
}

func TestInvalidControlMessagesClose(t *testing.T) {
	for _, msg := range []string{
		`not json`,
		`{"type":"resize","cols":0,"rows":40}`,
		`{"type":"resize","cols":80,"rows":-1}`,
		`{"type":"resize","cols":80,"rows":100000}`,
	} {
		t.Run(msg, func(t *testing.T) {
			h := start(t, Options{})
			if err := h.ws.Write(ctx(t), websocket.MessageText, []byte(msg)); err != nil {
				t.Fatal(err)
			}
			if got := readUntilClose(t, h.ws); got != websocket.StatusInvalidFramePayloadData {
				t.Fatalf("close status = %v", got)
			}
			h.shell.waitClosed(t)
			h.waitServed(t)
		})
	}
}

func TestShellExitSendsExitCodeAndCloses(t *testing.T) {
	h := start(t, Options{})
	h.shell.exitCode = 3
	h.shell.exit()

	typ, data, err := h.ws.Read(ctx(t))
	if err != nil {
		t.Fatal(err)
	}
	if typ != websocket.MessageText {
		t.Fatalf("type = %v", typ)
	}
	var msg struct {
		Type string `json:"type"`
		Code *int   `json:"code"`
	}
	if err := json.Unmarshal(data, &msg); err != nil {
		t.Fatal(err)
	}
	if msg.Type != "exit" || msg.Code == nil || *msg.Code != 3 {
		t.Fatalf("exit message = %s", data)
	}
	if got := readUntilClose(t, h.ws); got != websocket.StatusNormalClosure {
		t.Fatalf("close status = %v", got)
	}
	h.shell.waitClosed(t)
	h.waitServed(t)
}

func TestShellExitWithUnknownCode(t *testing.T) {
	h := start(t, Options{})
	h.shell.exitErr = errors.New("inspect failed")
	h.shell.exit()

	_, data, err := h.ws.Read(ctx(t))
	if err != nil {
		t.Fatal(err)
	}
	if string(data) != `{"type":"exit"}` {
		t.Fatalf("exit message = %s", data)
	}
	if got := readUntilClose(t, h.ws); got != websocket.StatusNormalClosure {
		t.Fatalf("close status = %v", got)
	}
}

func TestStreamFailureClosesWithInternalError(t *testing.T) {
	h := start(t, Options{})
	h.shell.out.CloseWithError(errors.New("docker stream broke"))
	if got := readUntilClose(t, h.ws); got != websocket.StatusInternalError {
		t.Fatalf("close status = %v", got)
	}
	h.shell.waitClosed(t)
}

func TestClientCloseEndsShell(t *testing.T) {
	h := start(t, Options{})
	if err := h.ws.Close(websocket.StatusNormalClosure, "bye"); err != nil {
		t.Fatal(err)
	}
	h.shell.waitClosed(t)
	h.waitServed(t)
}

func TestCloseAllSendsGoingAway(t *testing.T) {
	h := start(t, Options{})
	// Make sure the session is registered before closing.
	if err := h.ws.Write(ctx(t), websocket.MessageBinary, []byte("x")); err != nil {
		t.Fatal(err)
	}
	<-h.shell.input

	h.srv.CloseAll()
	if got := readUntilClose(t, h.ws); got != websocket.StatusGoingAway {
		t.Fatalf("close status = %v", got)
	}
	if err := h.srv.Wait(ctx(t)); err != nil {
		t.Fatalf("Wait: %v", err)
	}
	h.shell.waitClosed(t)
}

func TestServeAfterCloseAllRefuses(t *testing.T) {
	srv := New(Options{})
	srv.CloseAll()
	shell := newFakeShell()
	shell.releaseClose = make(chan struct{})
	h := startWith(t, srv, shell)
	if got := readUntilClose(t, h.ws); got != websocket.StatusGoingAway {
		t.Fatalf("close status = %v", got)
	}

	// Wait covers the refused session's shell hangup.
	short, cancel := context.WithTimeout(t.Context(), 100*time.Millisecond)
	defer cancel()
	if err := srv.Wait(short); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("Wait returned %v while the hangup is in progress", err)
	}
	close(shell.releaseClose)
	if err := srv.Wait(ctx(t)); err != nil {
		t.Fatalf("Wait: %v", err)
	}
	shell.waitClosed(t)
}

func TestCloseShellIsWaitedFor(t *testing.T) {
	srv := New(Options{})
	shell := newFakeShell()
	shell.releaseClose = make(chan struct{})
	done := make(chan struct{})
	go func() { srv.CloseShell(shell); close(done) }()

	// Wait for CloseShell to be in progress.
	deadline := time.Now().Add(5 * time.Second)
	for {
		srv.mu.Lock()
		active := srv.active
		srv.mu.Unlock()
		if active == 1 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("CloseShell not tracked")
		}
		time.Sleep(time.Millisecond)
	}
	short, cancel := context.WithTimeout(t.Context(), 50*time.Millisecond)
	defer cancel()
	if err := srv.Wait(short); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("Wait returned %v while CloseShell is in progress", err)
	}
	close(shell.releaseClose)
	<-done
	if err := srv.Wait(ctx(t)); err != nil {
		t.Fatalf("Wait: %v", err)
	}
}

func TestStalledShellDoesNotStopPongs(t *testing.T) {
	shell := newFakeShell()
	shell.blockWrites = true
	h := startWith(t, New(Options{PingInterval: 10 * time.Millisecond, PingTimeout: 100 * time.Millisecond}), shell)
	if err := h.ws.Write(ctx(t), websocket.MessageBinary, []byte("pasted text")); err != nil {
		t.Fatal(err)
	}
	readCtx := h.ws.CloseRead(t.Context())
	time.Sleep(300 * time.Millisecond)
	select {
	case <-h.shell.closed:
		t.Fatal("session dropped while the shell was not reading input")
	case <-readCtx.Done():
		t.Fatal("connection closed")
	default:
	}
}

func TestInputBacklogLimit(t *testing.T) {
	shell := newFakeShell()
	shell.blockWrites = true
	h := startWith(t, New(Options{}), shell)

	// Write until the server gives up; the close frame ends the writes.
	go func() {
		chunk := make([]byte, maxMessage)
		for range maxInputBacklog/maxMessage + 2 {
			if err := h.ws.Write(t.Context(), websocket.MessageBinary, chunk); err != nil {
				return
			}
		}
	}()
	if got := readUntilClose(t, h.ws); got != websocket.StatusPolicyViolation {
		t.Fatalf("close status = %v", got)
	}
	h.shell.waitClosed(t)
	h.waitServed(t)
}

func TestKeepAliveKeepsResponsiveClient(t *testing.T) {
	h := start(t, Options{PingInterval: 10 * time.Millisecond, PingTimeout: time.Second})
	// coder/websocket answers pings while a read is in progress.
	readCtx := h.ws.CloseRead(t.Context())
	time.Sleep(150 * time.Millisecond)
	select {
	case <-h.shell.closed:
		t.Fatal("session dropped although the client answers pings")
	case <-readCtx.Done():
		t.Fatal("connection closed")
	default:
	}
}

func TestKeepAliveDropsUnresponsiveClient(t *testing.T) {
	// The client never reads, so it never answers pings.
	h := start(t, Options{PingInterval: 10 * time.Millisecond, PingTimeout: 50 * time.Millisecond})
	h.shell.waitClosed(t)
	h.waitServed(t)
}
