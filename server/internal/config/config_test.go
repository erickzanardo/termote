package config

import (
	"maps"
	"strings"
	"testing"
	"time"
)

func lookupFrom(env map[string]string) func(string) (string, bool) {
	return func(k string) (string, bool) {
		v, ok := env[k]
		return v, ok
	}
}

func TestLoadFromDefaults(t *testing.T) {
	cfg, err := LoadFrom(lookupFrom(map[string]string{
		EnvUsername: "admin",
		EnvPassword: "secret",
	}))
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := Config{
		Username:     "admin",
		Password:     "secret",
		DefaultImage: "ubuntu:24.04",
		ListenAddr:   ":8080",
		StaticDir:    "static",
		CookieSecure: true,
	}
	if cfg != want {
		t.Fatalf("got %+v, want %+v", cfg, want)
	}
}

func TestLoadFromAllValues(t *testing.T) {
	cfg, err := LoadFrom(lookupFrom(map[string]string{
		EnvUsername:        " admin ",
		EnvPassword:        " pass ",
		EnvDefaultImage:    "debian:12",
		EnvContainerMemory: "1g",
		EnvContainerMemMax: "4g",
		EnvContainerCPUs:   "0.5",
		EnvListenAddr:      "127.0.0.1:9000",
		EnvStaticDir:       "/srv/web",
		EnvSessionTTL:      "2h",
		EnvCookieInsecure:  "true",
		EnvTrustProxy:      "1",
		EnvDevCORSOrigin:   "http://LocalHost:3000/",
	}))
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := Config{
		Username:           "admin",
		Password:           " pass ",
		DefaultImage:       "debian:12",
		ContainerMemory:    1 << 30,
		ContainerMemoryMax: 4 << 30,
		ContainerCPUs:      0.5,
		ListenAddr:         "127.0.0.1:9000",
		StaticDir:          "/srv/web",
		SessionTTL:         2 * time.Hour,
		CookieSecure:       false,
		TrustProxy:         true,
		DevCORSOrigin:      "http://localhost:3000",
	}
	if cfg != want {
		t.Fatalf("got %+v, want %+v", cfg, want)
	}
}

func TestLoadFromReportsAllErrors(t *testing.T) {
	_, err := LoadFrom(lookupFrom(map[string]string{
		EnvUsername:        "   ",
		EnvDefaultImage:    "Ubuntu:24.04",
		EnvContainerMemory: "lots",
		EnvContainerMemMax: "much",
		EnvContainerCPUs:   "-1",
		EnvSessionTTL:      "forever",
		EnvCookieInsecure:  "maybe",
		EnvTrustProxy:      "yes please",
		EnvDevCORSOrigin:   "https://evil.example",
	}))
	if err == nil {
		t.Fatal("expected an error")
	}
	for _, want := range []string{
		EnvUsername, EnvPassword, EnvDefaultImage, EnvContainerMemory, EnvContainerMemMax, EnvContainerCPUs,
		EnvSessionTTL, EnvCookieInsecure, EnvTrustProxy, EnvDevCORSOrigin,
	} {
		if !strings.Contains(err.Error(), want) {
			t.Errorf("error %q does not mention %s", err, want)
		}
	}
}

func TestLoadFromMemoryMax(t *testing.T) {
	base := map[string]string{EnvUsername: "admin", EnvPassword: "pw"}

	env := maps.Clone(base)
	env[EnvContainerMemMax] = "2g"
	cfg, err := LoadFrom(lookupFrom(env))
	if err != nil || cfg.ContainerMemory != 2<<30 || cfg.ContainerMemoryMax != 2<<30 {
		t.Fatalf("max only: %+v, %v; want default = max", cfg, err)
	}

	env[EnvContainerMemory] = "3g"
	_, err = LoadFrom(lookupFrom(env))
	if err == nil || !strings.Contains(err.Error(), "must not exceed") {
		t.Fatalf("default above max: error = %v", err)
	}

	env[EnvContainerMemory] = "2g"
	if _, err := LoadFrom(lookupFrom(env)); err != nil {
		t.Fatalf("default equal to max: %v", err)
	}

	// An invalid default is reported once, without a comparison against max.
	env[EnvContainerMemory] = "lots"
	_, err = LoadFrom(lookupFrom(env))
	if err == nil || strings.Contains(err.Error(), "must not exceed") {
		t.Fatalf("invalid default: error = %v", err)
	}
}

func TestLoadFromRejectsLimitsBelowDockerMinimum(t *testing.T) {
	base := map[string]string{EnvUsername: "admin", EnvPassword: "pw"}
	for _, tc := range []struct{ key, value string }{
		{EnvContainerMemory, "1m"},
		{EnvContainerMemory, "4096"},
		{EnvContainerMemMax, "1m"},
		{EnvContainerCPUs, "0.001"},
	} {
		env := maps.Clone(base)
		env[tc.key] = tc.value
		_, err := LoadFrom(lookupFrom(env))
		if err == nil || !strings.Contains(err.Error(), "minimum") {
			t.Errorf("%s=%s: error = %v, want minimum error", tc.key, tc.value, err)
		}
	}
	for _, tc := range []struct{ key, value string }{
		{EnvContainerMemory, "6m"},
		{EnvContainerMemMax, "6m"},
		{EnvContainerCPUs, "0.01"},
	} {
		env := maps.Clone(base)
		env[tc.key] = tc.value
		if _, err := LoadFrom(lookupFrom(env)); err != nil {
			t.Errorf("%s=%s: unexpected error %v", tc.key, tc.value, err)
		}
	}
}

func TestParseMemory(t *testing.T) {
	tests := []struct {
		in      string
		want    int64
		wantErr bool
	}{
		{in: "1048576", want: 1 << 20},
		{in: "512k", want: 512 << 10},
		{in: "512m", want: 512 << 20},
		{in: "512MB", want: 512 << 20},
		{in: "1g", want: 1 << 30},
		{in: "1.5G", want: 3 << 29},
		{in: "2t", want: 2 << 40},
		{in: "", wantErr: true},
		{in: "b", wantErr: true},
		{in: "g", wantErr: true},
		{in: "0", wantErr: true},
		{in: "-1g", wantErr: true},
		{in: "abc", wantErr: true},
		{in: "1x", wantErr: true},
		{in: "1e30t", wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.in, func(t *testing.T) {
			got, err := ParseMemory(tt.in)
			if tt.wantErr {
				if err == nil {
					t.Fatalf("expected error, got %d", got)
				}
				return
			}
			if err != nil {
				t.Fatalf("unexpected error: %v", err)
			}
			if got != tt.want {
				t.Fatalf("got %d, want %d", got, tt.want)
			}
		})
	}
}

func TestParseLocalOrigin(t *testing.T) {
	valid := map[string]string{
		"http://localhost:3000":  "http://localhost:3000",
		"http://127.0.0.1:8080/": "http://127.0.0.1:8080",
		"https://[::1]:443":      "https://[::1]",
		"http://localhost:80":    "http://localhost",
		"https://localhost:80":   "https://localhost:80",
		"HTTP://LOCALHOST":       "http://localhost",
	}
	for in, want := range valid {
		got, err := ParseLocalOrigin(in)
		if err != nil || got != want {
			t.Errorf("ParseLocalOrigin(%q) = %q, %v; want %q", in, got, err, want)
		}
	}
	for _, in := range []string{
		"localhost:3000",
		"ftp://localhost",
		"http://example.com",
		"http://localhost.evil.com",
		"http://localhost:3000/app",
		"http://localhost:3000?x=1",
		"http://user@localhost:3000",
		"*",
	} {
		if _, err := ParseLocalOrigin(in); err == nil {
			t.Errorf("ParseLocalOrigin(%q): expected an error", in)
		}
	}
}
