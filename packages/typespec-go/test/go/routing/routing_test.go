package gen

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"example.com/gen/tsgo"
)

type server struct{ StrictServerInterface }

// dispatch returns the ID of the operation the handler selects ("" for none).
func dispatch(t *testing.T, method, path string) string {
	t.Helper()
	got := ""
	h := NewHandler(server{}, ServerOptions{Middlewares: []tsgo.StrictMiddlewareFunc{
		func(_ tsgo.StrictHandlerFunc, op tsgo.OperationInfo) tsgo.StrictHandlerFunc {
			return func(context.Context, http.ResponseWriter, *http.Request, any) (any, error) {
				got = op.ID
				return nil, errors.New("selected")
			}
		},
	}})
	h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(method, path, nil))
	return got
}

func TestRoutes(t *testing.T) {
	for _, c := range []struct{ path, want string }{
		{"/chain/a/b/c", "chainFirst"},
		{"/chain/a/b/d", "chainFirst"},
		{"/chain/z/b/c", "chainC"},
		{"/chain/z/b/d", "chainD"},
		{"/chain/z/b/e", ""},
		{"/mixed/x.json", "mixedJson"},
		{"/mixed/x", "mixedId"},
		{"/nested/a/x.json", "nestedJson"},
		{"/nested/a/x", "nestedRest"},
		{"/nested/b", "nestedRest"},
	} {
		if got := dispatch(t, "GET", c.path); got != c.want {
			t.Errorf("GET %s: selected %q, want %q", c.path, got, c.want)
		}
	}
}

func TestHeadRoutes(t *testing.T) {
	for _, c := range []struct{ method, path, want string }{
		{"HEAD", "/head/a", "headAny"},
		{"HEAD", "/head/b", "headAny"},
		{"GET", "/head/b", "headGet"},
		{"GET", "/head/a", ""},
		{"HEAD", "/partial/a.json", "partialHead"},
		{"HEAD", "/partial/a", "partialGet"},
		{"HEAD", "/partial/a/b", "partialGet"},
		{"GET", "/partial/a.json", "partialGet"},
	} {
		if got := dispatch(t, c.method, c.path); got != c.want {
			t.Errorf("%s %s: selected %q, want %q", c.method, c.path, got, c.want)
		}
	}
}

func TestLiteralQueryFirst(t *testing.T) {
	for path, want := range map[string]string{"/query": "queryAny", "/query?kind=x": "queryX", "/query?kind=y": "queryAny"} {
		if got := dispatch(t, "GET", path); got != want {
			t.Errorf("GET %s: selected %q, want %q", path, got, want)
		}
	}
}
