package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"

	"github.com/erickzanardo/termote/server/internal/containers"
)

// ContainerService is the container management the API exposes.
// *containers.Service implements it.
type ContainerService interface {
	List(ctx context.Context) ([]containers.Container, error)
	Get(ctx context.Context, id string) (containers.Container, error)
	Create(ctx context.Context, name, image string) (containers.Container, error)
	Pause(ctx context.Context, id string) error
	Resume(ctx context.Context, id string) error
	Remove(ctx context.Context, id string) error
}

var _ ContainerService = (*containers.Service)(nil)

const maxCreateBody = 4 << 10

type containerHandlers struct {
	svc    ContainerService
	logger *slog.Logger
}

func (h containerHandlers) register(mux *http.ServeMux) {
	mux.HandleFunc("GET /api/containers", h.list)
	mux.HandleFunc("POST /api/containers", h.create)
	mux.HandleFunc("POST /api/containers/{id}/pause", h.pause)
	mux.HandleFunc("POST /api/containers/{id}/resume", h.resume)
	mux.HandleFunc("DELETE /api/containers/{id}", h.remove)
}

func (h containerHandlers) list(w http.ResponseWriter, r *http.Request) {
	list, err := h.svc.List(r.Context())
	if err != nil {
		h.fail(w, err)
		return
	}
	if list == nil {
		list = []containers.Container{} // encode as [], not null
	}
	writeJSON(w, http.StatusOK, listResponse{Containers: list})
}

type listResponse struct {
	Containers []containers.Container `json:"containers"`
}

type createContainerRequest struct {
	Name  string `json:"name"`
	Image string `json:"image"`
}

func (h containerHandlers) create(w http.ResponseWriter, r *http.Request) {
	var req createContainerRequest
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxCreateBody))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid request body")
		return
	}
	if err := dec.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		writeError(w, http.StatusBadRequest, "invalid request body")
		return
	}

	c, err := h.svc.Create(r.Context(), req.Name, req.Image)
	if err != nil {
		h.fail(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, c)
}

func (h containerHandlers) pause(w http.ResponseWriter, r *http.Request) {
	h.action(w, r, h.svc.Pause)
}

func (h containerHandlers) resume(w http.ResponseWriter, r *http.Request) {
	h.action(w, r, h.svc.Resume)
}

func (h containerHandlers) remove(w http.ResponseWriter, r *http.Request) {
	h.action(w, r, h.svc.Remove)
}

// action runs fn on the container named in the path and answers 204.
func (h containerHandlers) action(w http.ResponseWriter, r *http.Request, fn func(context.Context, string) error) {
	if err := fn(r.Context(), r.PathValue("id")); err != nil {
		h.fail(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// fail maps service errors to responses. Docker errors are logged and reported
// as a generic 502, since their messages may leak host details.
func (h containerHandlers) fail(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, containers.ErrNotFound):
		writeError(w, http.StatusNotFound, "container not found")
	case errors.Is(err, containers.ErrNameConflict):
		writeError(w, http.StatusConflict, containers.ErrNameConflict.Error())
	case errors.Is(err, containers.ErrInvalidName), errors.Is(err, containers.ErrInvalidImage):
		writeError(w, http.StatusBadRequest, err.Error())
	case errors.Is(err, containers.ErrImagePull):
		h.logger.Error("image pull failed", slog.Any("error", err))
		writeError(w, http.StatusBadGateway, "could not pull image")
	case errors.Is(err, containers.ErrStart):
		h.logger.Error("container start failed", slog.Any("error", err))
		writeError(w, http.StatusBadGateway, "container failed to start; the image must provide a sleep binary")
	default:
		h.logger.Error("docker operation failed", slog.Any("error", err))
		writeError(w, http.StatusBadGateway, "docker operation failed")
	}
}

func writeError(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]string{"error": msg})
}
