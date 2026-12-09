package terminal

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"sync"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"
)

// Protocol:
//
//   - Binary frames carry raw terminal I/O in both directions.
//   - Text frames carry JSON control messages. The client may send
//     {"type":"resize","cols":120,"rows":40}; unknown types are ignored.
//     When the shell exits the server sends {"type":"exit","code":N} ("code"
//     is omitted if it could not be read) and closes with StatusNormalClosure.
//
// Close codes sent by the server:
//
//   - 1000 (normal): the shell exited.
//   - 1001 (going away): the server is shutting down.
//   - 1007 (invalid payload): a malformed control message.
//   - 1008 (policy violation): too much input is waiting for the shell.
//   - 1011 (internal error): the stream to the shell failed.

// Defaults for Options.
const (
	DefaultPingInterval = 30 * time.Second
	DefaultPingTimeout  = 15 * time.Second
	DefaultWriteTimeout = 30 * time.Second
)

// maxMessage bounds client messages; large pastes arrive as one frame.
const maxMessage = 1 << 20

// Input waiting for the shell is bounded both in bytes and in messages.
// Past either limit the session is closed: the client keeps sending while
// the shell does not read.
const (
	maxInputBacklog  = 4 << 20
	maxInputMessages = 1024
)

// controlTimeout bounds Docker calls triggered by control messages.
const controlTimeout = 5 * time.Second

// Options configures a Server.
type Options struct {
	// Docker runs shells for Open; it may be nil if Open is not used.
	Docker Docker
	Logger *slog.Logger
	// PingInterval is how often idle sessions are pinged so proxies keep
	// them open; DefaultPingInterval when 0.
	PingInterval time.Duration
	// PingTimeout is how long to wait for a pong before dropping the
	// connection; DefaultPingTimeout when 0.
	PingTimeout time.Duration
	// WriteTimeout bounds each write to the client; DefaultWriteTimeout
	// when 0.
	WriteTimeout time.Duration
}

// Server runs terminal sessions and keeps track of them, so they can be
// closed on shutdown: http.Server.Shutdown neither closes nor waits for
// hijacked connections.
type Server struct {
	docker       Docker
	logger       *slog.Logger
	pingInterval time.Duration
	pingTimeout  time.Duration
	writeTimeout time.Duration

	mu       sync.Mutex
	closed   bool
	nextID   uint64
	sessions map[uint64]context.CancelCauseFunc
	// active counts sessions and shell closes still in progress; idle is
	// closed when it drops to zero while someone waits.
	active int
	idle   chan struct{}
}

// New returns a Server.
func New(opts Options) *Server {
	s := &Server{
		docker:       opts.Docker,
		logger:       opts.Logger,
		pingInterval: opts.PingInterval,
		pingTimeout:  opts.PingTimeout,
		writeTimeout: opts.WriteTimeout,
		sessions:     make(map[uint64]context.CancelCauseFunc),
	}
	if s.logger == nil {
		s.logger = slog.New(slog.DiscardHandler)
	}
	if s.pingInterval <= 0 {
		s.pingInterval = DefaultPingInterval
	}
	if s.pingTimeout <= 0 {
		s.pingTimeout = DefaultPingTimeout
	}
	if s.writeTimeout <= 0 {
		s.writeTimeout = DefaultWriteTimeout
	}
	return s
}

// Open starts a shell in the running container containerID. Wait counts the
// shell from now until it is closed, so a shell is covered even between the
// WebSocket hijack, after which http.Server.Shutdown no longer sees the
// request, and Serve.
func (s *Server) Open(ctx context.Context, containerID string, size Size) (Shell, error) {
	s.begin()
	sh, err := OpenShell(ctx, s.docker, containerID, size)
	if err != nil {
		s.end()
		return nil, err
	}
	return &trackedShell{Shell: sh, release: s.end}, nil
}

// trackedShell ends its Wait count once the shell is closed.
type trackedShell struct {
	Shell
	once    sync.Once
	release func()
}

func (t *trackedShell) Close() error {
	err := t.Shell.Close()
	t.once.Do(t.release)
	return err
}

// CloseShell closes a shell that will not be served, for instance because
// the WebSocket upgrade failed. Wait waits for it.
func (s *Server) CloseShell(sh Shell) {
	s.begin()
	defer s.end()
	s.closeShell(sh)
}

var (
	errShutdown    = errors.New("server shutting down")
	errPingTimeout = errors.New("keepalive ping failed")
)

// CloseAll asks every session to close with StatusGoingAway and makes Serve
// refuse new ones. It does not wait; see Wait.
func (s *Server) CloseAll() {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.closed = true
	for _, cancel := range s.sessions {
		cancel(errShutdown)
	}
}

// Wait blocks until every session has ended, including hanging up its
// shell, or ctx is done. Sessions refused after CloseAll are waited for too.
func (s *Server) Wait(ctx context.Context) error {
	s.mu.Lock()
	if s.active == 0 {
		s.mu.Unlock()
		return nil
	}
	if s.idle == nil {
		s.idle = make(chan struct{})
	}
	idle := s.idle
	s.mu.Unlock()
	select {
	case <-idle:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

// begin and end bracket work Wait must wait for. Unlike a WaitGroup, begin
// may race with Wait, which matters for sessions arriving during shutdown.
func (s *Server) begin() {
	s.mu.Lock()
	s.active++
	s.mu.Unlock()
}

func (s *Server) end() {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.active--
	if s.active == 0 && s.idle != nil {
		close(s.idle)
		s.idle = nil
	}
}

// register makes a session closable by CloseAll. It fails once CloseAll ran.
func (s *Server) register(cancel context.CancelCauseFunc) (uint64, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return 0, false
	}
	s.nextID++
	s.sessions[s.nextID] = cancel
	return s.nextID, true
}

func (s *Server) unregister(id uint64) {
	s.mu.Lock()
	delete(s.sessions, id)
	s.mu.Unlock()
}

func (s *Server) closeShell(sh Shell) {
	if err := sh.Close(); err != nil {
		s.logger.Warn("close shell", slog.Any("error", err))
	}
}

// protocolError is a client mistake that ends the session with code.
type protocolError struct {
	code   websocket.StatusCode
	reason string
}

func (e *protocolError) Error() string { return e.reason }

var errInputBacklog = &protocolError{websocket.StatusPolicyViolation, "too much pending input"}

// clientError is a failure to write to the client.
type clientError struct{ err error }

func (e *clientError) Error() string { return "write to client: " + e.err.Error() }
func (e *clientError) Unwrap() error { return e.err }

type controlMessage struct {
	Type string `json:"type"`
	Cols int    `json:"cols"`
	Rows int    `json:"rows"`
}

type exitMessage struct {
	Type string `json:"type"`
	Code *int   `json:"code,omitempty"`
}

// Serve pumps I/O between ws and sh until either side ends, then closes both.
// It takes ownership of ws and sh.
func (s *Server) Serve(ctx context.Context, ws *websocket.Conn, sh Shell) {
	s.begin()
	defer s.end()
	// Runs before end, so Wait also covers the hangup.
	defer s.closeShell(sh)

	ctx, cancel := context.WithCancelCause(ctx)
	defer cancel(nil)
	id, ok := s.register(cancel)
	if !ok {
		_ = ws.Close(websocket.StatusGoingAway, errShutdown.Error())
		return
	}
	defer s.unregister(id)

	// Reads and writes use a context that is never canceled: coder/websocket
	// drops the connection when an I/O context ends, which would preempt the
	// close handshake below. They end when ws or sh is closed.
	ioCtx := context.WithoutCancel(ctx)
	ws.SetReadLimit(maxMessage)

	// Shell input is written by its own goroutine so that a shell that is
	// not reading cannot stall ws.Read, which also handles pongs.
	input := make(chan []byte, maxInputMessages)
	var pending atomic.Int64

	var pumps sync.WaitGroup
	pumps.Add(3)
	outDone := make(chan error, 1)
	inDone := make(chan error, 1)
	go func() { defer pumps.Done(); outDone <- s.pumpOutput(ioCtx, ws, sh) }()
	go func() { defer pumps.Done(); inDone <- s.pumpInput(ioCtx, ws, sh, input, &pending) }()
	go func() { defer pumps.Done(); s.writeInput(sh, input, &pending) }()
	go s.keepAlive(ctx, ioCtx, ws, cancel)

	select {
	case err := <-outDone:
		var ce *clientError
		switch {
		case err == nil:
			s.sendExit(ioCtx, ws, sh)
			_ = ws.Close(websocket.StatusNormalClosure, "shell exited")
		case errors.As(err, &ce):
			s.logger.Debug("terminal client write failed", slog.Any("error", err))
			_ = ws.CloseNow()
		default:
			s.logger.Error("terminal stream failed", slog.Any("error", err))
			_ = ws.Close(websocket.StatusInternalError, "terminal stream failed")
		}
	case err := <-inDone:
		var pe *protocolError
		if errors.As(err, &pe) {
			_ = ws.Close(pe.code, pe.reason)
		} else {
			// The client closed the connection or it broke.
			_ = ws.CloseNow()
		}
	case <-ctx.Done():
		if errors.Is(context.Cause(ctx), errShutdown) {
			_ = ws.Close(websocket.StatusGoingAway, errShutdown.Error())
		} else {
			_ = ws.CloseNow()
		}
	}
	cancel(nil)
	s.closeShell(sh)
	_ = ws.CloseNow()
	pumps.Wait()
}

func (s *Server) sendExit(ctx context.Context, ws *websocket.Conn, sh Shell) {
	msg := exitMessage{Type: "exit"}
	if code, err := sh.ExitCode(ctx); err != nil {
		s.logger.Warn("read shell exit code", slog.Any("error", err))
	} else {
		msg.Code = &code
	}
	data, _ := json.Marshal(msg)
	wctx, cancel := context.WithTimeout(ctx, s.writeTimeout)
	defer cancel()
	_ = ws.Write(wctx, websocket.MessageText, data)
}

// pumpOutput copies shell output to the client. It returns nil when the shell
// exits.
func (s *Server) pumpOutput(ctx context.Context, ws *websocket.Conn, sh Shell) error {
	buf := make([]byte, 32<<10)
	for {
		n, err := sh.Read(buf)
		if n > 0 {
			wctx, cancel := context.WithTimeout(ctx, s.writeTimeout)
			werr := ws.Write(wctx, websocket.MessageBinary, buf[:n])
			cancel()
			if werr != nil {
				return &clientError{werr}
			}
		}
		if errors.Is(err, io.EOF) {
			return nil
		}
		if err != nil {
			return err
		}
	}
}

// pumpInput reads client messages: input is queued for writeInput and
// control messages are handled in place. It returns when the client
// connection ends or on a protocol error, and closes input.
func (s *Server) pumpInput(ctx context.Context, ws *websocket.Conn, sh Shell, input chan<- []byte, pending *atomic.Int64) error {
	defer close(input)
	for {
		typ, data, err := ws.Read(ctx)
		if err != nil {
			return err
		}
		switch typ {
		case websocket.MessageBinary:
			if pending.Add(int64(len(data))) > maxInputBacklog {
				return errInputBacklog
			}
			select {
			case input <- data:
			default:
				return errInputBacklog
			}
		case websocket.MessageText:
			if err := s.control(ctx, sh, data); err != nil {
				return err
			}
		}
	}
}

// writeInput writes queued input to the shell until input is closed.
func (s *Server) writeInput(sh Shell, input <-chan []byte, pending *atomic.Int64) {
	shellGone := false
	for data := range input {
		if !shellGone {
			if _, err := sh.Write(data); err != nil {
				// The shell is most likely exiting; its output reaching
				// EOF ends the session. Drop input meanwhile.
				s.logger.Debug("write to shell", slog.Any("error", err))
				shellGone = true
			}
		}
		pending.Add(-int64(len(data)))
	}
}

func (s *Server) control(ctx context.Context, sh Shell, data []byte) error {
	var msg controlMessage
	if err := json.Unmarshal(data, &msg); err != nil {
		return &protocolError{websocket.StatusInvalidFramePayloadData, "invalid control message"}
	}
	if msg.Type != "resize" {
		return nil
	}
	if msg.Cols < 1 || msg.Rows < 1 {
		return &protocolError{websocket.StatusInvalidFramePayloadData, "invalid terminal size"}
	}
	size := Size{Cols: uint(msg.Cols), Rows: uint(msg.Rows)}
	if !size.Valid() {
		return &protocolError{websocket.StatusInvalidFramePayloadData, "invalid terminal size"}
	}
	rctx, cancel := context.WithTimeout(ctx, controlTimeout)
	defer cancel()
	if err := sh.Resize(rctx, size); err != nil {
		// Usually a race with the shell exiting; not worth ending the
		// session for.
		s.logger.Warn("resize terminal", slog.Any("error", err))
	}
	return nil
}

// keepAlive pings the client until ctx ends, canceling the session with
// errPingTimeout when a pong does not arrive in time.
func (s *Server) keepAlive(ctx, ioCtx context.Context, ws *websocket.Conn, cancel context.CancelCauseFunc) {
	t := time.NewTicker(s.pingInterval)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		}
		pctx, pcancel := context.WithTimeout(ioCtx, s.pingTimeout)
		err := ws.Ping(pctx)
		pcancel()
		if err != nil {
			s.logger.Debug("terminal keepalive failed", slog.Any("error", err))
			cancel(errPingTimeout)
			return
		}
	}
}
