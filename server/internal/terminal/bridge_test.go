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
	h := &harness{srv: New(opts), shell: newFakeShell(), served: make(chan struct{})}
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

	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	ws, _, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(hs.URL, "http"), nil)
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	t.Cleanup(func() { ws.CloseNow() })
	h.ws = ws
	return h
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
	go h.shell.out.Write([]byte("hello\r\n"))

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
	hs := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ws, err := websocket.Accept(w, r, nil)
		if err != nil {
			return
		}
		srv.Serve(r.Context(), ws, shell)
	}))
	defer hs.Close()
	ws, _, err := websocket.Dial(ctx(t), "ws"+strings.TrimPrefix(hs.URL, "http"), nil)
	if err != nil {
		t.Fatal(err)
	}
	defer ws.CloseNow()
	if got := readUntilClose(t, ws); got != websocket.StatusGoingAway {
		t.Fatalf("close status = %v", got)
	}
	shell.waitClosed(t)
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
