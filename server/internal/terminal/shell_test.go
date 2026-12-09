package terminal

import (
	"bufio"
	"context"
	"errors"
	"io"
	"net"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/moby/moby/api/types/container"
	"github.com/moby/moby/client"
)

// fakeDocker records exec calls. ExecAttach returns one end of a net.Pipe;
// the test plays the shell on the other end (peer).
type fakeDocker struct {
	mu        sync.Mutex
	creates   []client.ExecCreateOptions
	createIDs []string
	attach    *client.ExecAttachOptions
	starts    map[string]client.ExecStartOptions
	resizes   []client.ExecResizeOptions
	inspects  int

	containerEnv []string
	inspectedIDs []string
	containerErr error

	createErr error
	attachErr error
	// inspect answers ExecInspect calls in order; the last one repeats.
	inspect    []client.ExecInspectResult
	inspectErr error

	peer net.Conn
}

func (d *fakeDocker) ContainerInspect(_ context.Context, containerID string, _ client.ContainerInspectOptions) (client.ContainerInspectResult, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.inspectedIDs = append(d.inspectedIDs, containerID)
	if d.containerErr != nil {
		return client.ContainerInspectResult{}, d.containerErr
	}
	var res client.ContainerInspectResult
	res.Container.Config = &container.Config{Env: d.containerEnv}
	return res, nil
}

func (d *fakeDocker) ExecCreate(_ context.Context, containerID string, opts client.ExecCreateOptions) (client.ExecCreateResult, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.createErr != nil {
		return client.ExecCreateResult{}, d.createErr
	}
	d.creates = append(d.creates, opts)
	id := "exec-" + string(rune('0'+len(d.creates)))
	d.createIDs = append(d.createIDs, containerID)
	return client.ExecCreateResult{ID: id}, nil
}

func (d *fakeDocker) ExecAttach(_ context.Context, _ string, opts client.ExecAttachOptions) (client.ExecAttachResult, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.attach = &opts
	if d.attachErr != nil {
		return client.ExecAttachResult{}, d.attachErr
	}
	ours, peer := net.Pipe()
	d.peer = peer
	return client.ExecAttachResult{HijackedResponse: client.NewHijackedResponse(ours, "application/vnd.docker.raw-stream")}, nil
}

func (d *fakeDocker) ExecStart(_ context.Context, execID string, opts client.ExecStartOptions) (client.ExecStartResult, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.starts == nil {
		d.starts = map[string]client.ExecStartOptions{}
	}
	d.starts[execID] = opts
	return client.ExecStartResult{}, nil
}

func (d *fakeDocker) ExecResize(_ context.Context, _ string, opts client.ExecResizeOptions) (client.ExecResizeResult, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.resizes = append(d.resizes, opts)
	return client.ExecResizeResult{}, nil
}

func (d *fakeDocker) ExecInspect(_ context.Context, execID string, _ client.ExecInspectOptions) (client.ExecInspectResult, error) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.inspectErr != nil {
		return client.ExecInspectResult{}, d.inspectErr
	}
	i := min(d.inspects, len(d.inspect)-1)
	d.inspects++
	res := d.inspect[i]
	res.ID = execID
	return res, nil
}

func (d *fakeDocker) peerConn(t *testing.T) net.Conn {
	t.Helper()
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		d.mu.Lock()
		p := d.peer
		d.mu.Unlock()
		if p != nil {
			t.Cleanup(func() { p.Close() })
			return p
		}
		time.Sleep(time.Millisecond)
	}
	t.Fatal("ExecAttach was not called")
	return nil
}

var (
	running = client.ExecInspectResult{Running: true}
	exited3 = client.ExecInspectResult{ExitCode: 3}
)

// openAsync runs OpenShell in the background and returns the shell side of
// the attach stream, plus a function returning OpenShell's result.
func openAsync(t *testing.T, d *fakeDocker, size Size) (net.Conn, func() (Shell, error)) {
	t.Helper()
	type result struct {
		sh  Shell
		err error
	}
	done := make(chan result, 1)
	go func() {
		sh, err := OpenShell(t.Context(), d, "ctr", size)
		done <- result{sh, err}
	}()
	peer := d.peerConn(t)
	return peer, func() (Shell, error) {
		r := <-done
		return r.sh, r.err
	}
}

// openWithPeer runs OpenShell with a shell that prints PID 42.
func openWithPeer(t *testing.T, d *fakeDocker, size Size) (Shell, net.Conn, error) {
	t.Helper()
	peer, result := openAsync(t, d, size)
	if _, err := peer.Write([]byte("42\r\n")); err != nil {
		t.Fatalf("write pid line: %v", err)
	}
	sh, err := result()
	return sh, peer, err
}

func TestOpenShell(t *testing.T) {
	d := &fakeDocker{inspect: []client.ExecInspectResult{exited3}}
	sh, peer, err := openWithPeer(t, d, Size{Cols: 120, Rows: 40})
	if err != nil {
		t.Fatal(err)
	}
	defer sh.Close()

	create := d.creates[0]
	if !create.TTY || !create.AttachStdin || !create.AttachStdout || !create.AttachStderr {
		t.Errorf("exec options = %+v", create)
	}
	if !slices.Equal(create.Env, []string{"TERM=xterm-256color", "LANG=C.UTF-8"}) {
		t.Errorf("env = %v", create.Env)
	}
	if !slices.Equal(create.Cmd, []string{"/bin/sh", "-c", shellScript}) {
		t.Errorf("cmd = %v", create.Cmd)
	}
	wantConsole := client.ConsoleSize{Height: 40, Width: 120}
	if create.ConsoleSize != wantConsole || !d.attach.TTY || d.attach.ConsoleSize != wantConsole {
		t.Errorf("console: create %+v, attach %+v", create.ConsoleSize, *d.attach)
	}
	if d.createIDs[0] != "ctr" || !slices.Equal(d.inspectedIDs, []string{"ctr"}) {
		t.Errorf("container = %q", d.createIDs[0])
	}
	if got := sh.(*dockerShell).pid; got != 42 {
		t.Errorf("pid = %d", got)
	}

	// Output after the PID line reaches Read; Write reaches the shell.
	go func() { _, _ = peer.Write([]byte("prompt$ ")) }()
	buf := make([]byte, 64)
	n, err := sh.Read(buf)
	if err != nil || string(buf[:n]) != "prompt$ " {
		t.Fatalf("Read = %q, %v", buf[:n], err)
	}
	go func() { _, _ = sh.Write([]byte("ls\r")) }()
	n, err = peer.Read(buf)
	if err != nil || string(buf[:n]) != "ls\r" {
		t.Fatalf("shell got %q, %v", buf[:n], err)
	}

	if err := sh.Resize(t.Context(), Size{Cols: 90, Rows: 30}); err != nil {
		t.Fatal(err)
	}
	if got := d.resizes[0]; got.Width != 90 || got.Height != 30 {
		t.Errorf("resize = %+v", got)
	}
}

func TestOpenShellKeepsImageLocale(t *testing.T) {
	for _, env := range [][]string{
		{"PATH=/bin", "LANG=pt_BR.UTF-8"},
		{"LC_ALL=en_US.UTF-8"},
		{"LANG=", "LC_ALL=C.UTF-8"},
	} {
		t.Run(strings.Join(env, ","), func(t *testing.T) {
			d := &fakeDocker{containerEnv: env, inspect: []client.ExecInspectResult{exited3}}
			sh, _, err := openWithPeer(t, d, Size{})
			if err != nil {
				t.Fatal(err)
			}
			defer sh.Close()
			if got := d.creates[0].Env; !slices.Equal(got, []string{"TERM=xterm-256color"}) {
				t.Errorf("env = %v; the image's locale should win", got)
			}
		})
	}
}

func TestShellEnvAddsLocale(t *testing.T) {
	for _, env := range [][]string{nil, {"PATH=/bin", "LANGUAGE=pt", "LC_CTYPE=C"}, {"LANG=", "LC_ALL="}} {
		if got := shellEnv(env); !slices.Equal(got, []string{"TERM=xterm-256color", "LANG=C.UTF-8"}) {
			t.Errorf("shellEnv(%v) = %v", env, got)
		}
	}
}

func TestOpenShellWithoutSize(t *testing.T) {
	d := &fakeDocker{inspect: []client.ExecInspectResult{exited3}}
	sh, _, err := openWithPeer(t, d, Size{})
	if err != nil {
		t.Fatal(err)
	}
	defer sh.Close()
	if d.creates[0].ConsoleSize != (client.ConsoleSize{}) || d.attach.ConsoleSize != (client.ConsoleSize{}) {
		t.Errorf("console size set: %+v %+v", d.creates[0].ConsoleSize, d.attach.ConsoleSize)
	}
}

func TestOpenShellDockerErrors(t *testing.T) {
	boom := errors.New("boom")
	if _, err := OpenShell(t.Context(), &fakeDocker{createErr: boom}, "ctr", Size{}); !errors.Is(err, boom) {
		t.Errorf("create error: %v", err)
	}
	d := &fakeDocker{containerErr: boom}
	if _, err := OpenShell(t.Context(), d, "ctr", Size{}); !errors.Is(err, boom) || len(d.creates) != 0 {
		t.Errorf("inspect error: %v, %d execs created", err, len(d.creates))
	}
	if _, err := OpenShell(t.Context(), &fakeDocker{attachErr: boom}, "ctr", Size{}); !errors.Is(err, boom) {
		t.Errorf("attach error: %v", err)
	}
}

func TestOpenShellBadPIDAsksShellToExit(t *testing.T) {
	for _, line := range []string{"garbage\r\n", "1\r\n", "0\r\n", "-5\r\n", "\r\n"} {
		t.Run(strings.TrimSpace(line), func(t *testing.T) {
			d := &fakeDocker{inspect: []client.ExecInspectResult{running}}
			peer, result := openAsync(t, d, Size{})
			if _, err := peer.Write([]byte(line)); err != nil {
				t.Fatal(err)
			}
			// Read what OpenShell writes back until it closes the stream.
			var got []byte
			readDone := make(chan struct{})
			go func() {
				got, _ = io.ReadAll(peer)
				close(readDone)
			}()
			sh, err := result()
			if err == nil || sh != nil {
				t.Fatalf("OpenShell = %v, %v; want an error", sh, err)
			}
			<-readDone // EOF: the stream was closed.
			if string(got) != "\x15exit\r" {
				t.Errorf("shell got %q", got)
			}
			// No PID, so no hangup exec.
			if len(d.creates) != 1 {
				t.Errorf("%d execs created", len(d.creates))
			}
		})
	}
}

func TestOpenShellPIDTimeout(t *testing.T) {
	old := pidTimeout
	pidTimeout = 50 * time.Millisecond
	defer func() { pidTimeout = old }()

	d := &fakeDocker{inspect: []client.ExecInspectResult{running}}
	done := make(chan error, 1)
	go func() {
		_, err := OpenShell(t.Context(), d, "ctr", Size{})
		done <- err
	}()
	peer := d.peerConn(t)
	go func() { _, _ = io.Copy(io.Discard, peer) }()
	select {
	case err := <-done:
		if err == nil {
			t.Fatal("OpenShell succeeded without a PID line")
		}
	case <-time.After(5 * time.Second):
		t.Fatal("OpenShell did not time out")
	}
}

func TestCloseHangsUpRunningShell(t *testing.T) {
	d := &fakeDocker{inspect: []client.ExecInspectResult{running}}
	sh, peer, err := openWithPeer(t, d, Size{})
	if err != nil {
		t.Fatal(err)
	}
	if err := sh.Close(); err != nil {
		t.Fatal(err)
	}
	if err := sh.Close(); err != nil {
		t.Fatalf("second Close: %v", err)
	}

	if len(d.creates) != 2 {
		t.Fatalf("%d execs created, want the shell and one hangup", len(d.creates))
	}
	hangup := d.creates[1]
	if !slices.Equal(hangup.Cmd, []string{"/bin/sh", "-c", hangupScript, "hangup", "42"}) {
		t.Errorf("hangup cmd = %q", hangup.Cmd)
	}
	if hangup.TTY || hangup.AttachStdin || d.createIDs[1] != "ctr" {
		t.Errorf("hangup exec = %+v on %q", hangup, d.createIDs[1])
	}
	if start, ok := d.starts["exec-2"]; !ok || !start.Detach {
		t.Errorf("hangup exec start = %+v, %v; want detached", start, ok)
	}
	if d.inspects != 1 {
		t.Errorf("%d inspects; Close should only run once", d.inspects)
	}
	// The attach stream is closed.
	if _, err := bufio.NewReader(peer).ReadByte(); !errors.Is(err, io.EOF) {
		t.Errorf("stream still open: %v", err)
	}
}

func TestCloseSkipsHangupWhenShellExited(t *testing.T) {
	d := &fakeDocker{inspect: []client.ExecInspectResult{exited3}}
	sh, _, err := openWithPeer(t, d, Size{})
	if err != nil {
		t.Fatal(err)
	}
	if err := sh.Close(); err != nil {
		t.Fatal(err)
	}
	if len(d.creates) != 1 || len(d.starts) != 0 {
		t.Errorf("hangup sent to an exited shell: creates %d, starts %d", len(d.creates), len(d.starts))
	}
}

func TestCloseReportsInspectError(t *testing.T) {
	d := &fakeDocker{inspect: []client.ExecInspectResult{running}}
	sh, peer, err := openWithPeer(t, d, Size{})
	if err != nil {
		t.Fatal(err)
	}
	d.inspectErr = errors.New("daemon gone")
	if err := sh.Close(); err == nil {
		t.Fatal("Close hid the inspect error")
	}
	// The stream is closed even so.
	if _, err := bufio.NewReader(peer).ReadByte(); !errors.Is(err, io.EOF) {
		t.Errorf("stream still open: %v", err)
	}
}

func TestExitCode(t *testing.T) {
	oldEvery := exitPollEvery
	exitPollEvery = time.Millisecond
	defer func() { exitPollEvery = oldEvery }()

	t.Run("polls until exited", func(t *testing.T) {
		d := &fakeDocker{inspect: []client.ExecInspectResult{running, running, exited3}}
		sh := &dockerShell{docker: d, execID: "exec-1"}
		code, err := sh.ExitCode(t.Context())
		if err != nil || code != 3 {
			t.Fatalf("ExitCode = %d, %v", code, err)
		}
		if d.inspects != 3 {
			t.Errorf("%d inspects", d.inspects)
		}
	})
	t.Run("gives up", func(t *testing.T) {
		oldTimeout := exitPollTimeout
		exitPollTimeout = 20 * time.Millisecond
		defer func() { exitPollTimeout = oldTimeout }()
		sh := &dockerShell{docker: &fakeDocker{inspect: []client.ExecInspectResult{running}}, execID: "exec-1"}
		if _, err := sh.ExitCode(t.Context()); err == nil {
			t.Fatal("no error for a shell still running")
		}
	})
	t.Run("inspect error", func(t *testing.T) {
		boom := errors.New("boom")
		sh := &dockerShell{docker: &fakeDocker{inspectErr: boom}, execID: "exec-1"}
		if _, err := sh.ExitCode(t.Context()); !errors.Is(err, boom) {
			t.Fatalf("ExitCode error = %v", err)
		}
	})
}

func TestOpenedShellIsWaitedForUntilClosed(t *testing.T) {
	d := &fakeDocker{inspect: []client.ExecInspectResult{exited3}}
	srv := New(Options{Docker: d})
	type result struct {
		sh  Shell
		err error
	}
	done := make(chan result, 1)
	go func() {
		sh, err := srv.Open(t.Context(), "ctr", Size{})
		done <- result{sh, err}
	}()
	if _, err := d.peerConn(t).Write([]byte("42\r\n")); err != nil {
		t.Fatal(err)
	}
	r := <-done
	if r.err != nil {
		t.Fatal(r.err)
	}

	// Not served yet, as between the WebSocket hijack and Serve.
	short, cancel := context.WithTimeout(t.Context(), 50*time.Millisecond)
	defer cancel()
	if err := srv.Wait(short); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("Wait returned %v for an open shell", err)
	}
	if err := r.sh.Close(); err != nil {
		t.Fatal(err)
	}
	if err := r.sh.Close(); err != nil {
		t.Fatalf("second Close: %v", err)
	}
	if err := srv.Wait(t.Context()); err != nil {
		t.Fatalf("Wait: %v", err)
	}
	srv.mu.Lock()
	defer srv.mu.Unlock()
	if srv.active != 0 {
		t.Errorf("active = %d after Close", srv.active)
	}
}

func TestFailedOpenIsNotWaitedFor(t *testing.T) {
	srv := New(Options{Docker: &fakeDocker{createErr: errors.New("boom")}})
	if _, err := srv.Open(t.Context(), "ctr", Size{}); err == nil {
		t.Fatal("Open succeeded")
	}
	if err := srv.Wait(t.Context()); err != nil {
		t.Fatalf("Wait: %v", err)
	}
}
