package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http/httptest"
	"strings"
	"testing"

	"example.com/pokeapi/api"
	"example.com/pokeapi/api/tsgo"
)

func get(t *testing.T, l *languages, path string) (int, string) {
	t.Helper()
	rec := httptest.NewRecorder()
	handler(l).ServeHTTP(rec, httptest.NewRequest("GET", path, nil))
	b, _ := io.ReadAll(rec.Body)
	return rec.Code, strings.TrimSpace(string(b))
}

func violations(t *testing.T, err error) []string {
	t.Helper()
	var ve tsgo.ValidationErrors
	if err == nil {
		return nil
	}
	if !errors.As(err, &ve) {
		t.Fatalf("not validation errors: %v", err)
	}
	var out []string
	for _, e := range ve {
		out = append(out, e.Path+" "+e.Constraint)
	}
	return out
}

// Scenario: build the router for all 102 operations.
// Guarantees: every route registers (ServeMux panics on conflicting patterns).
func TestRouterRegistersEveryOperation(t *testing.T) {
	if n := len(api.OperationInfos()); n != 102 {
		t.Fatalf("%d operations", n)
	}
	handler(newLanguages())
}

// Scenario: a language summary with a 200-character name, then a longer name and an invalid URL.
// Guarantees: lengths count code points; both violations are reported at their properties.
func TestStringLengthAndURL(t *testing.T) {
	var l api.LanguageSummary
	if err := json.Unmarshal([]byte(`{"name":"`+strings.Repeat("é", 200)+`","url":"https://pokeapi.co/api/v2/language/9/"}`), &l); err != nil {
		t.Fatal(err)
	}
	if err := l.Validate(); err != nil {
		t.Fatalf("200 code points: %v", err)
	}
	l.Name += "é"
	if got := violations(t, l.Validate()); len(got) != 1 || got[0] != "/name maxLength" {
		t.Fatalf("201 code points: %v", got)
	}
	l = api.LanguageSummary{Name: "en", URL: "not a URL"}
	if got := violations(t, l.Validate()); len(got) != 1 || !strings.HasPrefix(got[0], "/url ") {
		t.Fatalf("invalid URL: %v", got)
	}
}

// Scenario: experience records at levels 1, 0 and 101.
// Guarantees: level 1 is valid; 0 and 101 violate the declared bounds.
func TestIntegerBounds(t *testing.T) {
	for in, want := range map[string]string{
		`{"level":1,"experience":0}`:   "",
		`{"level":0,"experience":0}`:   "/level minimum",
		`{"level":101,"experience":0}`: "/level maximum",
		`{"level":5,"experience":-1}`:  "/experience minimum",
	} {
		var e api.Experience
		if err := json.Unmarshal([]byte(in), &e); err != nil {
			t.Fatal(err)
		}
		if got := strings.Join(violations(t, e.Validate()), ","); got != want {
			t.Errorf("%s: %q, want %q", in, got, want)
		}
	}
}

func TestLanguageOperations(t *testing.T) {
	l := newLanguages()
	code, body := get(t, l, "/api/v2/language/9/")
	if code != 200 || !strings.Contains(body, `"name":"en"`) {
		t.Fatalf("by id: %d %s", code, body)
	}
	if code, body := get(t, l, "/api/v2/language/fr/"); code != 200 || !strings.Contains(body, `"Français"`) {
		t.Fatalf("by name: %d %s", code, body)
	}
	if code, _ := get(t, l, "/api/v2/language/klingon/"); code != 404 {
		t.Fatalf("unknown: %d", code)
	}
	code, body = get(t, l, "/api/v2/language/?limit=2")
	if code != 200 || body != `{"count":3,"next":"https://pokeapi.co/api/v2/language/?offset=2&limit=2","previous":null,"results":[{"name":"en","url":"https://pokeapi.co/api/v2/language/9/"},{"name":"fr","url":"https://pokeapi.co/api/v2/language/5/"}]}` {
		t.Fatalf("page: %d %s", code, body)
	}
	if code, _ := get(t, l, "/api/v2/language/?limit=many"); code != 400 {
		t.Fatalf("limit is an integer: %d", code)
	}
	if code, _ := get(t, l, "/api/v2/language/?offset=-1"); code != 400 {
		t.Fatalf("negative offset: %d", code)
	}
	if code, _ := get(t, l, "/api/v2/pokemon/1/"); code != 501 {
		t.Fatalf("an operation this example lacks: %d", code)
	}
}

// Scenario: the table holds a language whose name exceeds the declared length.
// Guarantees: with ValidateResponses the invalid response is never written.
func TestInvalidResponsesAreRejected(t *testing.T) {
	l := newLanguages()
	l.table = append(l.table, language(99, strings.Repeat("x", 201), "xx", "too long"))
	if code, body := get(t, l, "/api/v2/language/99/"); code != 500 || strings.Contains(body, "xxxx") {
		t.Fatalf("%d %s", code, body)
	}
}
