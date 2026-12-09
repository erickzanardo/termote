// Package terminal bridges a browser WebSocket to an interactive shell
// running inside a container.
package terminal

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/moby/moby/client"
)

// Size is a terminal size in character cells.
type Size struct {
	Cols uint
	Rows uint
}

// MaxDimension bounds each terminal dimension accepted from clients.
const MaxDimension = 1000

// Valid reports whether both dimensions are within 1..MaxDimension.
func (s Size) Valid() bool {
	return s.Cols >= 1 && s.Cols <= MaxDimension && s.Rows >= 1 && s.Rows <= MaxDimension
}

// Shell is an interactive shell attached to a TTY.
type Shell interface {
	// Read returns terminal output. It returns io.EOF once the shell exits.
	io.Reader
	// Write sends terminal input.
	io.Writer
	// Resize changes the TTY size.
	Resize(ctx context.Context, size Size) error
	// ExitCode returns the exit code of a shell whose output reached EOF.
	ExitCode(ctx context.Context) (int, error)
	// Close ends the shell if it is still running and releases the stream.
	// It is safe to call more than once.
	Close() error
}

// Docker is the subset of the Docker client used to run shells. *client.Client
// implements it.
type Docker interface {
	ContainerInspect(ctx context.Context, containerID string, options client.ContainerInspectOptions) (client.ContainerInspectResult, error)
	ExecCreate(ctx context.Context, containerID string, options client.ExecCreateOptions) (client.ExecCreateResult, error)
	ExecAttach(ctx context.Context, execID string, options client.ExecAttachOptions) (client.ExecAttachResult, error)
	ExecStart(ctx context.Context, execID string, options client.ExecStartOptions) (client.ExecStartResult, error)
	ExecResize(ctx context.Context, execID string, options client.ExecResizeOptions) (client.ExecResizeResult, error)
	ExecInspect(ctx context.Context, execID string, options client.ExecInspectOptions) (client.ExecInspectResult, error)
}

var _ Docker = (*client.Client)(nil)

// shellScript prints the shell's PID (in the container's PID namespace) on
// the first line, then replaces itself with bash, or sh when bash is missing.
// exec keeps the PID, so it can later be used to hang the shell up: Docker
// does not end an exec when its attach stream closes.
const shellScript = `echo "$$"; if [ -x /bin/bash ]; then exec /bin/bash; fi; exec /bin/sh`

// hangupScript does what the kernel does when a terminal hangs up: it sends
// SIGHUP, then SIGCONT for stopped jobs, to every process in session $1. A
// TTY exec runs the shell as a session leader, so its PID is the session ID.
// Signaling the whole session also ends jobs under shells that do not
// forward SIGHUP to them (dash, busybox ash). Processes that ignore SIGHUP
// (nohup) or started their own session (daemons) survive. Only sh builtins
// are used, so it works in minimal images.
const hangupScript = `sid=$1
for d in /proc/[0-9]*; do
	read -r stat 2>/dev/null < "$d/stat" || continue
	stat=${stat##*) }
	set -- $stat
	if [ "$4" = "$sid" ]; then
		kill -HUP "${d#/proc/}" 2>/dev/null
		kill -CONT "${d#/proc/}" 2>/dev/null
	fi
done`

// Timeouts; variables so tests can shorten them.
var (
	// pidTimeout bounds how long Open waits for the shell's PID line.
	pidTimeout = 10 * time.Second
	// closeTimeout bounds the Docker calls made when closing a shell.
	closeTimeout = 10 * time.Second
	// exitPollTimeout bounds how long ExitCode waits for Docker to report
	// the exec as finished after its output ended.
	exitPollTimeout = 3 * time.Second
	exitPollEvery   = 100 * time.Millisecond
)

// OpenShell starts an interactive shell in the running container containerID
// and attaches to it. A zero size leaves Docker's default.
func OpenShell(ctx context.Context, docker Docker, containerID string, size Size) (Shell, error) {
	inspected, err := docker.ContainerInspect(ctx, containerID, client.ContainerInspectOptions{})
	if err != nil {
		return nil, fmt.Errorf("inspect container: %w", err)
	}
	var containerEnv []string
	if inspected.Container.Config != nil {
		containerEnv = inspected.Container.Config.Env
	}
	console := client.ConsoleSize{Height: size.Rows, Width: size.Cols}
	created, err := docker.ExecCreate(ctx, containerID, client.ExecCreateOptions{
		TTY:          true,
		AttachStdin:  true,
		AttachStdout: true,
		AttachStderr: true,
		ConsoleSize:  console,
		Env:          shellEnv(containerEnv),
		Cmd:          []string{"/bin/sh", "-c", shellScript},
	})
	if err != nil {
		return nil, fmt.Errorf("create exec: %w", err)
	}
	attached, err := docker.ExecAttach(ctx, created.ID, client.ExecAttachOptions{TTY: true, ConsoleSize: console})
	if err != nil {
		return nil, fmt.Errorf("attach exec: %w", err)
	}
	sh := &dockerShell{
		docker:      docker,
		containerID: containerID,
		execID:      created.ID,
		conn:        attached.Conn,
		reader:      attached.Reader,
	}
	pid, err := readPID(attached.Conn, attached.Reader)
	if err != nil {
		// Without a PID the shell cannot be hung up, and closing the stream
		// alone leaves it running. As a best effort, ask it to exit: a shell
		// that is reading the TTY, or starts reading it later, gets the
		// command (Ctrl-U first clears any pending input).
		_ = attached.Conn.SetWriteDeadline(time.Now().Add(time.Second))
		_, _ = attached.Conn.Write([]byte("\x15exit\r"))
		_ = sh.Close()
		return nil, err
	}
	sh.pid = pid
	return sh, nil
}

// shellEnv returns the environment added to the shell exec. Without a UTF-8
// locale, readline treats bytes >= 0x80 as Meta keys, so typing non-ASCII
// text runs editing commands. Many images set no locale, so LANG=C.UTF-8 is
// added unless the container's own environment sets a non-empty LANG or
// LC_ALL (an empty value means the C locale, like an unset one).
//
// C.UTF-8 is built into musl and glibc >= 2.35, and Debian-based images ship
// it. Some older glibc images (CentOS 7, Amazon Linux 2) lack it: there bash
// warns "setlocale: LC_CTYPE: cannot change locale" and stays in the C
// locale, as it did without LANG.
func shellEnv(containerEnv []string) []string {
	env := []string{"TERM=xterm-256color"}
	for _, kv := range containerEnv {
		name, value, _ := strings.Cut(kv, "=")
		if (name == "LANG" || name == "LC_ALL") && value != "" {
			return env
		}
	}
	return append(env, "LANG=C.UTF-8")
}

// readPID reads the PID line printed by shellScript. The TTY turns "\n"
// into "\r\n".
func readPID(conn net.Conn, r *bufio.Reader) (int, error) {
	if err := conn.SetReadDeadline(time.Now().Add(pidTimeout)); err != nil {
		return 0, fmt.Errorf("set read deadline: %w", err)
	}
	line, err := r.ReadString('\n')
	if err != nil {
		return 0, fmt.Errorf("read shell pid: %w", err)
	}
	if err := conn.SetReadDeadline(time.Time{}); err != nil {
		return 0, fmt.Errorf("clear read deadline: %w", err)
	}
	pid, err := strconv.Atoi(strings.TrimSpace(line))
	if err != nil || pid <= 1 {
		return 0, fmt.Errorf("unexpected shell pid line %q", line)
	}
	return pid, nil
}

type dockerShell struct {
	docker      Docker
	containerID string
	execID      string
	pid         int // 0 until known
	conn        net.Conn
	reader      *bufio.Reader

	closeOnce sync.Once
}

func (s *dockerShell) Read(p []byte) (int, error)  { return s.reader.Read(p) }
func (s *dockerShell) Write(p []byte) (int, error) { return s.conn.Write(p) }

func (s *dockerShell) Resize(ctx context.Context, size Size) error {
	_, err := s.docker.ExecResize(ctx, s.execID, client.ExecResizeOptions{Height: size.Rows, Width: size.Cols})
	return err
}

func (s *dockerShell) ExitCode(ctx context.Context) (int, error) {
	ctx, cancel := context.WithTimeout(ctx, exitPollTimeout)
	defer cancel()
	for {
		res, err := s.docker.ExecInspect(ctx, s.execID, client.ExecInspectOptions{})
		if err != nil {
			return 0, err
		}
		if !res.Running {
			return res.ExitCode, nil
		}
		select {
		case <-ctx.Done():
			return 0, errors.New("shell still reported as running")
		case <-time.After(exitPollEvery):
		}
	}
}

// Close hangs up the shell's session (see hangupScript), as closing a
// terminal would, then closes the attach stream.
func (s *dockerShell) Close() error {
	var err error
	s.closeOnce.Do(func() {
		if s.pid > 0 {
			err = s.hangup()
		}
		if cerr := s.conn.Close(); cerr != nil && err == nil && !errors.Is(cerr, net.ErrClosed) {
			err = cerr
		}
	})
	return err
}

func (s *dockerShell) hangup() error {
	ctx, cancel := context.WithTimeout(context.Background(), closeTimeout)
	defer cancel()
	res, err := s.docker.ExecInspect(ctx, s.execID, client.ExecInspectOptions{})
	if err != nil {
		return fmt.Errorf("inspect exec: %w", err)
	}
	if !res.Running {
		return nil
	}
	kill, err := s.docker.ExecCreate(ctx, s.containerID, client.ExecCreateOptions{
		Cmd: []string{"/bin/sh", "-c", hangupScript, "hangup", strconv.Itoa(s.pid)},
	})
	if err != nil {
		return fmt.Errorf("create hangup exec: %w", err)
	}
	if _, err := s.docker.ExecStart(ctx, kill.ID, client.ExecStartOptions{Detach: true}); err != nil {
		return fmt.Errorf("start hangup exec: %w", err)
	}
	return nil
}
