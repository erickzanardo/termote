package apierror

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestWrite(t *testing.T) {
	rec := httptest.NewRecorder()
	Write(rec, http.StatusConflict, CodeNameConflict, "name taken")

	if rec.Code != http.StatusConflict {
		t.Fatalf("status = %d, want 409", rec.Code)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/json" {
		t.Fatalf("Content-Type = %q", ct)
	}
	var raw map[string]map[string]string
	if err := json.Unmarshal(rec.Body.Bytes(), &raw); err != nil {
		t.Fatalf("body %s: %v", rec.Body, err)
	}
	want := map[string]string{"code": "name_conflict", "message": "name taken"}
	if len(raw) != 1 || len(raw["error"]) != 2 || raw["error"]["code"] != want["code"] || raw["error"]["message"] != want["message"] {
		t.Fatalf("body = %s", rec.Body)
	}
}
