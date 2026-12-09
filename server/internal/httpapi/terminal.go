package httpapi

import (
	"context"
	"log/slog"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/coder/websocket"

	"github.com/erickzanardo/termote/server/internal/apierror"
	"github.com/erickzanardo/termote/server/internal/auth"
	"github.com/erickzanardo/termote/server/internal/containers"
	"github.com/erickzanardo/termote/server/internal/terminal"
)

// TerminalService opens shells and runs terminal sessions.
// *terminal.Server implements it.
type TerminalService interface {
	Open(ctx context.Context, containerID string, size terminal.Size) (terminal.Shell, error)
	Serve(ctx context.Context, ws *websocket.Conn, sh terminal.Shell)
	// CloseShell closes a shell from Open that will not be served.
	CloseShell(sh terminal.Shell)
}

var _ TerminalService = (*terminal.Server)(nil)

type terminalHandler struct {
	auth       *auth.Service
	containers ContainerService
	terminals  TerminalService
	logger     *slog.Logger
}

// serve upgrades GET /api/containers/{id}/terminal to a WebSocket bridged to
// a new shell in the container. Everything that can fail is checked before
// the upgrade, so errors are plain HTTP responses.
func (h terminalHandler) serve(w http.ResponseWriter, r *http.Request) {
	if !h.auth.CheckOrigin(r) {
		apierror.Write(w, http.StatusForbidden, apierror.CodeOriginNotAllowed, "origin not allowed")
		return
	}
	if !isWebSocketUpgrade(r) {
		w.Header().Set("Upgrade", "websocket")
		apierror.Write(w, http.StatusUpgradeRequired, apierror.CodeUpgradeRequired, "websocket upgrade required")
		return
	}
	size, ok := parseSize(r.URL.Query())
	if !ok {
		apierror.Write(w, http.StatusBadRequest, apierror.CodeInvalidRequest, "cols and rows must be given together, each between 1 and "+strconv.Itoa(terminal.MaxDimension))
		return
	}

	c, err := h.containers.Get(r.Context(), r.PathValue("id"))
	if err != nil {
		containerHandlers{svc: h.containers, logger: h.logger}.fail(w, err)
		return
	}
	if c.Status != containers.StatusRunning {
		apierror.Write(w, http.StatusConflict, apierror.CodeContainerNotRunning, "container is not running")
		return
	}

	sh, err := h.terminals.Open(r.Context(), c.ID, size)
	if err != nil {
		h.logger.Error("open shell failed", slog.String("container", c.ID), slog.Any("error", err))
		apierror.Write(w, http.StatusBadGateway, apierror.CodeShellFailed, "could not start a shell")
		return
	}

	// The origin was checked above with the same rules as the rest of the
	// API, which also cover the dev CORS origin.
	ws, err := websocket.Accept(w, r, &websocket.AcceptOptions{InsecureSkipVerify: true})
	if err != nil {
		// Accept has already answered the request.
		h.logger.Warn("websocket upgrade failed", slog.Any("error", err))
		h.terminals.CloseShell(sh)
		return
	}
	h.logger.Info("terminal session started", slog.String("container", c.ID))
	h.terminals.Serve(r.Context(), ws, sh)
	h.logger.Info("terminal session ended", slog.String("container", c.ID))
}

func isWebSocketUpgrade(r *http.Request) bool {
	if !strings.EqualFold(r.Header.Get("Upgrade"), "websocket") {
		return false
	}
	for _, v := range r.Header.Values("Connection") {
		for _, token := range strings.Split(v, ",") {
			if strings.EqualFold(strings.TrimSpace(token), "upgrade") {
				return true
			}
		}
	}
	return false
}

// parseSize reads the optional initial size from ?cols=&rows=. Both must be
// given, or neither (zero Size).
func parseSize(q url.Values) (terminal.Size, bool) {
	cols, rows := q.Get("cols"), q.Get("rows")
	if cols == "" && rows == "" {
		return terminal.Size{}, true
	}
	c, err1 := strconv.ParseUint(cols, 10, 16)
	r, err2 := strconv.ParseUint(rows, 10, 16)
	if err1 != nil || err2 != nil {
		return terminal.Size{}, false
	}
	size := terminal.Size{Cols: uint(c), Rows: uint(r)}
	return size, size.Valid()
}
