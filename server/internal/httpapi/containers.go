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
	Create(ctx context.Context, name, image string, memory int64) (containers.Container, error)
	SetMemory(ctx context.Context, id string, memory int64) (containers.Container, error)
	MemoryLimits() containers.MemoryLimits
	Pause(ctx context.Context, id string) error
	Resume(ctx context.Context, id string) error
	Remove(ctx context.Context, id string) error
	Clone(ctx context.Context, id, name string) (containers.Container, error)
}

var _ ContainerService = (*containers.Service)(nil)

// maxBodySize bounds request bodies.
const maxBodySize = 4 << 10

type containerHandlers struct {
	svc    ContainerService
	logger *slog.Logger
}

func (h containerHandlers) register(mux *http.ServeMux) {
	mux.HandleFunc("GET /api/containers", h.list)
	mux.HandleFunc("POST /api/containers", h.create)
	mux.HandleFunc("PATCH /api/containers/{id}", h.update)
	mux.HandleFunc("GET /api/limits", h.limits)
	mux.HandleFunc("POST /api/containers/{id}/pause", h.pause)
	mux.HandleFunc("POST /api/containers/{id}/resume", h.resume)
	mux.HandleFunc("POST /api/containers/{id}/clone", h.clone)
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

type limitsResponse struct {
	Memory containers.MemoryLimits `json:"memory"`
}

func (h containerHandlers) limits(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, limitsResponse{Memory: h.svc.MemoryLimits()})
}

type createContainerRequest struct {
	Name  string `json:"name"`
	Image string `json:"image"`
	// Memory is the memory limit in bytes; the default limit when absent.
	Memory *int64 `json:"memory"`
}

func (h containerHandlers) create(w http.ResponseWriter, r *http.Request) {
	var req createContainerRequest
	if !decodeBody(w, r, &req) {
		return
	}
	var memory int64
	if req.Memory != nil {
		if *req.Memory == 0 {
			// 0 would mean the default to the service: refuse it like any
			// other value below the minimum.
			h.fail(w, fmt.Errorf("%w: the minimum is 6 MiB", containers.ErrInvalidMemory))
			return
		}
		memory = *req.Memory
	}

	c, err := h.svc.Create(r.Context(), req.Name, req.Image, memory)
	if err != nil {
		h.fail(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, c)
}

type updateContainerRequest struct {
	// Memory is the new memory limit in bytes. Required: it is the only
	// setting that can be changed.
	Memory *int64 `json:"memory"`
}

func (h containerHandlers) update(w http.ResponseWriter, r *http.Request) {
	var req updateContainerRequest
	if !decodeBody(w, r, &req) {
		return
	}
	if req.Memory == nil {
		apierror.Write(w, http.StatusBadRequest, apierror.CodeInvalidRequest, "memory is required")
		return
	}
	c, err := h.svc.SetMemory(r.Context(), r.PathValue("id"), *req.Memory)
	if err != nil {
		h.fail(w, err)
		return
	}
	writeJSON(w, http.StatusOK, c)
}

type cloneContainerRequest struct {
	// Name is the clone's name; "<source>-copy" (or -copy-2…) when empty.
	Name string `json:"name"`
}

// clone may take minutes for a big container. The server sets no write
// timeout, so the response is not cut off; the clone itself is detached from
// the request and completes (or cleans up) even if the client goes away.
func (h containerHandlers) clone(w http.ResponseWriter, r *http.Request) {
	var req cloneContainerRequest
	if !decodeOptionalBody(w, r, &req) {
		return
	}
	c, err := h.svc.Clone(r.Context(), r.PathValue("id"), req.Name)
	if err != nil {
		h.fail(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, c)
}

// decodeBody decodes a single JSON object into v, refusing unknown fields,
// and answers 400 when it cannot.
func decodeBody(w http.ResponseWriter, r *http.Request, v any) bool {
	return decode(w, r, v, false)
}

// decodeOptionalBody is decodeBody for an optional body: an empty one leaves v
// unchanged.
func decodeOptionalBody(w http.ResponseWriter, r *http.Request, v any) bool {
	return decode(w, r, v, true)
}

func decode(w http.ResponseWriter, r *http.Request, v any, optional bool) bool {
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxBodySize))
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		if optional && errors.Is(err, io.EOF) {
			return true
		}
		apierror.Write(w, http.StatusBadRequest, apierror.CodeInvalidRequest, "invalid request body")
		return false
	}
	if err := dec.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		apierror.Write(w, http.StatusBadRequest, apierror.CodeInvalidRequest, "invalid request body")
		return false
	}
	return true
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
	case errors.Is(err, containers.ErrInvalidMemory):
		apierror.Write(w, http.StatusBadRequest, apierror.CodeInvalidMemory, err.Error())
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
