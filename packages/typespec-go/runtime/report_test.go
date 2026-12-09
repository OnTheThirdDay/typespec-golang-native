package tsgo

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
)

var expose = DiagnosticOptions{ExposeValues: true}

// one returns the single problem of a report.
func one(t *testing.T, rep *Report) Diagnostic {
	t.Helper()
	ps := rep.Problems()
	if len(ps) != 1 {
		t.Fatalf("problems: %+v", ps)
	}
	return ps[0]
}

func reportLines(rep *Report, opts DiagnosticOptions) []string {
	var out []string
	for _, d := range rep.Problems() {
		out = append(out, d.Format(opts))
	}
	return out
}

func sameLines(t *testing.T, got []string, want ...string) {
	t.Helper()
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Fatalf("got\n%s\nwant\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

func TestFormatPath(t *testing.T) {
	for _, c := range []struct {
		path Path
		want string
	}{
		{Path{}, "body"},
		{Path{"items", 0, "filter", "roles", 1}, "items[0].filter.roles[1]"},
		{Path{"labels", "a b"}, `labels["a b"]`},
		{Path{"labels", "0"}, `labels["0"]`},
		{Path{0}, "body[0]"},
		{Path{"a b"}, `body["a b"]`},
		{Path{""}, `body[""]`},
		{Path{"x", ""}, `x[""]`},
		{Path{"größe", "_id9", "x9"}, "größe._id9.x9"},
		{Path{"9x"}, `body["9x"]`},
		{Path{"a.b", "c/d", "e[0]", `q"t`, "tab\t"}, `body["a.b"]["c/d"]["e[0]"]["q\"t"]["tab\t"]`},
		{Path{"html", "<b>&"}, `html["<b>&"]`},
		{Path{"x", 0, 1}, "x[0][1]"},
		// A first key spelled like the root is not the root.
		{Path{"body"}, `body["body"]`},
		{Path{"body", 0}, `body["body"][0]`},
		{Path{"x", "body"}, "x.body"},
	} {
		if got := FormatPath("body", c.path); got != c.want {
			t.Errorf("%#v: %s, want %s", c.path, got, c.want)
		}
	}
}

// An object key "0" and the index 0 stay different segments from WithPath to the report.
func TestTypedSegments(t *testing.T) {
	key := WithPath("labels", WithPath("0", problemf(ProblemType, "x")))
	index := WithPath("labels", WithPath(0, problemf(ProblemType, "x")))
	var k, i *DecodeError
	errors.As(key, &k)
	errors.As(index, &i)
	if k.Path != i.Path {
		t.Fatalf("both pointers are /labels/0: %s %s", k.Path, i.Path)
	}
	ks, _ := k.Segments()
	is, _ := i.Segments()
	if fmt.Sprintf("%#v", ks) == fmt.Sprintf("%#v", is) {
		t.Fatal("typed segments must differ")
	}
	if FormatPath("body", ks) != `labels["0"]` || FormatPath("body", is) != "labels[0]" {
		t.Fatal(FormatPath("body", ks), FormatPath("body", is))
	}
	// A DecodeError built by an application without segments is untyped.
	d := one(t, Diagnose(&DecodeError{Path: "/a/0", Err: errors.New("bad")}, expose))
	if !d.Untyped || d.Pointer != "/a/0" || d.FormatPath(expose) != "body/a/0" {
		t.Fatalf("%+v", d)
	}
}

// decodeObject decodes {"a": string, "b"?: int32 | null, "c"?: "x", "d": int8} like generated code.
func decodeObject(data string) error {
	r, err := NewObjectReader([]byte(data))
	if err != nil {
		return err
	}
	var a string
	var b *Nullable[int32]
	var c *string
	var d int8
	ReadRequired(r, "a", &a, StringCodec)
	ReadOptional(r, "b", &b, NullableCodec(IntCodec[int32]()))
	ReadOptional(r, "c", &c, LiteralCodec(StringCodec, "x"))
	ReadRequired(r, "d", &d, IntCodec[int8]())
	return r.Finish(RejectUnknown)
}

func message(t *testing.T, err error) string {
	t.Helper()
	return one(t, Diagnose(err, expose)).Message
}

func TestReadableDecodeMessages(t *testing.T) {
	for _, c := range []struct {
		name string
		err  error
		want string
	}{
		{"required", decodeObject(`{"d":1}`), "is required"},
		{"unknown property", decodeObject(`{"a":"","d":1,"z":1}`), "is not a field of the object"},
		{"wrong type", decodeObject(`{"a":5,"d":1}`), "must be a string"},
		{"nullable integer", decodeObject(`{"a":"","b":"x","d":1}`), "must be an integer or null"},
		{"integer given a fraction", decodeObject(`{"a":"","b":1.5,"d":1}`), "must be an integer or null"},
		{"literal of another type", decodeObject(`{"a":"","c":5,"d":1}`), `must be "x"`},
		{"literal", decodeObject(`{"a":"","c":"y","d":1}`), `must be "x"`},
		{"positive overflow", decodeObject(`{"a":"","d":300}`), "must be at most 127"},
		{"negative overflow", decodeObject(`{"a":"","d":-300}`), "must be at least -128"},
		{"two values", EnumError("c", "a", "b"), `must be "a" or "b"`},
		{"three values", EnumError("d", "a", "b", "c"), `must be one of "a", "b", "c"`},
		{"discriminator", WithPath("kind", DiscriminatorError("toy", "book", "gift")), `must be "book" or "gift"`},
		{"syntax", decodeObject(`{"a":`), "is not valid JSON"},
	} {
		t.Run(c.name, func(t *testing.T) {
			if got := message(t, c.err); got != c.want {
				t.Errorf("%q, want %q (error %v)", got, c.want, c.err)
			}
		})
	}
	// A missing discriminator with its declared values.
	_, err := ReadDiscriminatorOf([]byte(`{"x":1}`), "kind", "book", "gift")
	if got := message(t, err); got != `is required and must be "book" or "gift"` {
		t.Error(got)
	}
	_, err = ReadDiscriminatorOf([]byte(`{"kind":1}`), "kind", "book")
	if got := message(t, err); got != `must be "book"` {
		t.Error(got)
	}
	// A union whose variants accept other JSON types: a summary of them.
	union := []UnionVariant{
		{Name: "S", Kinds: []JSONKind{KindString}, Try: func([]byte) (func(), bool, error) { return nil, false, errors.New("no") }},
		{Name: "A", Kinds: []JSONKind{KindArray}, Types: []string{"array"}, Try: func([]byte) (func(), bool, error) { return nil, false, errors.New("no") }},
		{Name: "I", Kinds: []JSONKind{KindNumber}, Types: []string{"integer"}, Try: func([]byte) (func(), bool, error) { return nil, false, errors.New("no") }},
	}
	if got := message(t, DecodeUnion([]byte(`true`), union)); got != "must be a string, an array or an integer" {
		t.Error(got)
	}
	// Enum members recorded for a value of another JSON type.
	if got := message(t, WithDeclaredValues(problemf(ProblemType, "x"), "red", "green")); got != `must be "red" or "green"` {
		t.Error(got)
	}
}

func TestReadableValidationMessages(t *testing.T) {
	v := NewValidator()
	Maximum(v.At("max"), 500, 100, false)
	Minimum(v.At("min"), 0, 1, false)
	Maximum(v.At("xmax"), 1.0, 1.0, true)
	Minimum(v.At("xmin"), 0.5, 0.5, true)
	MaxLength(v.At("maxlen"), "ab", 1)
	MinLength(v.At("minlen"), "", 2)
	MaxItems(v.At("maxitems"), []int{1, 2}, 1)
	MinItems(v.At("minitems"), []int{}, 3)
	Pattern(v.At("pattern"), "x", CompilePattern(`^\d+$`, `^\d+$`))
	MaximumRat(v.At("exact"), RatBound("12345678901234567890.6"), RatBound("12345678901234567890.5"), false)
	MinimumRat(v.At("half"), RatBound("0"), RatBound("0.5"), false)
	OneOf(v.At("enum"), "c", "a", "b")
	v.At("custom").Add("vat", "must be a valid VAT number")
	SafeInt(v.At("safe"), -1<<60)
	rep := Diagnose(v.Err(), expose)
	var got []string
	for _, d := range rep.Problems() {
		got = append(got, d.FormatPath(expose)+": "+d.Message)
	}
	sameLines(t, got,
		"max: must be at most 100",
		"min: must be at least 1",
		"xmax: must be less than 1",
		"xmin: must be greater than 0.5",
		"maxlen: must be at most 1 character long",
		"minlen: must be at least 2 characters long",
		"maxitems: must have at most 1 item",
		"minitems: must have at least 3 items",
		`pattern: must match the pattern "^\\d+$"`,
		"exact: must be at most 12345678901234567890.5",
		"half: must be at least 0.5",
		`enum: must be "a" or "b"`,
		"custom: must be a valid VAT number",
		"safe: must be at least -9007199254740991",
	)
}

func TestValueFormatting(t *testing.T) {
	for _, c := range []struct {
		values []any
		want   string
	}{
		{[]any{"a"}, `"a"`},
		{[]any{"a", "a", "b"}, `"a" or "b"`},
		{[]any{"1", 1, json.Number("1.0"), 1.5, true, nil}, `one of "1", 1, 1.5, true, null`},
		{[]any{float64(1e300), 0.0000001, json.Number("100")}, "one of 1e300, 1e-7, 100"},
		{[]any{json.Number("18446744073709551615")}, "18446744073709551615"},
		{[]any{"tab\t\"q\"<"}, `"tab\t\"q\"<"`},
	} {
		if got := listValues(c.values); got != c.want {
			t.Errorf("%v: %s, want %s", c.values, got, c.want)
		}
	}
	if got, _ := formatDecimal(strings.Repeat("9", 200)); len(got) > maxNumberText+len("…") || !strings.HasSuffix(got, "…") {
		t.Errorf("unbounded: %d", len(got))
	}
	if typePhrase([]string{"string", "integer", "null"}) != "a string, an integer or null" {
		t.Error(typePhrase([]string{"string", "integer", "null"}))
	}
}

func TestJSONSourceValuesAndPositions(t *testing.T) {
	doc := `{"a": 1.0, "b":1e0, "c":"1", "d": null, "e":"té\"x", "list":[ 10 , {"k":true} ], "o":{}, "0":"key"}`
	src := JSONSource([]byte(doc))
	check := func(p Path, key bool, state SourceState, text string) {
		t.Helper()
		v := src.Lookup(SourceRequest{Path: p, Key: key})
		if v.State != state || v.Text != text {
			t.Errorf("%v key=%v: %+v, want %v %q", p, key, v, state, text)
		}
		if v.State == SourcePresent && v.Positioned && !strings.HasPrefix(doc[v.Offset:], text) {
			t.Errorf("%v: offset %d does not start %q", p, v.Offset, text)
		}
	}
	check(Path{"a"}, false, SourcePresent, "1.0")
	check(Path{"b"}, false, SourcePresent, "1e0")
	check(Path{"c"}, false, SourcePresent, `"1"`)
	check(Path{"d"}, false, SourceNull, "null")
	check(Path{"e"}, false, SourcePresent, `"té\"x"`)
	check(Path{"list", 0}, false, SourcePresent, "10")
	check(Path{"list", 1, "k"}, false, SourcePresent, "true")
	check(Path{"list", 1, "k"}, true, SourcePresent, `"k"`)
	check(Path{"0"}, false, SourcePresent, `"key"`)
	check(Path{"list", 5}, false, SourceUnavailable, "")
	check(Path{0}, false, SourceUnavailable, "")
	missing := src.Lookup(SourceRequest{Path: Path{"o", "x"}})
	if missing.State != SourceMissing || !missing.Positioned || doc[missing.Offset] != '}' {
		t.Errorf("missing: %+v", missing)
	}
	// Root arrays, duplicates, malformed input.
	if v := JSONSource([]byte(`[1, [2, 3]]`)).Lookup(SourceRequest{Path: Path{1, 1}}); v.Text != "3" {
		t.Errorf("%+v", v)
	}
	dup := JSONSource([]byte(`{"a":1,"a":2}`))
	if v := dup.Lookup(SourceRequest{Path: Path{"a"}}); v.State != SourceUnavailable {
		t.Errorf("duplicate value: %+v", v)
	}
	if v := dup.Lookup(SourceRequest{Path: Path{"a"}, Key: true}); v.Offset != 7 {
		t.Errorf("duplicate key at its second occurrence: %+v", v)
	}
	bad := JSONSource([]byte(`{"a":1,"b":tru`))
	if v := bad.Lookup(SourceRequest{Path: Path{"a"}}); v.Text != "1" {
		t.Errorf("before the error: %+v", v)
	}
	if v := bad.Lookup(SourceRequest{Path: Path{"b"}}); v.State != SourceUnavailable {
		t.Errorf("after the error: %+v", v)
	}
	// UTF-8-safe truncation.
	long := JSONSource([]byte(`{"s":"` + strings.Repeat("é", 50) + `"}`)).Lookup(SourceRequest{Path: Path{"s"}, MaxBytes: 10})
	if !long.Truncated || long.Text != `"éééé…` {
		t.Errorf("%+v", long)
	}
}

// Problems follow the source: keys before values, containers before their contents, missing
// properties at the end of their object (after nested problems), equal positions as found.
func TestSourceOrdering(t *testing.T) {
	inner := func(data []byte) error {
		r, err := NewObjectReader(data)
		if err != nil {
			return err
		}
		var x, y string
		ReadRequired(r, "x", &x, StringCodec)
		ReadRequired(r, "y", &y, StringCodec)
		return r.Finish(RejectUnknown)
	}
	outer := func(data string) error {
		r, err := NewObjectReader([]byte(data))
		if err != nil {
			return err
		}
		var a, b string
		var o struct{}
		var z int8
		ReadRequired(r, "a", &a, StringCodec)
		ReadRequired(r, "b", &b, StringCodec)
		ReadRequired(r, "o", &o, Codec[struct{}]{Decode: func(d []byte) (struct{}, error) { return struct{}{}, inner(d) }})
		ReadRequired(r, "z", &z, IntCodec[int8]())
		return r.Finish(RejectUnknown)
	}
	data := `{"z": 999, "o": {"extra": 1, "x": 5}, "unknown": true}`
	err := outer(data)
	rep := Diagnose(err, DiagnosticOptions{Source: JSONSource([]byte(data)), ExposeValues: true})
	sameLines(t, reportLines(rep, expose),
		"z: must be at most 127, got 999",
		`o.extra: is not a field of the object, got "extra"`,
		"o.x: must be a string, got 5",
		"o.y: is required",
		`unknown: is not a field of the object, got "unknown"`,
		"a: is required",
		"b: is required",
	)
}

func TestApplicationProblemsAndSuppression(t *testing.T) {
	v := NewValidator()
	for _, p := range []Path{{"items", 0, "version"}, {"items", 0, "filter"}, {"items", 0, "quantity"}, {"items", 1, "quantity"}, {"items", 10, "quantity"}, {"labels", "0"}} {
		x := v
		for _, s := range p {
			x = x.At(s)
		}
		x.Add("minimum", "too small")
	}
	data := `{"items":[{"version":99,"filter":{},"quantity":0},{"quantity":0},{},{},{},{},{},{},{},{},{"quantity":0}],"labels":{"0":0}}`
	rep := Diagnose(v.Err(), DiagnosticOptions{Source: JSONSource([]byte(data)), ExposeValues: true})
	rep.Add(Diagnostic{Path: Path{"items", 0, "version"}, Message: "unsupported version"}, Scope{Path: Path{"items", 0}, Subtree: true})
	rep.Add(Diagnostic{Path: Path{"items", 1}, Message: "kept: application problems are not suppressed by default"})
	rep.Suppress(Scope{Path: Path{"items", 1}, Subtree: true})
	rep.Suppress(Scope{Path: Path{"labels", 0}}) // index 0, not key "0"
	sameLines(t, reportLines(rep, DiagnosticOptions{ExposeValues: true}),
		"items[0].version: unsupported version, got 99",
		`items[1]: kept: application problems are not suppressed by default, got {"quantity":0}`,
		"items[10].quantity: too small, got 0",
		`labels["0"]: too small, got 0`,
	)
	if len(rep.Generated()) != 6 || rep.Err() == nil {
		t.Fatal("the original problems stay accessible")
	}
	// Overlapping scopes and an application scope.
	rep.Suppress(Scope{Path: Path{"items"}, Subtree: true, Application: true}, Scope{Path: Path{"items", 10}, Subtree: true})
	sameLines(t, reportLines(rep, expose), `labels["0"]: too small, got 0`)
}

func TestExposureAndRedaction(t *testing.T) {
	err := decodeObject(`{"a":5,"d":1}`)
	src := JSONSource([]byte(`{"a":5,"d":1}`))
	if d := one(t, Diagnose(err, DiagnosticOptions{Source: src})); d.Value.State != SourceRedacted || d.Value.Text != "" || d.Format(DiagnosticOptions{}) != "a: must be a string" {
		t.Fatalf("values are withheld by default: %+v", d)
	}
	redact := DiagnosticOptions{Source: src, ExposeValues: true, Redact: func(d *Diagnostic) bool { return d.Path[0] == "a" }}
	if d := one(t, Diagnose(err, redact)); d.Value.State != SourceRedacted {
		t.Fatalf("%+v", d)
	}
	if d := one(t, Diagnose(err, DiagnosticOptions{Source: src, ExposeValues: true})); d.Value.Text != "5" || !d.Value.Positioned || d.Value.Offset != 5 {
		t.Fatalf("%+v", d)
	}
}

// A custom source: the decoder received normalized input; the client's input is reported.
type mapSource map[string]SourceValue

func (m mapSource) Lookup(r SourceRequest) SourceValue {
	b, _ := json.Marshal(r.Path)
	if v, ok := m[string(b)]; ok {
		return v
	}
	return SourceValue{} // unknown: never the normalized input
}

func TestCustomSources(t *testing.T) {
	normalized := `{"a":5,"d":1000}`
	err := decodeObject(normalized)
	src := mapSource{`["a"]`: {State: SourcePresent, Text: `"5"`}}
	rep := Diagnose(err, DiagnosticOptions{Source: src, ExposeValues: true})
	sameLines(t, reportLines(rep, expose), `a: must be a string, got "5"`, "d: must be at most 127")
	// Concurrent reports with different sources.
	var wg sync.WaitGroup
	for i := 0; i < 20; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			text := fmt.Sprint(i)
			r := Diagnose(err, DiagnosticOptions{Source: JSONSource([]byte(`{"a":` + text + `,"d":1000}`)), ExposeValues: true})
			if got := r.Problems()[0].Value.Text; got != text {
				t.Errorf("%s: %s", text, got)
			}
		}(i)
	}
	wg.Wait()
}

func TestReportLimits(t *testing.T) {
	v := NewValidator()
	for i := 0; i < 50; i++ {
		v.At(i).Add("minimum", "x")
	}
	rep := Diagnose(v.Err(), DiagnosticOptions{MaxProblems: 10})
	if len(rep.Problems()) != 10 || !rep.Incomplete {
		t.Fatalf("%d %v", len(rep.Problems()), rep.Incomplete)
	}
	// A large value is bounded.
	big := `{"a":` + strings.Repeat("1", 10000) + `,"d":1}`
	d := one(t, Diagnose(decodeObject(`{"a":1,"d":1}`), DiagnosticOptions{Source: JSONSource([]byte(big)), ExposeValues: true, MaxValueBytes: 20}))
	if !d.Value.Truncated || len(d.Value.Text) > 20+len("…") {
		t.Fatalf("%+v", d.Value)
	}
}

// A collection that stopped at MaxCollectedErrors makes the report incomplete, also when the
// problems it kept fit the report.
func TestReportOfTruncatedCollection(t *testing.T) {
	items := func(n int) string {
		return "[" + strings.TrimSuffix(strings.Repeat(`"x",`, n), ",") + "]"
	}
	codec := ArrayCodec(IntCodec[int32]())
	_, err := codec.Decode([]byte(items(MaxCollectedErrors)))
	if rep := Diagnose(err, DiagnosticOptions{MaxProblems: 1000}); rep.Incomplete || len(rep.Problems()) != MaxCollectedErrors {
		t.Fatalf("complete collection: %v %d", rep.Incomplete, len(rep.Problems()))
	}
	_, err = codec.Decode([]byte(items(MaxCollectedErrors + 5)))
	if rep := Diagnose(WithPartial(err, nil), DiagnosticOptions{MaxProblems: 1000}); !rep.Incomplete || len(rep.Problems()) != MaxCollectedErrors {
		t.Fatalf("truncated collection: %v %d", rep.Incomplete, len(rep.Problems()))
	}
	// Nested below a path.
	if rep := Diagnose(WithPath("a", err), DiagnosticOptions{MaxProblems: 1000}); !rep.Incomplete {
		t.Fatal("nested truncated collection")
	}
}

// VariantError stays comparable with == (diagnostic metadata added no slices to it).
var _ = VariantError{} == VariantError{}

// The diagnostic handler and Report.WriteProblem answer with the status of the default handler.
func TestDiagnosticHandlerStatus(t *testing.T) {
	for _, c := range []struct {
		err  error
		want int
	}{
		{Unauthenticated(errors.New("bad token")), 401},
		{&RequestError{Kind: ErrBodyTooLarge, Err: errors.New("too large")}, 413},
		{fmt.Errorf("wrapped: %w", errors.Join(ParamError("query", "n", RequiredError("missing")), Unauthenticated(errors.New("x")))), 400},
	} {
		def, diag := httptest.NewRecorder(), httptest.NewRecorder()
		req := httptest.NewRequest("GET", "/", nil)
		DefaultRequestErrorHandler(def, req, c.err)
		DiagnosticRequestErrorHandler(expose)(diag, req, c.err)
		if def.Code != c.want || diag.Code != def.Code {
			t.Errorf("%v: default %d, diagnostic %d, want %d", c.err, def.Code, diag.Code, c.want)
		}
	}
}
