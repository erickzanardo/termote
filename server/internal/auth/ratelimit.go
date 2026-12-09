package auth

import (
	"math"
	"sync"
	"time"
)

// Limiter is a per-key token bucket rate limiter. It is safe for concurrent
// use.
type Limiter struct {
	mu        sync.Mutex
	interval  time.Duration // time to refill one token
	burst     float64
	now       func() time.Time
	buckets   map[string]*bucket
	lastSweep time.Time
}

type bucket struct {
	tokens float64
	last   time.Time
}

// NewLimiter returns a limiter that allows burst requests per key at once and
// then one more every interval. now defaults to time.Now when nil.
func NewLimiter(interval time.Duration, burst int, now func() time.Time) *Limiter {
	if now == nil {
		now = time.Now
	}
	return &Limiter{
		interval:  interval,
		burst:     float64(burst),
		now:       now,
		buckets:   make(map[string]*bucket),
		lastSweep: now(),
	}
}

// Allow consumes a token for key. When none is left it returns false and how
// long to wait before the next token is available.
func (l *Limiter) Allow(key string) (bool, time.Duration) {
	l.mu.Lock()
	defer l.mu.Unlock()

	now := l.now()
	l.sweepLocked(now)

	b, ok := l.buckets[key]
	if !ok {
		b = &bucket{tokens: l.burst, last: now}
		l.buckets[key] = b
	}
	b.refill(now, l.interval, l.burst)

	if b.tokens >= 1 {
		b.tokens--
		return true, 0
	}
	wait := time.Duration(math.Ceil((1 - b.tokens) * float64(l.interval)))
	return false, wait
}

func (b *bucket) refill(now time.Time, interval time.Duration, burst float64) {
	if elapsed := now.Sub(b.last); elapsed > 0 {
		b.tokens = math.Min(burst, b.tokens+float64(elapsed)/float64(interval))
		b.last = now
	}
}

// sweepLocked drops buckets that have refilled completely, since they are
// equivalent to a fresh bucket. It runs at most once per full refill period so
// the map cannot grow without bound.
func (l *Limiter) sweepLocked(now time.Time) {
	period := time.Duration(l.burst) * l.interval
	if now.Sub(l.lastSweep) < period {
		return
	}
	l.lastSweep = now
	for key, b := range l.buckets {
		b.refill(now, l.interval, l.burst)
		if b.tokens >= l.burst {
			delete(l.buckets, key)
		}
	}
}
