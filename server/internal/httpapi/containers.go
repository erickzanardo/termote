package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"

	"github.com/erickzanardo/termote/server/internal/apierror"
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
		apierror.Write(w, http.StatusBadRequest, apierror.CodeInvalidRequest, "invalid request body")
		return
	}
	if err := dec.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		apierror.Write(w, http.StatusBadRequest, apierror.CodeInvalidRequest, "invalid request body")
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
// with generic messages, since theirs may leak host details.
func (h containerHandlers) fail(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, containers.ErrNotFound):
		apierror.Write(w, http.StatusNotFound, apierror.CodeContainerNotFound, "container not found")
	case errors.Is(err, containers.ErrNameConflict):
		apierror.Write(w, http.StatusConflict, apierror.CodeNameConflict, containers.ErrNameConflict.Error())
	case errors.Is(err, containers.ErrInvalidName):
		apierror.Write(w, http.StatusBadRequest, apierror.CodeInvalidName, err.Error())
	case errors.Is(err, containers.ErrInvalidImage):
		apierror.Write(w, http.StatusBadRequest, apierror.CodeInvalidImage, err.Error())
	case errors.Is(err, containers.ErrImageNotFound):
		// The user's mistake, not an upstream failure: an image that does
		// not exist or that the registry refuses to serve without login.
		h.logger.Warn("image not found", slog.Any("error", err))
		apierror.Write(w, http.StatusUnprocessableEntity, apierror.CodeImageNotFound,
			fmt.Sprintf("image %q not found, or it requires registry credentials", imageOf(err)))
	case errors.Is(err, containers.ErrImagePull):
		h.logger.Error("image pull failed", slog.Any("error", err))
		apierror.Write(w, http.StatusBadGateway, apierror.CodeImagePullFailed,
			fmt.Sprintf("could not pull image %q", imageOf(err)))
	case errors.Is(err, containers.ErrStart):
		h.logger.Error("container start failed", slog.Any("error", err))
		apierror.Write(w, http.StatusBadGateway, apierror.CodeContainerStartFailed, "container failed to start; the image must provide a sleep binary")
	default:
		h.logger.Error("docker operation failed", slog.Any("error", err))
		apierror.Write(w, http.StatusBadGateway, apierror.CodeDockerError, "docker operation failed")
	}
}

// imageOf returns the image reference carried by a pull error, or "" when it
// has none.
func imageOf(err error) string {
	var ie *containers.ImageError
	if errors.As(err, &ie) {
		return ie.Image
	}
	return ""
}
