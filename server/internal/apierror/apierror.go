// Package apierror writes the JSON error responses every API endpoint uses:
//
//	{"error": {"code": "container_not_found", "message": "container not found"}}
//
// Code is a stable, machine-readable identifier clients may branch on;
// Message is a human-readable explanation that may change.
package apierror

import (
	"encoding/json"
	"net/http"
)

// Error codes. Clients may depend on these values: do not rename them.
const (
	CodeNotFound             = "not_found"
	CodeMethodNotAllowed     = "method_not_allowed"
	CodeInvalidRequest       = "invalid_request"
	CodeUnauthorized         = "unauthorized"
	CodeInvalidCredentials   = "invalid_credentials" //nolint:gosec // An error code, not a credential.
	CodeRateLimited          = "rate_limited"
	CodeOriginNotAllowed     = "origin_not_allowed"
	CodeUpgradeRequired      = "upgrade_required"
	CodeInternal             = "internal_error"
	CodeContainerNotFound    = "container_not_found"
	CodeContainerNotRunning  = "container_not_running"
	CodeNameConflict         = "name_conflict"
	CodeInvalidName          = "invalid_name"
	CodeInvalidImage         = "invalid_image"
	CodeInvalidMemory        = "invalid_memory"
	CodeImageNotFound        = "image_not_found"
	CodeImagePullFailed      = "image_pull_failed"
	CodeContainerStartFailed = "container_start_failed"
	CodeShellFailed          = "shell_failed"
	CodeDockerError          = "docker_error"
)

// Body is the JSON body of an error response.
type Body struct {
	Error Detail `json:"error"`
}

// Detail describes an error.
type Detail struct {
	Code    string `json:"code"`
	Message string `json:"message"`
}

// Write answers with status and an error body.
func Write(w http.ResponseWriter, status int, code, message string) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(Body{Error: Detail{Code: code, Message: message}})
}
