// Package containers manages the Docker containers Termote creates.
//
// Every container Termote creates carries the ManagedLabel. All operations
// check for it, so the service never touches containers it did not create.
package containers

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	cerrdefs "github.com/containerd/errdefs"
	"github.com/distribution/reference"
	"github.com/moby/moby/api/types/container"
	"github.com/moby/moby/api/types/network"
	"github.com/moby/moby/client"
)

const (
	// ManagedLabel marks containers (and the workloads network) created by
	// Termote.
	ManagedLabel = "termote.managed"
	// WorkloadsNetwork is the network containers are attached to, isolated
	// from the network the Termote server itself runs on.
	WorkloadsNetwork = "termote-workloads"
)

// ImageError is returned when an image cannot be pulled. It wraps
// ErrImageNotFound or ErrImagePull.
type ImageError struct {
	Image string
	Err   error
}

func (e *ImageError) Error() string { return fmt.Sprintf("image %q: %v", e.Image, e.Err) }

// Unwrap returns the underlying error.
func (e *ImageError) Unwrap() error { return e.Err }

// cloneImageRepo prefixes the repository of the images clones are created
// from: termote-clone/<name>:<timestamp>.
const cloneImageRepo = "termote-clone/"

// cloneTimeout bounds a clone. Clones are detached from the request: Docker
// finishes a commit even when its client is gone, so carrying on (or cleaning
// up) is the only way not to leave a stray image behind.
const cloneTimeout = 30 * time.Minute

// lateImageDelays are the waits between the attempts to remove the image of a
// commit cut short by cloneTimeout, which Docker may still complete later.
var lateImageDelays = []time.Duration{time.Minute, 5 * time.Minute, 15 * time.Minute, time.Hour}

// pullTimeout bounds an image pull. Pulls are detached from the request, so a
// client that gives up on a slow create does not waste a partial download:
// the image is then ready when the user tries again.
const pullTimeout = 30 * time.Minute

// Status values reported for containers.
const (
	StatusRunning = "running"
	StatusStopped = "stopped"
)

// Errors returned by the Service. Any other error is a Docker failure.
var (
	ErrNotFound     = errors.New("container not found")
	ErrNameConflict = errors.New("a container with this name already exists")
	ErrInvalidName  = errors.New("invalid container name: use 2-63 letters, digits, '_', '.' or '-', starting with a letter or digit")
	ErrInvalidImage = errors.New("invalid image reference")
	// ErrInvalidMemory is returned, wrapped with the reason, for a memory
	// limit below Docker's minimum or above the configured maximum.
	ErrInvalidMemory = errors.New("invalid memory limit")
	// ErrImageNotFound wraps pull failures where the registry reports that
	// the image does not exist or refuses access to it: the user's mistake.
	// Errors wrapping it are *ImageError.
	ErrImageNotFound = errors.New("image not found")
	// ErrImagePull wraps other failures to pull a missing image, such as
	// registry or network errors. Errors wrapping it are *ImageError.
	ErrImagePull = errors.New("pull image")
	// ErrStart wraps failures to start a newly created container, most often
	// because the image has no sleep binary.
	ErrStart = errors.New("start container")
)

// Docker is the subset of the Docker client the Service uses. *client.Client
// implements it; tests provide a fake.
type Docker interface {
	ContainerList(ctx context.Context, options client.ContainerListOptions) (client.ContainerListResult, error)
	ContainerInspect(ctx context.Context, containerID string, options client.ContainerInspectOptions) (client.ContainerInspectResult, error)
	ContainerCreate(ctx context.Context, options client.ContainerCreateOptions) (client.ContainerCreateResult, error)
	ContainerStart(ctx context.Context, containerID string, options client.ContainerStartOptions) (client.ContainerStartResult, error)
	ContainerStop(ctx context.Context, containerID string, options client.ContainerStopOptions) (client.ContainerStopResult, error)
	ContainerUnpause(ctx context.Context, containerID string, options client.ContainerUnpauseOptions) (client.ContainerUnpauseResult, error)
	ContainerRemove(ctx context.Context, containerID string, options client.ContainerRemoveOptions) (client.ContainerRemoveResult, error)
	ContainerUpdate(ctx context.Context, containerID string, options client.ContainerUpdateOptions) (client.ContainerUpdateResult, error)
	ContainerCommit(ctx context.Context, containerID string, options client.ContainerCommitOptions) (client.ContainerCommitResult, error)
	ImageInspect(ctx context.Context, imageID string, inspectOpts ...client.ImageInspectOption) (client.ImageInspectResult, error)
	ImagePull(ctx context.Context, refStr string, options client.ImagePullOptions) (client.ImagePullResponse, error)
	ImageRemove(ctx context.Context, imageID string, options client.ImageRemoveOptions) (client.ImageRemoveResult, error)
	NetworkInspect(ctx context.Context, networkID string, options client.NetworkInspectOptions) (client.NetworkInspectResult, error)
	NetworkCreate(ctx context.Context, name string, options client.NetworkCreateOptions) (client.NetworkCreateResult, error)
}

var _ Docker = (*client.Client)(nil)

// Container is a managed container as exposed by the API.
type Container struct {
	ID      string    `json:"id"`
	Name    string    `json:"name"`
	Image   string    `json:"image"`
	Status  string    `json:"status"`
	Created time.Time `json:"createdAt"`
	// Memory is the memory limit in bytes; 0 means unlimited.
	Memory int64 `json:"memory"`
}

// MinMemory is Docker's minimum memory limit.
const MinMemory = 6 << 20

// MemoryLimits are the memory limits users may choose from, in bytes.
type MemoryLimits struct {
	// Default applies when a container is created without a memory limit;
	// 0 means unlimited.
	Default int64 `json:"default"`
	// Min is the smallest limit accepted.
	Min int64 `json:"min"`
	// Max is the largest limit accepted; 0 means no maximum.
	Max int64 `json:"max"`
}

// Options configures the Service.
type Options struct {
	Docker       Docker
	DefaultImage string
	// Memory is the default memory limit in bytes for new containers; 0
	// means none.
	Memory int64
	// MemoryMax is the largest memory limit accepted; 0 means no maximum.
	MemoryMax int64
	// CPUs is the CPU limit for new containers; 0 means none.
	CPUs   float64
	Logger *slog.Logger
}

// Service manages Termote's containers.
type Service struct {
	docker       Docker
	defaultImage string
	memory       int64
	memoryMax    int64
	nanoCPUs     int64
	logger       *slog.Logger

	cloneTimeout    time.Duration
	lateImageDelays []time.Duration
}

// New returns a Service.
func New(opts Options) *Service {
	logger := opts.Logger
	if logger == nil {
		logger = slog.New(slog.DiscardHandler)
	}
	return &Service{
		docker:       opts.Docker,
		defaultImage: opts.DefaultImage,
		memory:       opts.Memory,
		memoryMax:    opts.MemoryMax,
		nanoCPUs:     int64(opts.CPUs * 1e9),
		logger:       logger,

		cloneTimeout:    cloneTimeout,
		lateImageDelays: lateImageDelays,
	}
}

// nameRE matches the names Docker accepts, capped at 63 characters so a name
// also works as a hostname.
var nameRE = regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,62}$`)

// idRE matches what the API accepts as a container reference in URLs: an ID,
// an ID prefix or a name.
var idRE = regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9_.-]*$`)

// ValidName reports whether name is acceptable for a new container.
func ValidName(name string) bool { return nameRE.MatchString(name) }

// MemoryLimits returns the memory limits users may choose from.
func (s *Service) MemoryLimits() MemoryLimits {
	return MemoryLimits{Default: s.memory, Min: MinMemory, Max: s.memoryMax}
}

// checkMemory returns an error wrapping ErrInvalidMemory unless memory is
// within the accepted limits.
func (s *Service) checkMemory(memory int64) error {
	if memory < MinMemory {
		return fmt.Errorf("%w: the minimum is 6 MiB", ErrInvalidMemory)
	}
	if s.memoryMax > 0 && memory > s.memoryMax {
		return fmt.Errorf("%w: the maximum is %d MiB", ErrInvalidMemory, s.memoryMax>>20)
	}
	return nil
}

// memoryResources sets the memory limit with no swap: MemorySwap counts
// memory plus swap, so setting it equal to Memory leaves no room for swap.
// Setting both also keeps updates working: Docker defaults the swap limit to
// twice the memory limit, and refuses a memory limit above the swap limit.
func memoryResources(memory int64) container.Resources {
	return container.Resources{Memory: memory, MemorySwap: memory}
}

// listInspectLimit bounds the concurrent inspects of a List.
const listInspectLimit = 8

// List returns the managed containers, running or not.
func (s *Service) List(ctx context.Context) ([]Container, error) {
	res, err := s.docker.ContainerList(ctx, client.ContainerListOptions{
		All:     true,
		Filters: make(client.Filters).Add("label", ManagedLabel+"=true"),
	})
	if err != nil {
		return nil, fmt.Errorf("list containers: %w", err)
	}
	items := make([]container.Summary, 0, len(res.Items))
	for _, c := range res.Items {
		// Defense in depth: never report a container without the label, even
		// if the filter were ignored.
		if c.Labels[ManagedLabel] == "true" {
			items = append(items, c)
		}
	}

	// The list has no resource limits: read them from an inspect per
	// container, a few at a time.
	found := make([]*Container, len(items))
	errs := make([]error, len(items))
	sem := make(chan struct{}, listInspectLimit)
	var wg sync.WaitGroup
	for i, c := range items {
		sem <- struct{}{}
		wg.Add(1)
		go func() {
			defer wg.Done()
			defer func() { <-sem }()
			info, err := s.docker.ContainerInspect(ctx, c.ID, client.ContainerInspectOptions{})
			if cerrdefs.IsNotFound(err) {
				return // removed since the list
			}
			if err != nil {
				errs[i] = fmt.Errorf("inspect container: %w", err)
				return
			}
			var name string
			if len(c.Names) > 0 {
				name = strings.TrimPrefix(c.Names[0], "/")
			}
			found[i] = &Container{
				ID:      c.ID,
				Name:    name,
				Image:   c.Image,
				Status:  status(c.State),
				Created: time.Unix(c.Created, 0).UTC(),
				Memory:  memoryOf(info.Container),
			}
		}()
	}
	wg.Wait()
	for _, err := range errs {
		if err != nil {
			return nil, err
		}
	}

	out := make([]Container, 0, len(items))
	for _, c := range found {
		if c != nil {
			out = append(out, *c)
		}
	}
	return out, nil
}

// Get returns the managed container identified by id (an ID, ID prefix or
// name), or ErrNotFound.
func (s *Service) Get(ctx context.Context, id string) (Container, error) {
	info, err := s.inspectManaged(ctx, id)
	if err != nil {
		return Container{}, err
	}
	return fromInspect(info), nil
}

// Create pulls image if needed, then creates and starts a managed container.
// An empty image means the default image, a memory of 0 the default memory
// limit.
func (s *Service) Create(ctx context.Context, name, image string, memory int64) (Container, error) {
	if !ValidName(name) {
		return Container{}, ErrInvalidName
	}
	if image == "" {
		image = s.defaultImage
	}
	if _, err := reference.ParseNormalizedNamed(image); err != nil {
		return Container{}, fmt.Errorf("%w: %q", ErrInvalidImage, image)
	}
	if memory == 0 {
		memory = s.memory
	} else if err := s.checkMemory(memory); err != nil {
		return Container{}, err
	}
	resources := memoryResources(memory)
	resources.NanoCPUs = s.nanoCPUs

	if err := s.ensureImage(ctx, image); err != nil {
		return Container{}, err
	}
	if err := s.ensureNetwork(ctx); err != nil {
		return Container{}, err
	}

	c, err := s.run(ctx, name, image, resources)
	if err != nil {
		return Container{}, err
	}
	s.logger.Info("container created", slog.String("id", c.ID), slog.String("name", name), slog.String("image", image))
	return c, nil
}

// run creates and starts a managed container from image, which must exist.
// A container that fails to start is removed.
func (s *Service) run(ctx context.Context, name, image string, resources container.Resources) (Container, error) {
	init := true
	created, err := s.docker.ContainerCreate(ctx, client.ContainerCreateOptions{
		Name: name,
		Config: &container.Config{
			Image: image,
			// Override the entrypoint, not just the command: with only Cmd
			// set, an image's ENTRYPOINT would get "sleep infinity" as
			// arguments. Setting it also drops the image's CMD.
			Entrypoint: []string{"sleep", "infinity"},
			Labels:     map[string]string{ManagedLabel: "true"},
		},
		// Clone copies a container with docker commit, which skips volumes:
		// if volumes are ever mounted here, Clone must copy them itself.
		HostConfig: &container.HostConfig{
			Init:        &init,
			NetworkMode: container.NetworkMode(WorkloadsNetwork),
			Resources:   resources,
		},
	})
	if err != nil {
		if cerrdefs.IsConflict(err) {
			return Container{}, ErrNameConflict
		}
		return Container{}, fmt.Errorf("create container: %w", err)
	}

	if _, err := s.docker.ContainerStart(ctx, created.ID, client.ContainerStartOptions{}); err != nil {
		s.discard(ctx, created.ID)
		return Container{}, fmt.Errorf("%w: %w", ErrStart, err)
	}

	c, err := s.Get(ctx, created.ID)
	if err != nil {
		return Container{}, err
	}
	// With Init, Docker's init process starts even when the image has no
	// sleep binary, then exits at once. Catch that (best effort: it is
	// usually already visible) instead of reporting a dead container.
	if c.Status != StatusRunning {
		s.discard(ctx, created.ID)
		return Container{}, fmt.Errorf("%w: container is %s right after start", ErrStart, c.Status)
	}
	return c, nil
}

// Clone creates and starts a managed container with a copy of the filesystem
// of the managed container identified by id, running or not. Processes,
// shells and memory are not copied. The copy is a `docker commit` of the
// source into a clone image: a running source is frozen while its files are
// copied, then carries on, so its shells stay connected. The clone keeps the
// source's memory and CPU limits.
//
// An empty name means "<source>-copy", or "<source>-copy-2" and so on when
// taken. Whatever was created is removed when a step fails.
func (s *Service) Clone(ctx context.Context, id, name string) (Container, error) {
	if name != "" && !ValidName(name) {
		return Container{}, ErrInvalidName
	}
	src, err := s.inspectManaged(ctx, id)
	if err != nil {
		return Container{}, err
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), s.cloneTimeout)
	defer cancel()

	// Check the name before the commit, which may be slow. Docker names are
	// shared with unmanaged containers, so all of them count.
	taken, err := s.containerNames(ctx)
	if err != nil {
		return Container{}, err
	}
	srcName := strings.TrimPrefix(src.Name, "/")
	if name == "" {
		name = cloneName(srcName, taken)
	} else if taken[name] {
		return Container{}, ErrNameConflict
	}
	if err := s.ensureNetwork(ctx); err != nil {
		return Container{}, err
	}

	image := cloneImageRepo + imageComponent(name) + ":" + time.Now().UTC().Format("20060102-150405.000000000")
	s.logger.Info("committing container", slog.String("id", src.ID), slog.String("name", srcName), slog.String("image", image))
	start := time.Now()
	// Pause (NoPause false) freezes a running source during the commit so
	// the copy is consistent; Docker unpauses it right after, without a
	// restart. The source's labels carry over to the image; the change
	// makes the managed one explicit.
	if _, err := s.docker.ContainerCommit(ctx, src.ID, client.ContainerCommitOptions{
		Reference: image,
		Comment:   "Termote clone of " + srcName,
		Changes:   []string{"LABEL " + ManagedLabel + "=true"},
	}); err != nil {
		s.discardImage(ctx, image)
		if errors.Is(ctx.Err(), context.DeadlineExceeded) {
			// Docker completes a commit cut short by the timeout anyway,
			// usually after the removal above: retry it in the background.
			go s.discardLateImage(ctx, image)
		}
		return Container{}, s.wrap("commit container", err)
	}
	var size int64
	if res, err := s.docker.ImageInspect(ctx, image); err == nil {
		size = res.Size
	}
	s.logger.Info("container committed", slog.String("id", src.ID), slog.String("image", image),
		slog.Int64("size", size), slog.Duration("duration", time.Since(start)))

	var resources container.Resources
	if src.HostConfig != nil {
		r := src.HostConfig.Resources
		resources = container.Resources{Memory: r.Memory, MemorySwap: r.MemorySwap, NanoCPUs: r.NanoCPUs}
	}
	c, err := s.run(ctx, name, image, resources)
	if err != nil {
		s.discardImage(ctx, image)
		return Container{}, err
	}
	s.logger.Info("container cloned", slog.String("source", src.ID), slog.String("id", c.ID), slog.String("name", name))
	return c, nil
}

// containerNames returns the names of all containers, managed or not.
func (s *Service) containerNames(ctx context.Context) (map[string]bool, error) {
	res, err := s.docker.ContainerList(ctx, client.ContainerListOptions{All: true})
	if err != nil {
		return nil, fmt.Errorf("list containers: %w", err)
	}
	names := map[string]bool{}
	for _, c := range res.Items {
		for _, n := range c.Names {
			names[strings.TrimPrefix(n, "/")] = true
		}
	}
	return names, nil
}

// cloneName returns the default name of a clone of source: "<source>-copy",
// then "<source>-copy-2" and so on, skipping taken names. source is shortened
// when needed to keep the name within 63 characters.
func cloneName(source string, taken map[string]bool) string {
	for i := 1; ; i++ {
		suffix := "-copy"
		if i > 1 {
			suffix += "-" + strconv.Itoa(i)
		}
		base := source
		if maxLen := 63 - len(suffix); len(base) > maxLen {
			base = base[:maxLen]
		}
		if name := base + suffix; !taken[name] {
			return name
		}
	}
}

// imageComponentRE matches runs of characters repository names do not allow.
var imageComponentRE = regexp.MustCompile(`[^a-z0-9]+`)

// imageComponent turns a container name into a valid repository path
// component: lowercase, with runs of other characters replaced by "-".
func imageComponent(name string) string {
	return strings.Trim(imageComponentRE.ReplaceAllString(strings.ToLower(name), "-"), "-")
}

// discardImage removes the image of a failed clone, so it is not left
// behind, and reports whether it removed one. It uses a fresh context: the
// clone's may be what failed.
func (s *Service) discardImage(ctx context.Context, image string) bool {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 30*time.Second)
	defer cancel()
	_, err := s.docker.ImageRemove(ctx, image, client.ImageRemoveOptions{PruneChildren: true})
	if err != nil && !cerrdefs.IsNotFound(err) {
		s.logger.Error("remove image after failed clone", slog.String("image", image), slog.Any("error", err))
	}
	return err == nil
}

// discardLateImage removes the image of a commit cut short by the clone's
// timeout once Docker completes it, trying again after each of
// s.lateImageDelays. If the image does not show up by then, it logs a warning
// naming it. Like discardImage, it ignores the cancellation and deadline of
// ctx, which has already expired.
func (s *Service) discardLateImage(ctx context.Context, image string) {
	for _, d := range s.lateImageDelays {
		time.Sleep(d)
		if s.discardImage(ctx, image) {
			s.logger.Info("image of timed-out clone removed", slog.String("image", image))
			return
		}
	}
	s.logger.Warn("image of timed-out clone may be left behind", slog.String("image", image))
}

// removeCloneImage removes image if it is a Termote clone image that no
// container uses any more. Without force, Docker refuses to remove an image
// that another container (running or not) uses: it is then kept, and removed
// with the last of them. With Docker's classic image store (not containerd),
// an image that the image of a clone of a clone is built on cannot be deleted
// either, but Docker does not refuse: it only removes the tag, and the image
// stays as a dangling <none> image until pruned once the later clone is gone.
func (s *Service) removeCloneImage(ctx context.Context, image string) {
	if !strings.HasPrefix(image, cloneImageRepo) {
		return
	}
	res, err := s.docker.ImageInspect(ctx, image)
	if err != nil {
		if !cerrdefs.IsNotFound(err) {
			s.logger.Warn("inspect clone image", slog.String("image", image), slog.Any("error", err))
		}
		return
	}
	if res.Config == nil || res.Config.Labels[ManagedLabel] != "true" {
		return
	}
	removed, err := s.docker.ImageRemove(ctx, image, client.ImageRemoveOptions{PruneChildren: true})
	deleted := false
	for _, item := range removed.Items {
		deleted = deleted || item.Deleted != ""
	}
	switch {
	case err == nil && deleted:
		s.logger.Info("clone image removed", slog.String("image", image))
	case err == nil:
		s.logger.Info("clone image untagged but kept: a clone of it is built on it", slog.String("image", image))
	case cerrdefs.IsConflict(err):
		s.logger.Info("clone image kept: still in use", slog.String("image", image))
	case !cerrdefs.IsNotFound(err):
		s.logger.Warn("remove clone image", slog.String("image", image), slog.Any("error", err))
	}
}

// discard removes a container that failed to start, so it is not left behind.
// It uses a fresh context: the request's may be what failed.
func (s *Service) discard(ctx context.Context, id string) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 30*time.Second)
	defer cancel()
	if _, err := s.docker.ContainerRemove(ctx, id, removeOptions); err != nil {
		s.logger.Error("remove container after failed start", slog.String("id", id), slog.Any("error", err))
	}
}

// SetMemory changes the memory limit of the managed container identified by
// id, without restarting it: a running container gets the new limit at once,
// a stopped one at its next start. Its filesystem and processes are kept.
//
// A limit below what the container uses makes the kernel reclaim memory, and
// kill processes when it cannot. On cgroup v1, the kernel refuses it instead
// when it cannot reclaim enough, and SetMemory returns ErrInvalidMemory.
func (s *Service) SetMemory(ctx context.Context, id string, memory int64) (Container, error) {
	if err := s.checkMemory(memory); err != nil {
		return Container{}, err
	}
	info, err := s.inspectManaged(ctx, id)
	if err != nil {
		return Container{}, err
	}
	resources := memoryResources(memory)
	res, err := s.docker.ContainerUpdate(ctx, info.ID, client.ContainerUpdateOptions{Resources: &resources})
	if err != nil {
		// cgroup v1 refuses a limit below usage the kernel cannot reclaim:
		// writing memory.limit_in_bytes fails with EBUSY.
		if strings.Contains(err.Error(), "device or resource busy") {
			return Container{}, fmt.Errorf("%w: the container uses more memory than this limit", ErrInvalidMemory)
		}
		return Container{}, s.wrap("update container", err)
	}
	for _, w := range res.Warnings {
		s.logger.Warn("container update", slog.String("id", info.ID), slog.String("warning", w))
	}
	s.logger.Info("container memory changed", slog.String("id", info.ID), slog.Int64("memory", memory))
	return s.Get(ctx, info.ID)
}

// Pause stops the managed container identified by id. Its filesystem is kept.
func (s *Service) Pause(ctx context.Context, id string) error {
	info, err := s.inspectManaged(ctx, id)
	if err != nil {
		return err
	}
	if _, err := s.docker.ContainerStop(ctx, info.ID, client.ContainerStopOptions{}); err != nil {
		return s.wrap("stop container", err)
	}
	return nil
}

// Resume starts the managed container identified by id. A container frozen
// with `docker pause` outside Termote is unpaused instead, since Docker
// refuses to start it.
func (s *Service) Resume(ctx context.Context, id string) error {
	info, err := s.inspectManaged(ctx, id)
	if err != nil {
		return err
	}
	if info.State != nil && info.State.Paused {
		if _, err := s.docker.ContainerUnpause(ctx, info.ID, client.ContainerUnpauseOptions{}); err != nil {
			return s.wrap("unpause container", err)
		}
		return nil
	}
	if _, err := s.docker.ContainerStart(ctx, info.ID, client.ContainerStartOptions{}); err != nil {
		return s.wrap("start container", err)
	}
	return nil
}

// Remove force-removes the managed container identified by id, then its image
// if it is a clone image that no other container uses.
func (s *Service) Remove(ctx context.Context, id string) error {
	info, err := s.inspectManaged(ctx, id)
	if err != nil {
		return err
	}
	if _, err := s.docker.ContainerRemove(ctx, info.ID, removeOptions); err != nil {
		return s.wrap("remove container", err)
	}
	s.logger.Info("container removed", slog.String("id", info.ID))
	s.removeCloneImage(ctx, info.Config.Image)
	return nil
}

// removeOptions force-removes a container along with its anonymous volumes
// (from the image's VOLUME directives), which nothing could clean up later.
// Named volumes are kept.
var removeOptions = client.ContainerRemoveOptions{Force: true, RemoveVolumes: true}

// inspectManaged inspects id and returns ErrNotFound unless it is a container
// carrying the managed label.
func (s *Service) inspectManaged(ctx context.Context, id string) (container.InspectResponse, error) {
	if !idRE.MatchString(id) {
		return container.InspectResponse{}, ErrNotFound
	}
	res, err := s.docker.ContainerInspect(ctx, id, client.ContainerInspectOptions{})
	if err != nil {
		// An ID prefix matching several containers is rejected as ambiguous.
		// Answer 404 like any other miss, without revealing that unmanaged
		// containers share the prefix.
		if cerrdefs.IsInvalidArgument(err) {
			return container.InspectResponse{}, ErrNotFound
		}
		return container.InspectResponse{}, s.wrap("inspect container", err)
	}
	info := res.Container
	if info.Config == nil || info.Config.Labels[ManagedLabel] != "true" {
		return container.InspectResponse{}, ErrNotFound
	}
	return info, nil
}

// wrap maps Docker's not-found errors (the container vanished between
// inspect and the action) to ErrNotFound.
func (s *Service) wrap(op string, err error) error {
	if cerrdefs.IsNotFound(err) {
		return ErrNotFound
	}
	return fmt.Errorf("%s: %w", op, err)
}

func (s *Service) ensureImage(ctx context.Context, image string) error {
	_, err := s.docker.ImageInspect(ctx, image)
	if err == nil {
		return nil
	}
	if !cerrdefs.IsNotFound(err) {
		return fmt.Errorf("inspect image %q: %w", image, err)
	}

	s.logger.Info("pulling image", slog.String("image", image))
	start := time.Now()
	pullCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), pullTimeout)
	defer cancel()
	resp, err := s.docker.ImagePull(pullCtx, image, client.ImagePullOptions{})
	if err != nil {
		return pullError(image, err)
	}
	defer resp.Close()
	if err := resp.Wait(pullCtx); err != nil {
		return pullError(image, err)
	}
	s.logger.Info("image pulled", slog.String("image", image), slog.Duration("duration", time.Since(start)))
	return nil
}

// pullError classifies a pull failure. Docker answers 404 both for unknown
// images and for private ones pulled without credentials.
func pullError(image string, err error) error {
	kind := ErrImagePull
	if cerrdefs.IsNotFound(err) || cerrdefs.IsUnauthorized(err) || cerrdefs.IsPermissionDenied(err) {
		kind = ErrImageNotFound
	}
	return &ImageError{Image: image, Err: fmt.Errorf("%w: %w", kind, err)}
}

// ensureNetwork creates the workloads network if it does not exist. Compose
// declares it but does not create it, since no service joins it.
func (s *Service) ensureNetwork(ctx context.Context) error {
	_, err := s.docker.NetworkInspect(ctx, WorkloadsNetwork, client.NetworkInspectOptions{})
	if err == nil {
		return nil
	}
	if !cerrdefs.IsNotFound(err) {
		return fmt.Errorf("inspect network %s: %w", WorkloadsNetwork, err)
	}
	_, err = s.docker.NetworkCreate(ctx, WorkloadsNetwork, client.NetworkCreateOptions{
		Driver: network.NetworkBridge,
		Labels: map[string]string{ManagedLabel: "true"},
	})
	// Another request may have created it concurrently.
	if err != nil && !cerrdefs.IsConflict(err) {
		return fmt.Errorf("create network %s: %w", WorkloadsNetwork, err)
	}
	if err == nil {
		s.logger.Info("created network", slog.String("network", WorkloadsNetwork))
	}
	return nil
}

func fromInspect(info container.InspectResponse) Container {
	c := Container{
		ID:   info.ID,
		Name: strings.TrimPrefix(info.Name, "/"),
	}
	if info.Config != nil {
		c.Image = info.Config.Image
	}
	if info.State != nil {
		c.Status = status(info.State.Status)
	}
	if t, err := time.Parse(time.RFC3339Nano, info.Created); err == nil {
		c.Created = t.UTC().Truncate(time.Second)
	}
	c.Memory = memoryOf(info)
	return c
}

// memoryOf returns the memory limit of a container; 0 means unlimited.
func memoryOf(info container.InspectResponse) int64 {
	if info.HostConfig == nil {
		return 0
	}
	return info.HostConfig.Memory
}

// status maps Docker's states to the API's: created and exited containers are
// "stopped"; other states are passed through.
func status(s container.ContainerState) string {
	switch s {
	case container.StateRunning:
		return StatusRunning
	case container.StateCreated, container.StateExited:
		return StatusStopped
	default:
		return string(s)
	}
}
