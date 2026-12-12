package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/erickzanardo/termote/server/internal/auth"
	"github.com/erickzanardo/termote/server/internal/containers"
)

type fakeContainers struct {
	list      []containers.Container
	get       containers.Container // returned by Get; sample when zero
	err       error
	gotName   string
	gotImage  string
	gotMemory int64
	gotID     string
	gotAction string
}

var sample = containers.Container{
	ID: "abc", Name: "dev", Image: "ubuntu:24.04", Status: "running",
	Created: time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC),
}

func (f *fakeContainers) List(context.Context) ([]containers.Container, error) {
	return f.list, f.err
}

func (f *fakeContainers) Get(_ context.Context, id string) (containers.Container, error) {
	f.gotID = id
	if f.err != nil {
		return containers.Container{}, f.err
	}
	if f.get.ID == "" {
		return sample, nil
	}
	return f.get, nil
}

func (f *fakeContainers) Create(_ context.Context, name, image string, memory int64) (containers.Container, error) {
	f.gotName, f.gotImage, f.gotMemory = name, image, memory
	return sample, f.err
}

func (f *fakeContainers) SetMemory(_ context.Context, id string, memory int64) (containers.Container, error) {
	f.gotID, f.gotAction, f.gotMemory = id, "set-memory", memory
	if f.err != nil {
		return containers.Container{}, f.err
	}
	c := sample
	c.Memory = memory
	return c, nil
}

func (f *fakeContainers) MemoryLimits() containers.MemoryLimits {
	return containers.MemoryLimits{Default: 1 << 30, Min: 6 << 20, Max: 4 << 30}
}

func (f *fakeContainers) Pause(_ context.Context, id string) error {
	f.gotID, f.gotAction = id, "pause"
	return f.err
}

func (f *fakeContainers) Resume(_ context.Context, id string) error {
	f.gotID, f.gotAction = id, "resume"
	return f.err
}

func (f *fakeContainers) Remove(_ context.Context, id string) error {
	f.gotID, f.gotAction = id, "remove"
	return f.err
}

func (f *fakeContainers) Clone(_ context.Context, id, name string) (containers.Container, error) {
	f.gotID, f.gotAction, f.gotName = id, "clone", name
	return sample, f.err
}

func newContainersRouter(svc ContainerService) http.Handler {
	return NewRouter(Options{
		Logger:     slog.New(slog.NewTextHandler(io.Discard, nil)),
		Static:     fstest.MapFS{"index.html": {Data: []byte(indexHTML)}},
		Auth:       auth.New(auth.Options{Username: "admin", Password: "pw", SecureCookie: true}),
		Containers: svc,
	})
}

func postCreate(t *testing.T, body string, c *http.Cookie) *http.Request {
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/containers", strings.NewReader(body))
	r.AddCookie(&http.Cookie{Name: c.Name, Value: c.Value})
	return r
}

func TestContainersRequireAuth(t *testing.T) {
	h := newContainersRouter(&fakeContainers{})
	for _, tc := range []struct{ method, path string }{
		{http.MethodGet, "/api/containers"},
		{http.MethodPost, "/api/containers"},
		{http.MethodPost, "/api/containers/abc/pause"},
		{http.MethodPost, "/api/containers/abc/resume"},
		{http.MethodDelete, "/api/containers/abc"},
		{http.MethodPatch, "/api/containers/abc"},
		{http.MethodPost, "/api/containers/abc/clone"},
		{http.MethodGet, "/api/limits"},
	} {
		if rec := do(t, h, tc.method, tc.path); rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s: status = %d, want 401", tc.method, tc.path, rec.Code)
		}
	}
}

func TestContainersList(t *testing.T) {
	svc := &fakeContainers{list: []containers.Container{sample}}
	h := newContainersRouter(svc)
	c := loginCookie(t, h)

	rec := doReq(t, h, authed(t, http.MethodGet, "/api/containers", c))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rec.Code, rec.Body)
	}
	want := `{"containers":[{"id":"abc","name":"dev","image":"ubuntu:24.04","status":"running","createdAt":"2026-01-02T03:04:05Z","memory":0}]}`
	if got := strings.TrimSpace(rec.Body.String()); got != want {
		t.Fatalf("body = %s, want %s", got, want)
	}
}

func TestContainersListEmpty(t *testing.T) {
	h := newContainersRouter(&fakeContainers{})
	rec := doReq(t, h, authed(t, http.MethodGet, "/api/containers", loginCookie(t, h)))
	if got := strings.TrimSpace(rec.Body.String()); rec.Code != http.StatusOK || got != `{"containers":[]}` {
		t.Fatalf("status = %d, body = %s", rec.Code, got)
	}
}

func TestContainersCreate(t *testing.T) {
	svc := &fakeContainers{}
	h := newContainersRouter(svc)
	c := loginCookie(t, h)

	rec := doReq(t, h, postCreate(t, `{"name":"dev","image":"alpine"}`, c))
	if rec.Code != http.StatusCreated {
		t.Fatalf("status = %d, body %s", rec.Code, rec.Body)
	}
	if svc.gotName != "dev" || svc.gotImage != "alpine" {
		t.Fatalf("Create(%q, %q)", svc.gotName, svc.gotImage)
	}
	var got containers.Container
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil || got != sample {
		t.Fatalf("body = %s (%v)", rec.Body, err)
	}

	// image and memory are optional.
	rec = doReq(t, h, postCreate(t, `{"name":"dev"}`, c))
	if rec.Code != http.StatusCreated || svc.gotImage != "" || svc.gotMemory != 0 {
		t.Fatalf("status = %d, image = %q, memory = %d", rec.Code, svc.gotImage, svc.gotMemory)
	}

	rec = doReq(t, h, postCreate(t, `{"name":"dev","memory":2147483648}`, c))
	if rec.Code != http.StatusCreated || svc.gotMemory != 2<<30 {
		t.Fatalf("status = %d, memory = %d", rec.Code, svc.gotMemory)
	}
}

func TestContainersCreateZeroMemory(t *testing.T) {
	svc := &fakeContainers{}
	h := newContainersRouter(svc)
	rec := doReq(t, h, postCreate(t, `{"name":"dev","memory":0}`, loginCookie(t, h)))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want 400", rec.Code)
	}
	if code, _ := decodeError(t, rec); code != "invalid_memory" {
		t.Fatalf("code = %q", code)
	}
	if svc.gotName != "" {
		t.Fatal("Create called")
	}
}

func patchContainer(t *testing.T, path, body string, c *http.Cookie) *http.Request {
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPatch, path, strings.NewReader(body))
	r.AddCookie(&http.Cookie{Name: c.Name, Value: c.Value})
	return r
}

func TestContainersUpdateMemory(t *testing.T) {
	svc := &fakeContainers{}
	h := newContainersRouter(svc)
	c := loginCookie(t, h)

	rec := doReq(t, h, patchContainer(t, "/api/containers/abc", `{"memory":2147483648}`, c))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rec.Code, rec.Body)
	}
	if svc.gotID != "abc" || svc.gotAction != "set-memory" || svc.gotMemory != 2<<30 {
		t.Fatalf("called %s(%q, %d)", svc.gotAction, svc.gotID, svc.gotMemory)
	}
	var got containers.Container
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil || got.Memory != 2<<30 || got.ID != "abc" {
		t.Fatalf("body = %s (%v)", rec.Body, err)
	}

	for _, body := range []string{"", "{}", `{"memory":"1g"}`, `{"memory":1,"cpus":2}`, `{"memory":1} {}`} {
		svc.gotAction = ""
		rec := doReq(t, h, patchContainer(t, "/api/containers/abc", body, c))
		if rec.Code != http.StatusBadRequest {
			t.Errorf("body %q: status = %d, want 400", body, rec.Code)
		}
		if svc.gotAction != "" {
			t.Errorf("body %q: service called", body)
		}
	}

	for _, tc := range []struct {
		err    error
		status int
		code   string
	}{
		{containers.ErrNotFound, http.StatusNotFound, "container_not_found"},
		{fmt.Errorf("%w: the minimum is 6 MiB", containers.ErrInvalidMemory), http.StatusBadRequest, "invalid_memory"},
		{errors.New("boom"), http.StatusBadGateway, "docker_error"},
	} {
		svc.err = tc.err
		rec := doReq(t, h, patchContainer(t, "/api/containers/abc", `{"memory":1}`, c))
		if rec.Code != tc.status {
			t.Errorf("%v: status = %d, want %d", tc.err, rec.Code, tc.status)
		}
		if code, _ := decodeError(t, rec); code != tc.code {
			t.Errorf("%v: code = %q, want %q", tc.err, code, tc.code)
		}
	}
}

func TestLimits(t *testing.T) {
	h := newContainersRouter(&fakeContainers{})
	rec := doReq(t, h, authed(t, http.MethodGet, "/api/limits", loginCookie(t, h)))
	want := `{"memory":{"default":1073741824,"min":6291456,"max":4294967296}}`
	if got := strings.TrimSpace(rec.Body.String()); rec.Code != http.StatusOK || got != want {
		t.Fatalf("status = %d, body = %s, want %s", rec.Code, got, want)
	}
}

func TestContainersCreateBadBody(t *testing.T) {
	h := newContainersRouter(&fakeContainers{})
	c := loginCookie(t, h)
	for _, body := range []string{
		"", "not json", `{"name":"a"} {}`, `{"name":1}`, `{"name":"a","extra":true}`,
		`{"name":"` + strings.Repeat("a", 5000) + `"}`,
	} {
		rec := doReq(t, h, postCreate(t, body, c))
		if rec.Code != http.StatusBadRequest {
			t.Errorf("body %.40q: status = %d, want 400", body, rec.Code)
		}
	}
}

func TestContainersErrors(t *testing.T) {
	cases := []struct {
		err    error
		status int
		code   string
		msg    string
	}{
		{containers.ErrNotFound, http.StatusNotFound, "container_not_found", "container not found"},
		{containers.ErrNameConflict, http.StatusConflict, "name_conflict", containers.ErrNameConflict.Error()},
		{containers.ErrInvalidName, http.StatusBadRequest, "invalid_name", containers.ErrInvalidName.Error()},
		{containers.ErrInvalidImage, http.StatusBadRequest, "invalid_image", containers.ErrInvalidImage.Error()},
		{fmt.Errorf("%w: the maximum is 4096 MiB", containers.ErrInvalidMemory), http.StatusBadRequest, "invalid_memory", "invalid memory limit: the maximum is 4096 MiB"},
		{
			&containers.ImageError{Image: "nope:1", Err: fmt.Errorf("%w: secret detail", containers.ErrImageNotFound)},
			http.StatusUnprocessableEntity, "image_not_found", `image "nope:1" not found, or it requires registry credentials`,
		},
		{
			&containers.ImageError{Image: "ubuntu:24.04", Err: fmt.Errorf("%w: secret detail", containers.ErrImagePull)},
			http.StatusBadGateway, "image_pull_failed", `could not pull image "ubuntu:24.04"`,
		},
		{containers.ErrStart, http.StatusBadGateway, "container_start_failed", "container failed to start; the image must provide a sleep binary"},
		{errors.New("secret /var/lib/docker detail"), http.StatusBadGateway, "docker_error", "docker operation failed"},
	}
	for _, tc := range cases {
		h := newContainersRouter(&fakeContainers{err: tc.err})
		c := loginCookie(t, h)
		rec := doReq(t, h, postCreate(t, `{"name":"dev"}`, c))
		if rec.Code != tc.status {
			t.Errorf("%v: status = %d, want %d", tc.err, rec.Code, tc.status)
		}
		code, msg := decodeError(t, rec)
		if code != tc.code || msg != tc.msg {
			t.Errorf("%v: error = %q %q, want %q %q", tc.err, code, msg, tc.code, tc.msg)
		}
	}
}

func TestContainersActions(t *testing.T) {
	for _, tc := range []struct {
		method, path, action string
		status               int
	}{
		{http.MethodPost, "/api/containers/abc/pause", "pause", http.StatusNoContent},
		{http.MethodPost, "/api/containers/abc/resume", "resume", http.StatusNoContent},
		{http.MethodDelete, "/api/containers/abc", "remove", http.StatusNoContent},
	} {
		svc := &fakeContainers{}
		h := newContainersRouter(svc)
		c := loginCookie(t, h)
		rec := doReq(t, h, authed(t, tc.method, tc.path, c))
		if rec.Code != tc.status {
			t.Errorf("%s %s: status = %d, body %s", tc.method, tc.path, rec.Code, rec.Body)
		}
		if svc.gotID != "abc" || svc.gotAction != tc.action {
			t.Errorf("%s %s: called %s(%q)", tc.method, tc.path, svc.gotAction, svc.gotID)
		}

		svc.err = containers.ErrNotFound
		if rec := doReq(t, h, authed(t, tc.method, tc.path, c)); rec.Code != http.StatusNotFound {
			t.Errorf("%s %s not found: status = %d", tc.method, tc.path, rec.Code)
		}
	}
}

func postClone(t *testing.T, path, body string, c *http.Cookie) *http.Request {
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, path, strings.NewReader(body))
	r.AddCookie(&http.Cookie{Name: c.Name, Value: c.Value})
	return r
}

func TestContainersClone(t *testing.T) {
	svc := &fakeContainers{}
	h := newContainersRouter(svc)
	c := loginCookie(t, h)

	rec := doReq(t, h, postClone(t, "/api/containers/abc/clone", `{"name":"dev-2"}`, c))
	if rec.Code != http.StatusCreated {
		t.Fatalf("status = %d, body %s", rec.Code, rec.Body)
	}
	if svc.gotID != "abc" || svc.gotAction != "clone" || svc.gotName != "dev-2" {
		t.Fatalf("called %s(%q, %q)", svc.gotAction, svc.gotID, svc.gotName)
	}
	var got containers.Container
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil || got != sample {
		t.Fatalf("body = %s (%v)", rec.Body, err)
	}

	// The body and the name are optional.
	for _, body := range []string{"", "{}", `{"name":""}`} {
		svc.gotName = "unset"
		rec := doReq(t, h, postClone(t, "/api/containers/abc/clone", body, c))
		if rec.Code != http.StatusCreated || svc.gotName != "" {
			t.Errorf("body %q: status = %d, name = %q", body, rec.Code, svc.gotName)
		}
	}

	for _, body := range []string{"not json", `{"name":1}`, `{"name":"a","memory":1}`, `{} {}`} {
		svc.gotAction = ""
		rec := doReq(t, h, postClone(t, "/api/containers/abc/clone", body, c))
		if rec.Code != http.StatusBadRequest {
			t.Errorf("body %q: status = %d, want 400", body, rec.Code)
		}
		if svc.gotAction != "" {
			t.Errorf("body %q: service called", body)
		}
	}

	for _, tc := range []struct {
		err    error
		status int
		code   string
	}{
		{containers.ErrNotFound, http.StatusNotFound, "container_not_found"},
		{containers.ErrNameConflict, http.StatusConflict, "name_conflict"},
		{containers.ErrInvalidName, http.StatusBadRequest, "invalid_name"},
		{containers.ErrStart, http.StatusBadGateway, "container_start_failed"},
		{errors.New("boom"), http.StatusBadGateway, "docker_error"},
	} {
		svc.err = tc.err
		rec := doReq(t, h, postClone(t, "/api/containers/abc/clone", "", c))
		if rec.Code != tc.status {
			t.Errorf("%v: status = %d, want %d", tc.err, rec.Code, tc.status)
		}
		if code, _ := decodeError(t, rec); code != tc.code {
			t.Errorf("%v: code = %q, want %q", tc.err, code, tc.code)
		}
	}
}
