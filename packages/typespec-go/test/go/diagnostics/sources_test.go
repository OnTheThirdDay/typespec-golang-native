package gen

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"testing"
	"unicode/utf8"

	"example.com/gen/tsgo"
)

// Diagnostic sources of normalized requests: the decoder receives the normalized body, the
// report describes what the client sent.

// normalize is application middleware: it rewrites the body before the generated handler
// decodes it and makes source(original) the request's diagnostic source.
func normalize(rewrite func([]byte) []byte, source func([]byte) tsgo.DiagnosticSource) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			original, _ := io.ReadAll(r.Body)
			body := rewrite(original)
			r.Body, r.ContentLength = io.NopCloser(bytes.NewReader(body)), int64(len(body))
			next.ServeHTTP(w, r.WithContext(tsgo.WithDiagnosticSource(r.Context(), source(original))))
		})
	}
}

func replace(old, new string) func([]byte) []byte {
	return func(b []byte) []byte { return bytes.ReplaceAll(b, []byte(old), []byte(new)) }
}

// reencode collapses duplicate keys (the last wins) and re-encodes, reordering keys and
// changing spelling, escaping and whitespace.
func reencode(b []byte) []byte {
	var v any
	d := json.NewDecoder(bytes.NewReader(b))
	d.UseNumber()
	if d.Decode(&v) != nil {
		return b
	}
	out, _ := json.Marshal(v)
	return out
}

func original(b []byte) tsgo.DiagnosticSource { return tsgo.JSONSource(b) }

// mapped is a caller-supplied mapping: values the application knows the original of, then
// base (nil: unavailable).
type mapped struct {
	base   tsgo.DiagnosticSource
	values map[string]tsgo.SourceValue // by JSON Pointer
}

func (m mapped) Lookup(q tsgo.SourceRequest) tsgo.SourceValue {
	var p strings.Builder
	for _, s := range q.Path {
		fmt.Fprintf(&p, "/%v", s)
	}
	if v, ok := m.values[p.String()]; ok && !q.Key {
		return v
	}
	if m.base == nil {
		return tsgo.SourceValue{}
	}
	return m.base.Lookup(q)
}

func checkNormalized(t *testing.T, wrap func(http.Handler) http.Handler, body string, opts tsgo.DiagnosticOptions, want ...string) *tsgo.Report {
	t.Helper()
	s := &server{}
	code, rep := serve(t, s, wrap, request("POST", "/profiles", body), opts)
	if code != 400 || s.called || rep == nil {
		t.Fatalf("status %d", code)
	}
	expectLines(t, lines(rep, opts), want...)
	return rep
}

func TestNormalizedValues(t *testing.T) {
	// "0" was coerced to 0, 0.0 re-spelled 0: the report shows what was sent.
	body := `{"display_name":"x","count":"0"}`
	rep := checkNormalized(t, normalize(replace(`"0"`, `0`), original), body, exposed, `count: must be at least 1, got "0"`)
	if v := rep.Problems()[0].Value; v.Offset != strings.Index(body, `"0"`) {
		t.Fatalf("offset %d", v.Offset)
	}
	checkNormalized(t, normalize(replace(`0.0`, `0`), original), `{"display_name":"x","count":0.0}`, exposed, `count: must be at least 1, got 0.0`)
}

func TestDefaultedProperty(t *testing.T) {
	// The application inserted "note": it was not sent, so the report has no value for it.
	rep := checkNormalized(t, normalize(replace(`}`, `,"note":""}`), original), `{"display_name":"x"}`, exposed, `note: must be at least 1 character long`)
	if v := rep.Problems()[0].Value; v.State != tsgo.SourceMissing {
		t.Fatalf("value %+v", v)
	}
}

func TestReencodedSource(t *testing.T) {
	// Re-encoding reorders the keys: the decoder meets labels first, the client wrote pair first.
	body := "{\n  \"pair\": [\"a\", \"\\u0062\"],\n  \"labels\": {\"k\": \"v\"},\n  \"display_name\": \"x\"\n}"
	rep := checkNormalized(t, normalize(reencode, original), body, exposed,
		`pair[1]: must be an integer, got "\u0062"`,
		`labels.k: must be an integer, got "v"`,
	)
	if v := rep.Problems()[0].Value; v.Offset != strings.Index(body, `"\u0062"`) {
		t.Fatalf("offset %d", v.Offset)
	}
}

func TestDuplicateKeyMapping(t *testing.T) {
	body := `{"display_name":"x","count":5,"count":0}`
	// The JSON source does not choose between duplicates: the value is unavailable.
	rep := checkNormalized(t, normalize(reencode, original), body, exposed, `count: must be at least 1`)
	if v := rep.Problems()[0].Value; v.State != tsgo.SourceUnavailable {
		t.Fatalf("value %+v", v)
	}
	// The application knows it kept the last one.
	last := strings.LastIndex(body, "0")
	source := func(b []byte) tsgo.DiagnosticSource {
		return mapped{base: tsgo.JSONSource(b), values: map[string]tsgo.SourceValue{"/count": {State: tsgo.SourcePresent, Text: "0", Offset: last, Positioned: true}}}
	}
	checkNormalized(t, normalize(reencode, source), body, exposed, `count: must be at least 1, got 0`)
}

func TestNonStandardInputMapping(t *testing.T) {
	// NaN is not JSON: the application replaced it with null, which the decoder rejects.
	body := `{"display_name":"x","count":NaN}`
	rewrite := replace("NaN", "null")
	// The original does not parse, so nothing is available, and the normalized null is never
	// presented as what the client sent.
	rep := checkNormalized(t, normalize(rewrite, original), body, exposed, `count: must be an integer`)
	if v := rep.Problems()[0].Value; v.State != tsgo.SourceUnavailable {
		t.Fatalf("value %+v", v)
	}
	source := func([]byte) tsgo.DiagnosticSource {
		return mapped{values: map[string]tsgo.SourceValue{"/count": {State: tsgo.SourcePresent, Text: "NaN", Offset: strings.Index(body, "NaN"), Positioned: true}}}
	}
	checkNormalized(t, normalize(rewrite, source), body, exposed, `count: must be an integer, got NaN`)
}

func TestUnavailableSource(t *testing.T) {
	// A source that knows nothing: no values, no positions; problems keep the order found
	// (decoding, then validation).
	none := func([]byte) tsgo.DiagnosticSource { return mapped{} }
	rep := checkNormalized(t, normalize(func(b []byte) []byte { return b }, none), `{"count":0,"labels":{"k":"v"}}`, exposed,
		`display_name: is required`,
		`labels.k: must be an integer`,
		`count: must be at least 1`,
	)
	for _, d := range rep.Problems() {
		if d.Value.State != tsgo.SourceUnavailable || d.Value.Positioned {
			t.Fatalf("value %+v", d.Value)
		}
	}
}

func TestConcurrentSources(t *testing.T) {
	var reports sync.Map
	h := NewHandler(&server{}, ServerOptions{CollectErrors: true, RequestErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) {
		rep := tsgo.DiagnoseRequest(r, err, exposed)
		reports.Store(r.Header.Get("x-n"), lines(rep, exposed))
		tsgo.DefaultRequestErrorHandler(w, r, err)
	}})
	wrapped := normalize(func(b []byte) []byte {
		return bytes.ReplaceAll(bytes.ReplaceAll(b, []byte(`":"-`), []byte(`":-`)), []byte(`"}`), []byte(`}`))
	}, original)(h)
	var wg sync.WaitGroup
	for i := range 64 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			req := request("POST", "/profiles", fmt.Sprintf(`{"display_name":"x","count":"-%d"}`, i))
			req.Header.Set("x-n", fmt.Sprint(i))
			wrapped.ServeHTTP(&discard{header: http.Header{}}, req)
		}()
	}
	wg.Wait()
	for i := range 64 {
		got, _ := reports.Load(fmt.Sprint(i))
		if want := fmt.Sprintf(`count: must be at least 1, got "-%d"`, i); fmt.Sprint(got) != "["+want+"]" {
			t.Fatalf("%d: %v", i, got)
		}
	}
}

type discard struct{ header http.Header }

func (d *discard) Header() http.Header         { return d.header }
func (d *discard) Write(b []byte) (int, error) { return len(b), nil }
func (d *discard) WriteHeader(int)             {}

func TestValueLimitsAndRedaction(t *testing.T) {
	long := strings.Repeat("é", 100)
	opts := tsgo.DiagnosticOptions{ExposeValues: true, MaxValueBytes: 16}
	s := &server{}
	_, rep := post(t, s, "/profiles", `{"display_name":"x","labels":{"k":"`+long+`"}}`, opts)
	v := rep.Problems()[0].Value
	if !v.Truncated || !utf8.ValidString(v.Text) || !strings.HasSuffix(v.Text, "…") || len(v.Text) > 16+len("…") {
		t.Fatalf("value %+v", v)
	}
	// Values are withheld by default, and individually with Redact.
	_, rep = post(t, s, "/profiles", `{"display_name":1,"count":0}`, tsgo.DiagnosticOptions{})
	expectLines(t, lines(rep, tsgo.DiagnosticOptions{}), `display_name: must be a string`, `count: must be at least 1`)
	if rep.Problems()[0].Value.State != tsgo.SourceRedacted {
		t.Fatalf("value %+v", rep.Problems()[0].Value)
	}
	redact := tsgo.DiagnosticOptions{ExposeValues: true, Redact: func(d *tsgo.Diagnostic) bool { return d.Path[0] == "display_name" }}
	_, rep = post(t, s, "/profiles", `{"display_name":1,"count":0}`, redact)
	expectLines(t, lines(rep, redact), `display_name: must be a string`, `count: must be at least 1, got 0`)
}
