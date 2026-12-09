package auth

import (
	"sync"
	"testing"
	"time"
)

type fakeClock struct {
	mu sync.Mutex
	t  time.Time
}

func newFakeClock() *fakeClock { return &fakeClock{t: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)} }

func (c *fakeClock) Now() time.Time {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.t
}

func (c *fakeClock) Advance(d time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.t = c.t.Add(d)
}

func TestStoreCreateGetDelete(t *testing.T) {
	clock := newFakeClock()
	s := NewStore(time.Hour, clock.Now)

	sess, err := s.Create("admin")
	if err != nil {
		t.Fatal(err)
	}
	if len(sess.ID) < 40 {
		t.Fatalf("session id %q looks too short", sess.ID)
	}
	if sess.Username != "admin" || !sess.ExpiresAt.Equal(clock.Now().Add(time.Hour)) {
		t.Fatalf("unexpected session %+v", sess)
	}

	got, ok := s.Get(sess.ID)
	if !ok || got != sess {
		t.Fatalf("Get = %+v, %v", got, ok)
	}

	s.Delete(sess.ID)
	if _, ok := s.Get(sess.ID); ok {
		t.Fatal("session still present after Delete")
	}
	s.Delete("missing") // no-op
}

func TestStoreUniqueIDs(t *testing.T) {
	s := NewStore(time.Hour, nil)
	seen := map[string]bool{}
	for range 100 {
		sess, err := s.Create("admin")
		if err != nil {
			t.Fatal(err)
		}
		if seen[sess.ID] {
			t.Fatalf("duplicate id %q", sess.ID)
		}
		seen[sess.ID] = true
	}
}

func TestStoreExpiry(t *testing.T) {
	clock := newFakeClock()
	s := NewStore(time.Hour, clock.Now)
	sess, _ := s.Create("admin")

	clock.Advance(time.Hour - time.Second)
	if _, ok := s.Get(sess.ID); !ok {
		t.Fatal("session expired too early")
	}
	clock.Advance(time.Second)
	if _, ok := s.Get(sess.ID); ok {
		t.Fatal("session still valid at expiry")
	}
	if s.Len() != 0 {
		t.Fatal("expired session not removed on Get")
	}
}

func TestStorePrunesExpiredOnCreate(t *testing.T) {
	clock := newFakeClock()
	s := NewStore(time.Minute, clock.Now)
	for range 3 {
		_, _ = s.Create("admin")
	}
	clock.Advance(time.Minute)
	_, _ = s.Create("admin")
	if s.Len() != 1 {
		t.Fatalf("Len = %d, want 1", s.Len())
	}
}

func TestLimiter(t *testing.T) {
	clock := newFakeClock()
	l := NewLimiter(10*time.Second, 3, clock.Now)

	for i := range 3 {
		if ok, _ := l.Allow("a"); !ok {
			t.Fatalf("request %d denied within burst", i)
		}
	}
	ok, wait := l.Allow("a")
	if ok || wait != 10*time.Second {
		t.Fatalf("Allow after burst = %v, %v; want false, 10s", ok, wait)
	}
	if ok, _ := l.Allow("b"); !ok {
		t.Fatal("keys must be independent")
	}

	clock.Advance(4 * time.Second)
	if _, wait := l.Allow("a"); wait != 6*time.Second {
		t.Fatalf("wait = %v, want 6s", wait)
	}
	clock.Advance(6 * time.Second)
	if ok, _ := l.Allow("a"); !ok {
		t.Fatal("token not refilled")
	}
	if ok, _ := l.Allow("a"); ok {
		t.Fatal("only one token should have been refilled")
	}
}

func TestLimiterSweepsIdleBuckets(t *testing.T) {
	clock := newFakeClock()
	l := NewLimiter(time.Second, 2, clock.Now)
	for _, k := range []string{"a", "b", "c"} {
		l.Allow(k)
	}
	clock.Advance(time.Minute)
	l.Allow("d")
	l.mu.Lock()
	n := len(l.buckets)
	l.mu.Unlock()
	if n != 1 {
		t.Fatalf("buckets = %d, want 1", n)
	}
}
