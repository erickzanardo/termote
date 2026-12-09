package containers

import (
	"context"
	"errors"
	"io"
	"iter"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	cerrdefs "github.com/containerd/errdefs"
	"github.com/moby/moby/api/types/container"
	"github.com/moby/moby/api/types/jsonstream"
	"github.com/moby/moby/client"
)

// fakeDocker is an in-memory Docker. Unset hooks fall back to the in-memory
// behavior; calls records the operations performed.
type fakeDocker struct {
	mu         sync.Mutex
	containers map[string]*container.InspectResponse
	images     map[string]bool
	networks   map[string]map[string]string
	calls      []string
	nextID     int

	pullErr    error
	pullReqErr error
	onPull     func(context.Context)
	startErr   error
	// exitOnStart makes started containers exit at once, like an image
	// without sleep under Docker\'s init.
	exitOnStart  bool
	createErr    error
	lastList     client.ContainerListOptions
	lastCreate   client.ContainerCreateOptions
	netCreateErr error
}

func newFake() *fakeDocker {
	return &fakeDocker{
		containers: map[string]*container.InspectResponse{},
		images:     map[string]bool{},
		networks:   map[string]map[string]string{},
	}
}

func (f *fakeDocker) record(s string) { f.calls = append(f.calls, s) }

func (f *fakeDocker) find(id string) *container.InspectResponse {
	if c, ok := f.containers[id]; ok {
		return c
	}
	for _, c := range f.containers {
		if strings.TrimPrefix(c.Name, "/") == id {
			return c
		}
	}
	return nil
}

// add inserts a container directly, bypassing Create.
func (f *fakeDocker) add(id, name, image string, labels map[string]string, state container.ContainerState) {
	f.containers[id] = &container.InspectResponse{
		ID:      id,
		Name:    "/" + name,
		Created: "2026-01-02T03:04:05.123456789Z",
		State:   &container.State{Status: state},
		Config:  &container.Config{Image: image, Labels: labels},
	}
}

func (f *fakeDocker) ContainerList(_ context.Context, opts client.ContainerListOptions) (client.ContainerListResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("list")
	f.lastList = opts
	var res client.ContainerListResult
	for _, c := range f.containers {
		// Like the daemon, only the filter decides what is returned; the fake
		// ignores it so the service's own check is exercised.
		res.Items = append(res.Items, container.Summary{
			ID:      c.ID,
			Names:   []string{c.Name},
			Image:   c.Config.Image,
			Labels:  c.Config.Labels,
			State:   c.State.Status,
			Created: 1767323045,
		})
	}
	slices.SortFunc(res.Items, func(a, b container.Summary) int { return strings.Compare(a.ID, b.ID) })
	return res, nil
}

func (f *fakeDocker) ContainerInspect(_ context.Context, id string, _ client.ContainerInspectOptions) (client.ContainerInspectResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("inspect " + id)
	if id == "ambiguous" {
		return client.ContainerInspectResult{}, cerrdefs.ErrInvalidArgument.WithMessage("multiple IDs found with provided prefix")
	}
	c := f.find(id)
	if c == nil {
		return client.ContainerInspectResult{}, cerrdefs.ErrNotFound
	}
	return client.ContainerInspectResult{Container: *c}, nil
}

func (f *fakeDocker) ContainerCreate(_ context.Context, opts client.ContainerCreateOptions) (client.ContainerCreateResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("create " + opts.Name)
	f.lastCreate = opts
	if f.createErr != nil {
		return client.ContainerCreateResult{}, f.createErr
	}
	if f.find(opts.Name) != nil {
		return client.ContainerCreateResult{}, cerrdefs.ErrConflict.WithMessage("name in use")
	}
	f.nextID++
	id := strings.Repeat(string(rune('a'+f.nextID)), 12)
	f.add(id, opts.Name, opts.Config.Image, opts.Config.Labels, container.StateCreated)
	return client.ContainerCreateResult{ID: id}, nil
}

func (f *fakeDocker) ContainerStart(_ context.Context, id string, _ client.ContainerStartOptions) (client.ContainerStartResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("start " + id)
	if f.startErr != nil {
		return client.ContainerStartResult{}, f.startErr
	}
	c := f.find(id)
	if c == nil {
		return client.ContainerStartResult{}, cerrdefs.ErrNotFound
	}
	c.State.Status = container.StateRunning
	if f.exitOnStart {
		c.State.Status = container.StateExited
	}
	return client.ContainerStartResult{}, nil
}

func (f *fakeDocker) ContainerStop(_ context.Context, id string, _ client.ContainerStopOptions) (client.ContainerStopResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("stop " + id)
	c := f.find(id)
	if c == nil {
		return client.ContainerStopResult{}, cerrdefs.ErrNotFound
	}
	c.State.Status = container.StateExited
	return client.ContainerStopResult{}, nil
}

func (f *fakeDocker) ContainerUnpause(_ context.Context, id string, _ client.ContainerUnpauseOptions) (client.ContainerUnpauseResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("unpause " + id)
	c := f.find(id)
	if c == nil {
		return client.ContainerUnpauseResult{}, cerrdefs.ErrNotFound
	}
	c.State.Paused = false
	c.State.Status = container.StateRunning
	return client.ContainerUnpauseResult{}, nil
}

func (f *fakeDocker) ContainerRemove(_ context.Context, id string, opts client.ContainerRemoveOptions) (client.ContainerRemoveResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if !opts.Force || !opts.RemoveVolumes {
		return client.ContainerRemoveResult{}, errors.New("fake: remove must force and remove volumes")
	}
	f.record("remove " + id)
	c := f.find(id)
	if c == nil {
		return client.ContainerRemoveResult{}, cerrdefs.ErrNotFound
	}
	delete(f.containers, c.ID)
	return client.ContainerRemoveResult{}, nil
}

func (f *fakeDocker) ImageInspect(_ context.Context, image string, _ ...client.ImageInspectOption) (client.ImageInspectResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("image-inspect " + image)
	if !f.images[image] {
		return client.ImageInspectResult{}, cerrdefs.ErrNotFound
	}
	return client.ImageInspectResult{}, nil
}

func (f *fakeDocker) ImagePull(ctx context.Context, image string, _ client.ImagePullOptions) (client.ImagePullResponse, error) {
	if f.onPull != nil {
		f.onPull(ctx)
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("pull " + image)
	if f.pullReqErr != nil {
		return nil, f.pullReqErr
	}
	if f.pullErr == nil {
		f.images[image] = true
	}
	return &fakePull{err: f.pullErr}, nil
}

func (f *fakeDocker) NetworkInspect(_ context.Context, name string, _ client.NetworkInspectOptions) (client.NetworkInspectResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("network-inspect " + name)
	if _, ok := f.networks[name]; !ok {
		return client.NetworkInspectResult{}, cerrdefs.ErrNotFound
	}
	return client.NetworkInspectResult{}, nil
}

func (f *fakeDocker) NetworkCreate(_ context.Context, name string, opts client.NetworkCreateOptions) (client.NetworkCreateResult, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.record("network-create " + name + " " + opts.Driver)
	if f.netCreateErr != nil {
		return client.NetworkCreateResult{}, f.netCreateErr
	}
	f.networks[name] = opts.Labels
	return client.NetworkCreateResult{}, nil
}

// fakePull is an ImagePullResponse whose Wait returns err.
type fakePull struct {
	err error
}

func (p *fakePull) Read([]byte) (int, error) { return 0, io.EOF }
func (p *fakePull) Close() error             { return nil }
func (p *fakePull) JSONMessages(context.Context) iter.Seq2[jsonstream.Message, error] {
	return func(func(jsonstream.Message, error) bool) {}
}
func (p *fakePull) Wait(context.Context) error { return p.err }

var managed = map[string]string{ManagedLabel: "true"}

func newService(f *fakeDocker) *Service {
	return New(Options{Docker: f, DefaultImage: "ubuntu:24.04", Memory: 512 << 20, CPUs: 1.5})
}

func TestListOnlyManaged(t *testing.T) {
	f := newFake()
	f.add("aaa", "dev", "ubuntu:24.04", managed, container.StateRunning)
	f.add("bbb", "old", "alpine", managed, container.StateExited)
	f.add("ccc", "paused", "alpine", managed, container.StatePaused)
	f.add("ddd", "foreign", "postgres", map[string]string{"other": "x"}, container.StateRunning)
	f.add("eee", "spoof", "postgres", map[string]string{ManagedLabel: "false"}, container.StateRunning)

	got, err := newService(f).List(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	created := time.Unix(1767323045, 0).UTC()
	want := []Container{
		{ID: "aaa", Name: "dev", Image: "ubuntu:24.04", Status: "running", Created: created},
		{ID: "bbb", Name: "old", Image: "alpine", Status: "stopped", Created: created},
		{ID: "ccc", Name: "paused", Image: "alpine", Status: "paused", Created: created},
	}
	if !slices.Equal(got, want) {
		t.Fatalf("List() =\n%+v\nwant\n%+v", got, want)
	}
	if v := f.lastList.Filters["label"]; !v[ManagedLabel+"=true"] {
		t.Fatalf("list filters = %v, want label filter", f.lastList.Filters)
	}
	if !f.lastList.All {
		t.Fatal("list must include stopped containers")
	}
}

func TestListEmptyIsNotNil(t *testing.T) {
	got, err := newService(newFake()).List(t.Context())
	if err != nil || got == nil {
		t.Fatalf("List() = %#v, %v; want empty non-nil slice (encodes as [])", got, err)
	}
}

func TestCreate(t *testing.T) {
	f := newFake()
	svc := newService(f)

	c, err := svc.Create(t.Context(), "dev-box", "")
	if err != nil {
		t.Fatal(err)
	}
	if c.Name != "dev-box" || c.Image != "ubuntu:24.04" || c.Status != StatusRunning {
		t.Fatalf("Create() = %+v", c)
	}
	if want := time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC); !c.Created.Equal(want) {
		t.Fatalf("created = %v, want %v", c.Created, want)
	}

	wantCalls := []string{
		"image-inspect ubuntu:24.04",
		"pull ubuntu:24.04",
		"network-inspect " + WorkloadsNetwork,
		"network-create " + WorkloadsNetwork + " bridge",
		"create dev-box",
	}
	if !slices.Equal(f.calls[:len(wantCalls)], wantCalls) {
		t.Fatalf("calls = %q", f.calls)
	}
	if f.networks[WorkloadsNetwork][ManagedLabel] != "true" {
		t.Fatal("network not labeled as managed")
	}

	opts := f.lastCreate
	if !slices.Equal(opts.Config.Entrypoint, []string{"sleep", "infinity"}) || len(opts.Config.Cmd) != 0 {
		t.Fatalf("entrypoint = %q, cmd = %q; want entrypoint sleep infinity and no cmd", opts.Config.Entrypoint, opts.Config.Cmd)
	}
	if opts.Config.Labels[ManagedLabel] != "true" {
		t.Fatal("container not labeled as managed")
	}
	hc := opts.HostConfig
	if hc.Init == nil || !*hc.Init {
		t.Fatal("init not enabled")
	}
	if hc.NetworkMode != WorkloadsNetwork {
		t.Fatalf("network = %q", hc.NetworkMode)
	}
	if hc.Memory != 512<<20 || hc.NanoCPUs != 1_500_000_000 {
		t.Fatalf("resources = memory %d, nanoCPUs %d", hc.Memory, hc.NanoCPUs)
	}

	// A second create reuses the image and network.
	f.calls = nil
	if _, err := svc.Create(t.Context(), "other", "ubuntu:24.04"); err != nil {
		t.Fatal(err)
	}
	for _, call := range f.calls {
		if strings.HasPrefix(call, "pull") || strings.HasPrefix(call, "network-create") {
			t.Fatalf("unexpected %q on second create", call)
		}
	}
}

func TestCreateNoLimits(t *testing.T) {
	f := newFake()
	if _, err := New(Options{Docker: f, DefaultImage: "alpine"}).Create(t.Context(), "dev", ""); err != nil {
		t.Fatal(err)
	}
	if r := f.lastCreate.HostConfig.Resources; r.Memory != 0 || r.NanoCPUs != 0 {
		t.Fatalf("resources = %+v, want none", r)
	}
}

func TestCreateNetworkRace(t *testing.T) {
	f := newFake()
	f.netCreateErr = cerrdefs.ErrConflict
	if _, err := newService(f).Create(t.Context(), "dev", ""); err != nil {
		t.Fatalf("Create() = %v, want success when the network already exists", err)
	}

	f = newFake()
	f.netCreateErr = errors.New("boom")
	if _, err := newService(f).Create(t.Context(), "dev", ""); err == nil {
		t.Fatal("Create() succeeded despite network failure")
	}
}

func TestCreateValidation(t *testing.T) {
	for _, name := range []string{"", "a", "-dev", ".dev", "has space", "slash/name", "../x", strings.Repeat("a", 64), "ünï"} {
		f := newFake()
		_, err := newService(f).Create(t.Context(), name, "")
		if !errors.Is(err, ErrInvalidName) {
			t.Errorf("Create(%q) error = %v, want ErrInvalidName", name, err)
		}
		if len(f.calls) != 0 {
			t.Errorf("Create(%q) called docker: %q", name, f.calls)
		}
	}
	for _, name := range []string{"dev", "My_box.1-2", strings.Repeat("a", 63)} {
		if !ValidName(name) {
			t.Errorf("ValidName(%q) = false", name)
		}
	}

	for _, image := range []string{"UPPER", "bad image", "foo::bar"} {
		_, err := newService(newFake()).Create(t.Context(), "dev", image)
		if !errors.Is(err, ErrInvalidImage) {
			t.Errorf("Create(image %q) error = %v, want ErrInvalidImage", image, err)
		}
	}
}

func TestCreateConflict(t *testing.T) {
	f := newFake()
	f.images["ubuntu:24.04"] = true
	f.add("aaa", "dev", "ubuntu:24.04", managed, container.StateRunning)

	_, err := newService(f).Create(t.Context(), "dev", "")
	if !errors.Is(err, ErrNameConflict) {
		t.Fatalf("error = %v, want ErrNameConflict", err)
	}
}

func TestCreatePullFailure(t *testing.T) {
	for _, tc := range []struct {
		pullErr error
		want    error
	}{
		{errors.New("registry unreachable"), ErrImagePull},
		{cerrdefs.ErrNotFound.WithMessage("manifest unknown"), ErrImageNotFound},
		{cerrdefs.ErrUnauthenticated, ErrImageNotFound},
		{cerrdefs.ErrPermissionDenied, ErrImageNotFound},
	} {
		f := newFake()
		f.pullErr = tc.pullErr

		_, err := newService(f).Create(t.Context(), "dev", "nope:latest")
		if !errors.Is(err, tc.want) {
			t.Fatalf("%v: error = %v, want %v", tc.pullErr, err, tc.want)
		}
		var ie *ImageError
		if !errors.As(err, &ie) || ie.Image != "nope:latest" {
			t.Fatalf("%v: error = %v, want *ImageError for nope:latest", tc.pullErr, err)
		}
		if !strings.Contains(err.Error(), `"nope:latest"`) {
			t.Fatalf("error message %q does not name the image", err)
		}
		if slices.ContainsFunc(f.calls, func(c string) bool { return strings.HasPrefix(c, "create") }) {
			t.Fatalf("%v: container created after failed pull", tc.pullErr)
		}
	}
}

func TestCreatePullRequestError(t *testing.T) {
	f := newFake()
	f.pullReqErr = cerrdefs.ErrNotFound

	_, err := newService(f).Create(t.Context(), "dev", "nope:latest")
	if !errors.Is(err, ErrImageNotFound) {
		t.Fatalf("error = %v, want ErrImageNotFound", err)
	}
}

func TestCreatePullOutlivesRequest(t *testing.T) {
	f := newFake()
	ctx, cancel := context.WithCancel(t.Context())
	f.onPull = func(pullCtx context.Context) {
		cancel()
		if pullCtx.Err() != nil {
			t.Error("pull canceled with the request")
		}
	}

	_, _ = newService(f).Create(ctx, "dev", "ubuntu:24.04")
	if !f.images["ubuntu:24.04"] {
		t.Fatal("image not pulled")
	}
}

func TestCreateStartFailureCleansUp(t *testing.T) {
	f := newFake()
	f.startErr = errors.New("cannot start")

	if _, err := newService(f).Create(t.Context(), "dev", ""); !errors.Is(err, ErrStart) {
		t.Fatalf("Create() error = %v, want ErrStart", err)
	}
	if len(f.containers) != 0 {
		t.Fatalf("containers left behind: %v", f.containers)
	}
}

func TestCreateExitedRightAfterStart(t *testing.T) {
	f := newFake()
	f.exitOnStart = true

	if _, err := newService(f).Create(t.Context(), "dev", ""); !errors.Is(err, ErrStart) {
		t.Fatalf("Create() error = %v, want ErrStart", err)
	}
	if len(f.containers) != 0 {
		t.Fatalf("containers left behind: %v", f.containers)
	}
}

func TestCreateOtherError(t *testing.T) {
	f := newFake()
	f.createErr = errors.New("daemon exploded")
	_, err := newService(f).Create(t.Context(), "dev", "")
	if err == nil || errors.Is(err, ErrNameConflict) {
		t.Fatalf("error = %v", err)
	}
}

func TestLifecycle(t *testing.T) {
	f := newFake()
	svc := newService(f)
	c, err := svc.Create(t.Context(), "dev", "")
	if err != nil {
		t.Fatal(err)
	}

	if err := svc.Pause(t.Context(), c.ID); err != nil {
		t.Fatal(err)
	}
	if got, err := svc.Get(t.Context(), c.ID); err != nil || got.Status != StatusStopped {
		t.Fatalf("after Pause: %+v, %v", got, err)
	}
	if err := svc.Resume(t.Context(), "dev"); err != nil { // by name
		t.Fatal(err)
	}
	if got, err := svc.Get(t.Context(), c.ID); err != nil || got.Status != StatusRunning {
		t.Fatalf("after Resume: %+v, %v", got, err)
	}
	if err := svc.Remove(t.Context(), c.ID); err != nil {
		t.Fatal(err)
	}
	if len(f.containers) != 0 {
		t.Fatal("container not removed")
	}
	if err := svc.Pause(t.Context(), c.ID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("Pause() after remove = %v, want ErrNotFound", err)
	}
}

func TestResumeUnpausesFrozenContainer(t *testing.T) {
	f := newFake()
	f.add("aaa", "dev", "alpine", managed, container.StatePaused)
	f.containers["aaa"].State.Paused = true

	if err := newService(f).Resume(t.Context(), "aaa"); err != nil {
		t.Fatal(err)
	}
	if f.containers["aaa"].State.Status != container.StateRunning {
		t.Fatal("container not running after Resume")
	}
	if slices.Contains(f.calls, "start aaa") || !slices.Contains(f.calls, "unpause aaa") {
		t.Fatalf("calls = %q, want unpause and no start", f.calls)
	}
}

func TestActionsRefuseUnmanaged(t *testing.T) {
	f := newFake()
	f.add("foreign", "db", "postgres", nil, container.StateRunning)
	f.add("spoof", "spoof", "postgres", map[string]string{ManagedLabel: "yes"}, container.StateRunning)
	f.containers["noconfig"] = &container.InspectResponse{ID: "noconfig", State: &container.State{Status: container.StateRunning}}
	svc := newService(f)

	for _, id := range []string{"foreign", "db", "spoof", "noconfig", "missing", "ambiguous", "../x", "a/b", ""} {
		f.calls = nil
		if err := svc.Pause(t.Context(), id); !errors.Is(err, ErrNotFound) {
			t.Errorf("Pause(%q) = %v, want ErrNotFound", id, err)
		}
		if err := svc.Resume(t.Context(), id); !errors.Is(err, ErrNotFound) {
			t.Errorf("Resume(%q) = %v, want ErrNotFound", id, err)
		}
		if err := svc.Remove(t.Context(), id); !errors.Is(err, ErrNotFound) {
			t.Errorf("Remove(%q) = %v, want ErrNotFound", id, err)
		}
		for _, call := range f.calls {
			if !strings.HasPrefix(call, "inspect ") {
				t.Errorf("%q: unexpected docker call %q", id, call)
			}
		}
	}
	if len(f.containers) != 3 || f.containers["foreign"].State.Status != container.StateRunning {
		t.Fatal("unmanaged containers were modified")
	}
}

func TestStatus(t *testing.T) {
	cases := map[container.ContainerState]string{
		container.StateRunning:    "running",
		container.StateCreated:    "stopped",
		container.StateExited:     "stopped",
		container.StatePaused:     "paused",
		container.StateRestarting: "restarting",
		container.StateDead:       "dead",
	}
	for in, want := range cases {
		if got := status(in); got != want {
			t.Errorf("status(%q) = %q, want %q", in, got, want)
		}
	}
}
