// Package config loads and validates Termote's configuration from environment
// variables.
package config

import (
	"errors"
	"fmt"
	"math"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/distribution/reference"
)

// Environment variable names.
const (
	EnvUsername        = "TERMOTE_USERNAME"
	EnvPassword        = "TERMOTE_PASSWORD"
	EnvDefaultImage    = "TERMOTE_DEFAULT_IMAGE"
	EnvContainerMemory = "TERMOTE_CONTAINER_MEMORY"
	EnvContainerMemMax = "TERMOTE_CONTAINER_MEMORY_MAX"
	EnvContainerCPUs   = "TERMOTE_CONTAINER_CPUS"
	EnvListenAddr      = "TERMOTE_LISTEN_ADDR"
	EnvStaticDir       = "TERMOTE_STATIC_DIR"
	EnvSessionTTL      = "TERMOTE_SESSION_TTL"
	EnvCookieInsecure  = "TERMOTE_COOKIE_INSECURE"
	EnvTrustProxy      = "TERMOTE_TRUST_PROXY"
	EnvDevCORSOrigin   = "TERMOTE_DEV_CORS_ORIGIN"
	defaultImage       = "ubuntu:24.04"
	defaultListenAddr  = ":8080"
	defaultStaticDir   = "static"

	// Docker's minimums: smaller limits make every container create fail.
	minContainerMemory = 6 << 20
	minContainerCPUs   = 0.01
)

// Config holds the validated runtime configuration.
type Config struct {
	Username     string
	Password     string
	DefaultImage string
	// ContainerMemory is the default memory limit in bytes; 0 means no limit.
	// When only ContainerMemoryMax is set, it defaults to that maximum.
	ContainerMemory int64
	// ContainerMemoryMax is the largest memory limit users may choose, in
	// bytes; 0 means no maximum.
	ContainerMemoryMax int64
	// ContainerCPUs is the default CPU limit; 0 means no limit.
	ContainerCPUs float64
	ListenAddr    string
	StaticDir     string
	// SessionTTL is how long a login session lasts; 0 means the auth default.
	SessionTTL time.Duration
	// CookieSecure sets the Secure attribute on the session cookie. It is on
	// unless TERMOTE_COOKIE_INSECURE is true (local development over HTTP).
	CookieSecure bool
	// TrustProxy takes the client IP from X-Forwarded-For, as set by the
	// reverse proxy in front of Termote.
	TrustProxy bool
	// DevCORSOrigin, when set, is a localhost origin allowed to call the API
	// cross-origin with credentials (for `flutter run -d chrome`).
	DevCORSOrigin string
}

// Load reads the configuration from the process environment.
func Load() (Config, error) {
	return LoadFrom(os.LookupEnv)
}

// LoadFrom reads the configuration using lookup to resolve variables. All
// problems are reported together so the operator can fix them in one go.
func LoadFrom(lookup func(string) (string, bool)) (Config, error) {
	get := func(key, fallback string) string {
		if v, ok := lookup(key); ok && strings.TrimSpace(v) != "" {
			return strings.TrimSpace(v)
		}
		return fallback
	}

	var errs []error

	cfg := Config{
		Username:     get(EnvUsername, ""),
		DefaultImage: get(EnvDefaultImage, defaultImage),
		ListenAddr:   get(EnvListenAddr, defaultListenAddr),
		StaticDir:    get(EnvStaticDir, defaultStaticDir),
	}
	// Passwords are taken verbatim: surrounding spaces may be intentional.
	if v, ok := lookup(EnvPassword); ok {
		cfg.Password = v
	}

	if cfg.Username == "" {
		errs = append(errs, fmt.Errorf("%s is required", EnvUsername))
	}
	if cfg.Password == "" {
		errs = append(errs, fmt.Errorf("%s is required", EnvPassword))
	}

	if _, err := reference.ParseNormalizedNamed(cfg.DefaultImage); err != nil {
		errs = append(errs, fmt.Errorf("%s: invalid image reference %q", EnvDefaultImage, cfg.DefaultImage))
	}

	memOK := true
	parseMem := func(key string) int64 {
		v := get(key, "")
		if v == "" {
			return 0
		}
		mem, err := ParseMemory(v)
		switch {
		case err != nil:
			errs = append(errs, fmt.Errorf("%s: %w", key, err))
			memOK = false
		case mem < minContainerMemory:
			errs = append(errs, fmt.Errorf("%s: %q is below Docker's minimum of 6m", key, v))
			memOK = false
		}
		return mem
	}
	cfg.ContainerMemory = parseMem(EnvContainerMemory)
	cfg.ContainerMemoryMax = parseMem(EnvContainerMemMax)
	if memOK && cfg.ContainerMemoryMax > 0 {
		switch {
		case cfg.ContainerMemory == 0:
			cfg.ContainerMemory = cfg.ContainerMemoryMax
		case cfg.ContainerMemory > cfg.ContainerMemoryMax:
			errs = append(errs, fmt.Errorf("%s must not exceed %s", EnvContainerMemory, EnvContainerMemMax))
		}
	}

	if v := get(EnvContainerCPUs, ""); v != "" {
		cpus, err := strconv.ParseFloat(v, 64)
		switch {
		case err != nil || cpus <= 0 || math.IsInf(cpus, 0) || math.IsNaN(cpus):
			errs = append(errs, fmt.Errorf("%s: invalid value %q, expected a positive number such as 1 or 0.5", EnvContainerCPUs, v))
		case cpus < minContainerCPUs:
			errs = append(errs, fmt.Errorf("%s: %q is below Docker's minimum of 0.01", EnvContainerCPUs, v))
		default:
			cfg.ContainerCPUs = cpus
		}
	}

	if v := get(EnvSessionTTL, ""); v != "" {
		ttl, err := time.ParseDuration(v)
		if err != nil || ttl <= 0 {
			errs = append(errs, fmt.Errorf("%s: invalid value %q, expected a positive duration such as 24h or 30m", EnvSessionTTL, v))
		} else {
			cfg.SessionTTL = ttl
		}
	}

	insecure, err := parseBool(get(EnvCookieInsecure, "false"))
	if err != nil {
		errs = append(errs, fmt.Errorf("%s: %w", EnvCookieInsecure, err))
	}
	cfg.CookieSecure = !insecure

	cfg.TrustProxy, err = parseBool(get(EnvTrustProxy, "false"))
	if err != nil {
		errs = append(errs, fmt.Errorf("%s: %w", EnvTrustProxy, err))
	}

	if v := get(EnvDevCORSOrigin, ""); v != "" {
		origin, err := ParseLocalOrigin(v)
		if err != nil {
			errs = append(errs, fmt.Errorf("%s: %w", EnvDevCORSOrigin, err))
		}
		cfg.DevCORSOrigin = origin
	}

	if err := errors.Join(errs...); err != nil {
		return Config{}, fmt.Errorf("invalid configuration:\n%w", err)
	}
	return cfg, nil
}

// ParseMemory parses a Docker-style memory size such as "512m", "1g" or
// "1048576" (bytes) into a number of bytes.
func ParseMemory(raw string) (int64, error) {
	s := strings.ToLower(strings.TrimSpace(raw))
	s = strings.TrimSuffix(s, "b")
	if s == "" {
		return 0, fmt.Errorf("invalid value, expected a size such as 512m or 1g")
	}

	mult := int64(1)
	switch s[len(s)-1] {
	case 'k':
		mult = 1 << 10
	case 'm':
		mult = 1 << 20
	case 'g':
		mult = 1 << 30
	case 't':
		mult = 1 << 40
	}
	if mult != 1 {
		s = s[:len(s)-1]
	}

	n, err := strconv.ParseFloat(s, 64)
	if err != nil || n <= 0 || math.IsInf(n, 0) || math.IsNaN(n) {
		return 0, fmt.Errorf("invalid value %q, expected a size such as 512m or 1g", raw)
	}
	bytes := n * float64(mult)
	if bytes < 1 {
		return 0, fmt.Errorf("value %q must be at least one byte", raw)
	}
	if bytes >= 0x1p63 {
		return 0, fmt.Errorf("value %q is too large", raw)
	}
	return int64(bytes), nil
}

func parseBool(v string) (bool, error) {
	b, err := strconv.ParseBool(v)
	if err != nil {
		return false, fmt.Errorf("invalid value %q, expected true or false", v)
	}
	return b, nil
}

// ParseLocalOrigin validates a dev-mode origin such as
// "http://localhost:3000". Only loopback hosts are accepted so the dev CORS
// setting cannot open the API to other sites. The result is normalized to
// lowercase scheme://host[:port], without the scheme's default port.
func ParseLocalOrigin(raw string) (string, error) {
	u, err := url.Parse(raw)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" ||
		(u.Path != "" && u.Path != "/") || u.RawQuery != "" || u.Fragment != "" || u.User != nil {
		return "", fmt.Errorf("invalid value %q, expected an origin such as http://localhost:3000", raw)
	}
	switch strings.ToLower(u.Hostname()) {
	case "localhost", "127.0.0.1", "::1":
	default:
		return "", fmt.Errorf("invalid value %q, only localhost origins are allowed", raw)
	}
	// Browsers omit the scheme's default port from the Origin header.
	scheme, host := strings.ToLower(u.Scheme), strings.ToLower(u.Host)
	if (scheme == "http" && u.Port() == "80") || (scheme == "https" && u.Port() == "443") {
		host = strings.TrimSuffix(host, ":"+u.Port())
	}
	return scheme + "://" + host, nil
}
