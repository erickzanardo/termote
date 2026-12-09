// Package config loads and validates Termote's configuration from environment
// variables.
package config

import (
	"errors"
	"fmt"
	"math"
	"os"
	"strconv"
	"strings"
)

// Environment variable names.
const (
	EnvUsername        = "TERMOTE_USERNAME"
	EnvPassword        = "TERMOTE_PASSWORD"
	EnvDefaultImage    = "TERMOTE_DEFAULT_IMAGE"
	EnvContainerMemory = "TERMOTE_CONTAINER_MEMORY"
	EnvContainerCPUs   = "TERMOTE_CONTAINER_CPUS"
	EnvListenAddr      = "TERMOTE_LISTEN_ADDR"
	EnvStaticDir       = "TERMOTE_STATIC_DIR"
	defaultImage       = "ubuntu:24.04"
	defaultListenAddr  = ":8080"
	defaultStaticDir   = "static"
)

// Config holds the validated runtime configuration.
type Config struct {
	Username     string
	Password     string
	DefaultImage string
	// ContainerMemory is the default memory limit in bytes; 0 means no limit.
	ContainerMemory int64
	// ContainerCPUs is the default CPU limit; 0 means no limit.
	ContainerCPUs float64
	ListenAddr    string
	StaticDir     string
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

	if v := get(EnvContainerMemory, ""); v != "" {
		mem, err := ParseMemory(v)
		if err != nil {
			errs = append(errs, fmt.Errorf("%s: %w", EnvContainerMemory, err))
		}
		cfg.ContainerMemory = mem
	}

	if v := get(EnvContainerCPUs, ""); v != "" {
		cpus, err := strconv.ParseFloat(v, 64)
		if err != nil || cpus <= 0 || math.IsInf(cpus, 0) || math.IsNaN(cpus) {
			errs = append(errs, fmt.Errorf("%s: invalid value %q, expected a positive number such as 1 or 0.5", EnvContainerCPUs, v))
		} else {
			cfg.ContainerCPUs = cpus
		}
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
