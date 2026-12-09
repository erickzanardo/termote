package config

import (
	"strings"
	"testing"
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
		EnvContainerCPUs:   "0.5",
		EnvListenAddr:      "127.0.0.1:9000",
		EnvStaticDir:       "/srv/web",
	}))
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := Config{
		Username:        "admin",
		Password:        " pass ",
		DefaultImage:    "debian:12",
		ContainerMemory: 1 << 30,
		ContainerCPUs:   0.5,
		ListenAddr:      "127.0.0.1:9000",
		StaticDir:       "/srv/web",
	}
	if cfg != want {
		t.Fatalf("got %+v, want %+v", cfg, want)
	}
}

func TestLoadFromReportsAllErrors(t *testing.T) {
	_, err := LoadFrom(lookupFrom(map[string]string{
		EnvUsername:        "   ",
		EnvContainerMemory: "lots",
		EnvContainerCPUs:   "-1",
	}))
	if err == nil {
		t.Fatal("expected an error")
	}
	for _, want := range []string{EnvUsername, EnvPassword, EnvContainerMemory, EnvContainerCPUs} {
		if !strings.Contains(err.Error(), want) {
			t.Errorf("error %q does not mention %s", err, want)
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
