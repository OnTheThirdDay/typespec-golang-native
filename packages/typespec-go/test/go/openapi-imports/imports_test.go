package gen

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"

	"example.com/gen/tsgo"
)

type srv struct{ search SearchRequestObject }

func (srv) Echo(_ context.Context, r EchoRequestObject) (EchoResponseObject, error) {
	if r.Body.Pet == nil && r.Body.AnyPet == nil && r.Body.Inline == nil {
		return EchoDefaultResponse{StatusCode: 422}, nil
	}
	return Echo200JSONResponse{Body: r.Body}, nil
}

func (srv) VoidBody(context.Context, VoidBodyRequestObject) (VoidBodyResponseObject, error) {
	return VoidBody204Response{}, nil
}

func (srv) Form(_ context.Context, r FormRequestObject) (FormResponseObject, error) {
	return Form200JSONResponse{Body: r.Body}, nil
}

func (s *srv) Search(_ context.Context, r SearchRequestObject) (SearchResponseObject, error) {
	s.search = r
	return Search200TextResponse{Body: "ok"}, nil
}

func (srv) Workflow(_ context.Context, r WorkflowRequestObject) (WorkflowResponseObject, error) {
	if id, ok := r.ID.AsInt64(); ok {
		return Workflow200TextResponse{Body: "number " + strings.Repeat("#", int(id))}, nil
	}
	name, _ := r.ID.AsString()
	return Workflow200TextResponse{Body: "name " + name}, nil
}

func (srv) Deprecation(_ context.Context, r DeprecationRequestObject) (DeprecationResponseObject, error) {
	return Deprecation200TextResponse{Body: "deprecation " + r.Version}, nil
}

func (srv) Labels(_ context.Context, r LabelsRequestObject) (LabelsResponseObject, error) {
	return Labels200TextResponse{Body: "labels"}, nil
}

func serve(t *testing.T, s StrictServerInterface, method, target, contentType, body string, header ...string) (int, string, http.Header) {
	t.Helper()
	req := httptest.NewRequest(method, target, strings.NewReader(body))
	if contentType != "" {
		req.Header.Set("Content-Type", contentType)
	}
	for i := 0; i+1 < len(header); i += 2 {
		req.Header.Set(header[i], header[i+1])
	}
	rec := httptest.NewRecorder()
	NewHandler(s, ServerOptions{}).ServeHTTP(rec, req)
	b, _ := io.ReadAll(rec.Body)
	return rec.Code, string(b), rec.Header()
}

func TestOneOfAcceptsExactlyOneVariant(t *testing.T) {
	var h Holder
	// Only Dog accepts an object without lives.
	if err := json.Unmarshal([]byte(`{"pet":{"name":"rex"}}`), &h); err != nil {
		t.Fatal(err)
	}
	if h.Pet.Kind() != PetKindDog {
		t.Fatalf("selected %v", h.Pet.Kind())
	}
	// Dog (an open model) accepts lives as an undeclared property: both match, which oneOf forbids.
	err := json.Unmarshal([]byte(`{"pet":{"name":"tom","lives":9}}`), &h)
	var de *tsgo.DecodeError
	if !errors.As(err, &de) || !strings.Contains(err.Error(), "matches 2 variants of a oneOf union (Cat, Dog)") {
		t.Fatalf("ambiguous oneOf: %v", err)
	}
	// Without @oneOf the first variant that decodes and validates is selected.
	if err := json.Unmarshal([]byte(`{"anyPet":{"name":"tom","lives":9}}`), &h); err != nil || h.AnyPet.Kind() != AnyPetKindCat {
		t.Fatalf("anyOf: %v", err)
	}
	// On a property, @oneOf applies to the inline union; validity includes constraints.
	if err := json.Unmarshal([]byte(`{"inline":{"code":"ab"}}`), &h); err == nil {
		t.Fatal("both Sized and Long accept a short code")
	}
	if err := json.Unmarshal([]byte(`{"inline":{"code":"abcd"}}`), &h); err != nil || h.Inline.Kind() != HolderInlineKindLong {
		t.Fatalf("only Long accepts a long code: %v", err)
	}
	// Variants of different JSON types are exclusive.
	for _, in := range []string{`{"kind":"x"}`, `{"kind":3}`, `{"kind":null}`} {
		if err := json.Unmarshal([]byte(in), &h); err != nil {
			t.Errorf("%s: %v", in, err)
		}
	}
}

func TestIntegerEncodedTimes(t *testing.T) {
	in := `{"createdAt":1700000000,"ttl":90}`
	var h Holder
	if err := json.Unmarshal([]byte(in), &h); err != nil {
		t.Fatal(err)
	}
	if !h.CreatedAt.Equal(time.Unix(1700000000, 0)) {
		t.Fatalf("createdAt %v", h.CreatedAt)
	}
	out, err := json.Marshal(h)
	if err != nil || string(out) != in {
		t.Fatalf("%s %v", out, err)
	}
}

func TestNestedCollections(t *testing.T) {
	var h Holder
	if err := json.Unmarshal([]byte(`{"grid":[[{"code":"ok"}],[{"code":"a"},{"code":"toolong"}]],"rows":[[{}],[{"level":1},{}]],"nested":{"a":{"b":{},"c":{"level":0}}}}`), &h); err != nil {
		t.Fatal(err)
	}
	var ve tsgo.ValidationErrors
	if err := h.Validate(); !errors.As(err, &ve) || len(ve) != 1 || ve[0].Path != "/grid/1/1/code" {
		t.Fatalf("nested array validation reports the element's path: %v", err)
	}
	h.ApplyDefaults()
	rows := *h.Rows
	if *rows[0][0].Level != 3 || *rows[1][0].Level != 1 || *rows[1][1].Level != 3 {
		t.Fatal("defaults of nested arrays")
	}
	nested := *h.Nested
	if *nested["a"]["b"].Level != 3 || *nested["a"]["c"].Level != 0 {
		t.Fatal("defaults of nested records")
	}
}

func TestVoidBodies(t *testing.T) {
	code, body, _ := serve(t, &srv{}, "POST", "/void", "", "")
	if code != 204 || body != "" {
		t.Fatalf("%d %q", code, body)
	}
	// The error response declares `@body body: void`: no body is written.
	code, body, _ = serve(t, &srv{}, "POST", "/holders", "application/json", `{}`)
	if code != 422 || body != "" {
		t.Fatalf("%d %q", code, body)
	}
}

func TestObjectValuedFormFields(t *testing.T) {
	form := url.Values{"name": {"rex"}, "category": {`{"id":1,"name":"dogs"}`}, "tags": {`{"id":1,"name":"a"}`, `{"id":2,"name":"b"}`}, "photoUrls": {"u1", "u2"}}
	code, body, _ := serve(t, &srv{}, "POST", "/pets/form", "application/x-www-form-urlencoded", form.Encode())
	if code != 200 || body != `{"name":"rex","category":{"id":1,"name":"dogs"},"tags":[{"id":1,"name":"a"},{"id":2,"name":"b"}],"photoUrls":["u1","u2"]}` {
		t.Fatalf("%d %s", code, body)
	}
	form.Set("category", `{"id":"x"}`)
	if code, _, _ := serve(t, &srv{}, "POST", "/pets/form", "application/x-www-form-urlencoded", form.Encode()); code != 400 {
		t.Fatalf("invalid JSON field: %d", code)
	}
	form.Set("category", `{"id":1,"name":"dogs"}`)
	form["tags"] = []string{`{"id":1,"name":"too long"}`}
	if code, _, _ := serve(t, &srv{}, "POST", "/pets/form", "application/x-www-form-urlencoded", form.Encode()); code != 400 {
		t.Fatalf("constraints of a JSON field: %d", code)
	}
}

func TestNullableAndUnionParameters(t *testing.T) {
	s := &srv{}
	code, _, _ := serve(t, s, "GET", "/search?after=c1&fields=a,b&tags=x&tags=y", "", "", "x-mode", "3")
	if code != 200 {
		t.Fatal(code)
	}
	r := s.search
	// A nullable query parameter receives the values of its non-null type.
	if r.After == nil || *r.After != "c1" {
		t.Fatal("after")
	}
	// Variants are tried in declaration order: "a,b" is a valid string (explode false).
	if f, ok := r.Fields.AsString(); !ok || f != "a,b" {
		t.Fatalf("fields %+v", r.Fields)
	}
	// Two values are no string: the array variant binds them.
	if tags, ok := r.Tags.AsStringArray(); !ok || strings.Join(tags, ",") != "x,y" {
		t.Fatalf("tags %+v", r.Tags)
	}
	if m, ok := r.Mode.AsInt32(); !ok || m != 3 {
		t.Fatalf("mode %+v", r.Mode)
	}
	serve(t, s, "GET", "/search?tags=x", "", "", "x-mode", "fast")
	if tag, ok := s.search.Tags.AsString(); !ok || tag != "x" {
		t.Fatal("one value is the string variant")
	}
	if m, ok := s.search.Mode.AsString(); !ok || m != "fast" {
		t.Fatal("a header that is no int32")
	}
	if s.search.Fields != nil || s.search.After != nil {
		t.Fatal("absent parameters")
	}
	for path, want := range map[string]string{"/workflows/3": "number ###", "/workflows/ci.yml": "name ci.yml"} {
		if code, body, _ := serve(t, s, "GET", path, "", ""); code != 200 || body != want {
			t.Errorf("%s: %d %q", path, code, body)
		}
	}
}

func TestOverlappingRoutesPreferLiteralSegments(t *testing.T) {
	for path, want := range map[string]string{
		"/runners/deprecations/2.0":    "deprecation 2.0",
		"/runners/7/labels":            "labels",
		"/runners/deprecations/labels": "deprecation labels",
	} {
		if code, body, _ := serve(t, &srv{}, "GET", path, "", ""); code != 200 || body != want {
			t.Errorf("%s: %d %q", path, code, body)
		}
	}
	if code, _, _ := serve(t, &srv{}, "GET", "/runners/7/other", "", ""); code != 404 {
		t.Errorf("undeclared path of the shared pattern: %d", code)
	}
	if code, _, _ := serve(t, &srv{}, "GET", "/runners/x/labels", "", ""); code != 400 {
		t.Errorf("labels with an id that is no int64: %d", code)
	}
}
