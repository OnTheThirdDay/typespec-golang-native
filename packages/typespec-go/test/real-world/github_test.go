package github

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
)

// stub implements the two operations whose routes overlap; the others are never called.
type stub struct {
	StrictServerInterface
	got string
}

var errStop = errors.New("handled")

func (s *stub) ActionsGetRunnerVersionDeprecationForOrg(_ context.Context, r ActionsGetRunnerVersionDeprecationForOrgRequestObject) (ActionsGetRunnerVersionDeprecationForOrgResponseObject, error) {
	s.got = "deprecation " + r.Org + " " + r.Version
	return nil, errStop
}

func (s *stub) ActionsListLabelsForSelfHostedRunnerForOrg(_ context.Context, r ActionsListLabelsForSelfHostedRunnerForOrgRequestObject) (ActionsListLabelsForSelfHostedRunnerForOrgResponseObject, error) {
	s.got = "labels " + r.Org + " " + r.RunnerID.String()
	return nil, errStop
}

// Every one of the 1,281 operations registers (ServeMux panics on conflicting patterns), and
// routes that overlap without one being more specific are dispatched literal segment first.
func TestOverlappingRoutes(t *testing.T) {
	s := &stub{}
	h := NewHandler(s, ServerOptions{})
	for _, c := range []struct{ path, want string }{
		{"/orgs/acme/actions/runners/deprecations/2.300", "deprecation acme 2.300"},
		{"/orgs/acme/actions/runners/42/labels", "labels acme 42"},
		// Both templates match: the literal segment "deprecations" wins.
		{"/orgs/acme/actions/runners/deprecations/labels", "deprecation acme labels"},
	} {
		s.got = ""
		h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, c.path, nil))
		if s.got != c.want {
			t.Errorf("%s: got %q, want %q", c.path, s.got, c.want)
		}
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/orgs/acme/actions/runners/42/other", nil))
	if rec.Code != http.StatusNotFound {
		t.Errorf("a path of the merged pattern that no operation declares: %d", rec.Code)
	}
}
