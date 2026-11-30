package gen

import (
	"context"
	"io"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

type srv struct{ got Entry }

func (s *srv) Add(_ context.Context, r AddRequestObject) (AddResponseObject, error) {
	s.got = r.Body
	return Add200JSONResponse{Body: r.Body}, nil
}

func post(t *testing.T, s *srv, form url.Values) (int, string) {
	t.Helper()
	req := httptest.NewRequest("POST", "/entries", strings.NewReader(form.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	rec := httptest.NewRecorder()
	NewHandler(s, ServerOptions{}).ServeHTTP(rec, req)
	b, _ := io.ReadAll(rec.Body)
	return rec.Code, strings.TrimSpace(string(b))
}

func TestNullableObjectFormField(t *testing.T) {
	s := &srv{}
	if code, body := post(t, s, url.Values{"name": {"a"}}); code != 200 || s.got.Category != nil || body != `{"name":"a"}` {
		t.Fatalf("absent: %d %s", code, body)
	}
	if code, body := post(t, s, url.Values{"name": {"a"}, "category": {"null"}}); code != 200 || s.got.Category == nil || !s.got.Category.IsNull() || body != `{"name":"a","category":null}` {
		t.Fatalf("null: %d %s", code, body)
	}
	if code, body := post(t, s, url.Values{"name": {"a"}, "category": {`{"id":1,"name":"c"}`}}); code != 200 || s.got.Category.MustGet().Name != "c" {
		t.Fatalf("value: %d %s", code, body)
	}
	if code, _ := post(t, s, url.Values{"name": {"a"}, "category": {"nope"}}); code != 400 {
		t.Fatalf("invalid JSON: %d", code)
	}
}
