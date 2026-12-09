// Package auth implements Termote's single-user authentication: an in-memory
// session store, login/logout/me handlers, a middleware protecting the API,
// login rate limiting and an Origin check for WebSocket upgrades.
package auth

import (
	"crypto/rand"
	"encoding/base64"
	"fmt"
	"sync"
	"time"
)

// sessionIDBytes is the amount of randomness in a session ID (256 bits).
const sessionIDBytes = 32

// Session is an authenticated session.
type Session struct {
	ID        string
	Username  string
	ExpiresAt time.Time
}

// Store keeps sessions in memory. Restarting the server logs everyone out,
// which is acceptable for a single user. It is safe for concurrent use.
type Store struct {
	mu       sync.Mutex
	ttl      time.Duration
	now      func() time.Time
	sessions map[string]Session
}

// NewStore returns a store whose sessions expire ttl after creation. now
// defaults to time.Now when nil.
func NewStore(ttl time.Duration, now func() time.Time) *Store {
	if now == nil {
		now = time.Now
	}
	return &Store{ttl: ttl, now: now, sessions: make(map[string]Session)}
}

// Create starts a new session for username with an opaque random ID.
func (s *Store) Create(username string) (Session, error) {
	buf := make([]byte, sessionIDBytes)
	if _, err := rand.Read(buf); err != nil {
		return Session{}, fmt.Errorf("generate session id: %w", err)
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	s.pruneLocked(now)
	sess := Session{
		ID:        base64.RawURLEncoding.EncodeToString(buf),
		Username:  username,
		ExpiresAt: now.Add(s.ttl),
	}
	s.sessions[sess.ID] = sess
	return sess, nil
}

// Get returns the session with the given ID if it exists and has not expired.
func (s *Store) Get(id string) (Session, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	sess, ok := s.sessions[id]
	if !ok {
		return Session{}, false
	}
	if !s.now().Before(sess.ExpiresAt) {
		delete(s.sessions, id)
		return Session{}, false
	}
	return sess, true
}

// Delete removes the session with the given ID, if any.
func (s *Store) Delete(id string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.sessions, id)
}

// Len returns the number of stored sessions, including expired ones that have
// not been pruned yet.
func (s *Store) Len() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.sessions)
}

func (s *Store) pruneLocked(now time.Time) {
	for id, sess := range s.sessions {
		if !now.Before(sess.ExpiresAt) {
			delete(s.sessions, id)
		}
	}
}
