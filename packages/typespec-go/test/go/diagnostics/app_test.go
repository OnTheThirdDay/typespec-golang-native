package gen

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"sync/atomic"
	"testing"

	"example.com/gen/tsgo"
)

// Application problems, presentation-only suppression, validation hooks and responses.

var streetChecks atomic.Int32

// ValidateExtension is an application check (option validation-hooks).
func (a Address) ValidateExtension(v *tsgo.Validator) {
	streetChecks.Add(1)
	if a.Street == "nowhere" {
		v.At("street").Add("known-street", "is not a known street")
	}
}

func TestHookProblems(t *testing.T) {
	streetChecks.Store(0)
	rep := check(t, "/profiles", `{"display_name":"x","count":0,"address":{"street":"nowhere","city":"ab","zip":"z"},"labels":{"k":"v"}}`,
		`count: must be at least 1, got 0`,
		`address.street: is not a known street, got "nowhere"`,
		`labels.k: must be an integer, got "v"`,
	)
	// The hook ran once, on the complete address; building and reading the report runs nothing.
	rep.Problems()
	rep.Generated()
	if n := streetChecks.Load(); n != 1 {
		t.Fatalf("hook ran %d times", n)
	}
	// It never runs on a partially decoded address.
	streetChecks.Store(0)
	check(t, "/profiles", `{"display_name":"x","address":{"street":"nowhere","city":1,"zip":"z"}}`,
		`address.city: must be a string, got 1`,
	)
	if n := streetChecks.Load(); n != 0 {
		t.Fatalf("hook ran %d times on a partial value", n)
	}
}

// libraryBody has problems at docs[0] (several), docs[1], docs[10] and owner.
const libraryBody = `{"docs":[` +
	`{"type":"doc","version":2,"title":"ab","pages":"x"},` +
	`{"type":"doc","version":1,"title":1},` +
	`{"type":"doc","version":1,"title":"a"},{"type":"doc","version":1,"title":"a"},{"type":"doc","version":1,"title":"a"},` +
	`{"type":"doc","version":1,"title":"a"},{"type":"doc","version":1,"title":"a"},{"type":"doc","version":1,"title":"a"},` +
	`{"type":"doc","version":1,"title":"a"},{"type":"doc","version":1,"title":"a"},` +
	`{"type":"doc","version":1,"title":2}],"owner":{"name":"a","age":1}}`

func TestApplicationProblems(t *testing.T) {
	s := &server{}
	var rep *tsgo.Report
	h := NewHandler(s, ServerOptions{CollectErrors: true, RequestErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) {
		rep = tsgo.DiagnoseRequest(r, err, exposed)
		// The application rejects version 2 itself and replaces everything generated for the
		// document; its value is looked up in the source.
		// Variant context is the application's to give.
		doc2 := []tsgo.VariantContext{{Path: tsgo.Path{"docs", 0}, Variant: "V2", Label: "doc 2"}}
		rep.Add(tsgo.Diagnostic{Path: tsgo.Path{"docs", 0, "version"}, Variants: doc2, Message: "unsupported version"}, tsgo.Scope{Path: tsgo.Path{"docs", 0}, Subtree: true})
		// docs[1] alone: docs[10] is not inside it.
		rep.Suppress(tsgo.Scope{Path: tsgo.Path{"docs", 1}, Subtree: true})
		// An application problem below a suppressed scope stays; key problems are positioned at
		// the key.
		rep.Add(tsgo.Diagnostic{Path: tsgo.Path{"docs", 1, "title"}, Message: "needs a title"})
		rep.Add(tsgo.Diagnostic{Path: tsgo.Path{"owner", "age"}, Key: true, Message: "is no longer supported"})
		// Exact replacement of a generated problem.
		rep.Add(tsgo.Diagnostic{Path: tsgo.Path{"owner", "age"}, Key: true, Message: "is not a field of owner record"}, tsgo.Scope{Path: tsgo.Path{"owner", "age"}})
		tsgo.DefaultRequestErrorHandler(w, r, err)
	}})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, request("POST", "/library", libraryBody))
	if rec.Code != 400 || s.called {
		t.Fatalf("status %d", rec.Code)
	}
	expectLines(t, lines(rep, exposed),
		`docs[0].version (doc 2): unsupported version, got 2`,
		`docs[1].title: needs a title, got 1`,
		`docs[10].title (doc 1): must be a string, got 2`,
		`owner.age: is no longer supported, got "age"`,
		`owner.age: is not a field of owner record, got "age"`,
	)
	// The generated problems are all still there, and the error is unchanged.
	gen := rep.Generated()
	if len(gen) != 5 || !strings.Contains(rep.Err().Error(), "docs") {
		t.Fatalf("generated %d: %v", len(gen), rep.Err())
	}
	// Typed prefixes: an object key "0" is not the index 0.
	rep.Suppress(tsgo.Scope{Path: tsgo.Path{"docs", "0"}, Subtree: true})
	if len(rep.Problems()) != 5 {
		t.Fatal("a key suppressed an index")
	}
	// Overlapping scopes; Application scopes also hide application problems.
	rep.Suppress(tsgo.Scope{Path: tsgo.Path{"docs"}, Subtree: true}, tsgo.Scope{Path: tsgo.Path{"docs", 10, "title"}})
	expectLines(t, lines(rep, exposed),
		`docs[0].version (doc 2): unsupported version, got 2`,
		`docs[1].title: needs a title, got 1`,
		`owner.age: is no longer supported, got "age"`,
		`owner.age: is not a field of owner record, got "age"`,
	)
	rep.Suppress(tsgo.Scope{Path: tsgo.Path{"docs"}, Subtree: true, Application: true})
	expectLines(t, lines(rep, exposed),
		`owner.age: is no longer supported, got "age"`,
		`owner.age: is not a field of owner record, got "age"`,
	)
}

func TestApplicationProblemsWhenDecodingFailed(t *testing.T) {
	// No model decoded: the application still reports on the request.
	s := &server{}
	var rep *tsgo.Report
	h := NewHandler(s, ServerOptions{CollectErrors: true, RequestErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) {
		rep = tsgo.DiagnoseRequest(r, err, exposed)
		rep.Add(tsgo.Diagnostic{Path: tsgo.Path{"pets", 0, "kind"}, Message: "pets are not accepted yet"})
		tsgo.DefaultRequestErrorHandler(w, r, err)
	}})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, request("POST", "/library", `{"pets":[{"kind":"cat","lives":"9"}],"zzz":1}`))
	if rec.Code != 400 || s.called {
		t.Fatalf("status %d", rec.Code)
	}
	expectLines(t, lines(rep, exposed),
		`pets[0].kind: pets are not accepted yet, got "cat"`,
		`pets[0].lives (kitty): must be an integer, got "9"`,
		`zzz: is not a field of the request (fields: docs, shapes, pets, owner), got "zzz"`,
	)
}

func TestDuplicateProblems(t *testing.T) {
	rep := check(t, "/profiles", `{"display_name":"x","count":0}`, `count: must be at least 1, got 0`)
	// An identical application problem is presented once; a distinct one at the same place stays.
	rep.Add(tsgo.Diagnostic{Path: tsgo.Path{"count"}, Message: "must be positive"})
	rep.Add(tsgo.Diagnostic{Path: tsgo.Path{"count"}, Message: "must be positive"})
	rep.Add(tsgo.Diagnostic{Path: tsgo.Path{"count"}, Key: true, Message: "must be positive"})
	expectLines(t, lines(rep, exposed),
		`count: must be positive, got "count"`,
		`count: must be at least 1, got 0`,
		`count: must be positive, got 0`,
	)
}

func TestFailFast(t *testing.T) {
	var rep *tsgo.Report
	h := NewHandler(&server{}, ServerOptions{RequestErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) {
		rep = tsgo.DiagnoseRequest(r, err, exposed)
		tsgo.DefaultRequestErrorHandler(w, r, err)
	}})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, request("POST", "/orders", `{"items":[{"kind":"book","quantity":500,"colour":"red"},{"kind":"toy"}],"priority":"high"}`))
	if rec.Code != 400 {
		t.Fatalf("status %d", rec.Code)
	}
	expectLines(t, lines(rep, exposed), `items[0].colour (book): is not a field of book (fields: kind, quantity, format), got "colour"`)
	// Validation failures of a decoded body, fail-fast.
	h.ServeHTTP(httptest.NewRecorder(), request("POST", "/orders", `{"items":[{"kind":"book","quantity":500}]}`))
	expectLines(t, lines(rep, exposed), `items[0].quantity (book): must be at most 100, got 500`)
}

func TestResponses(t *testing.T) {
	respond := func(handler func(http.ResponseWriter, *http.Request, error)) (int, string) {
		h := NewHandler(&server{}, ServerOptions{CollectErrors: true, ErrorDetails: true, RequestErrorHandler: handler})
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, request("POST", "/profiles", `{"display_name":"secret-value","count":0,"labels":{"k":"secret-label"}}`))
		return rec.Code, rec.Body.String()
	}
	// The default response is unchanged: no diagnostics, no new raw values.
	code, def := respond(nil)
	if code != 400 || strings.Contains(def, "diagnostics") || strings.Contains(def, "secret-value") {
		t.Fatalf("%d %s", code, def)
	}
	// The diagnostic handler adds diagnostics with the same status; values only when exposed.
	code, withheld := respond(tsgo.DiagnosticRequestErrorHandler(tsgo.DiagnosticOptions{}))
	if code != 400 || strings.Contains(withheld, "secret") {
		t.Fatalf("%d %s", code, withheld)
	}
	var doc struct {
		Status      int `json:"status"`
		Diagnostics []struct {
			Text  string         `json:"text"`
			Path  []any          `json:"path"`
			Value map[string]any `json:"value"`
		} `json:"diagnostics"`
	}
	if err := json.Unmarshal([]byte(withheld), &doc); err != nil || doc.Status != 400 || len(doc.Diagnostics) != 2 {
		t.Fatalf("%v %s", err, withheld)
	}
	if d := doc.Diagnostics[1]; d.Text != "labels.k: must be an integer" || d.Value["state"] != "redacted" || !reflect.DeepEqual(d.Path, []any{"labels", "k"}) {
		t.Fatalf("%+v", d)
	}
	_, shown := respond(tsgo.DiagnosticRequestErrorHandler(exposed))
	if !strings.Contains(shown, `"text":"labels.k: must be an integer, got \"secret-label\""`) {
		t.Fatalf("%s", shown)
	}
}
