package gen

import (
	"reflect"
	"testing"

	"example.com/gen/tsgo"
)

// Paths, values and positions of a generated server's problems.

func TestPathsAndValues(t *testing.T) {
	rep := check(t, "/profiles", `{"display_name":"","labels":{"0":"x","a b":1.5,"é":2,"":true},"pair":["a","b"],"tags":[],"nickname":null,"count":0,"note":"","address":{"city":"x"}}`,
		`labels["0"]: must be an integer, got "x"`,
		`labels["a b"]: must be an integer, got 1.5`,
		`labels[""]: must be an integer, got true`,
		`pair[1]: must be an integer, got "b"`,
		`tags: must have at least 1 item, got []`,
		`count: must be at least 1, got 0`,
		`note: must be at least 1 character long, got ""`,
		`address.city: must be at least 2 characters long, got "x"`,
		// Missing properties: at the end of their object, in declaration order.
		`address.street: is required`,
		`address.zip: is required`,
	)
	ps := rep.Problems()
	// The record key "0" is a string segment, the tuple position 1 an index.
	if !reflect.DeepEqual(ps[0].Path, tsgo.Path{"labels", "0"}) || !reflect.DeepEqual(ps[3].Path, tsgo.Path{"pair", 1}) {
		t.Fatalf("paths %#v %#v", ps[0].Path, ps[3].Path)
	}
	if ps[0].Pointer != "/labels/0" || ps[3].Pointer != "/pair/1" {
		t.Fatalf("pointers %q %q", ps[0].Pointer, ps[3].Pointer)
	}
	// Missing values have no text, and are positioned at the end of their object.
	street := ps[8]
	if street.Value.State != tsgo.SourceMissing || street.Value.Text != "" || !street.Value.Positioned || street.Value.Offset <= ps[7].Value.Offset {
		t.Fatalf("missing street %+v", street.Value)
	}
	// Existing details are unchanged and accessible.
	if street.Detail.Path != "/address/street" || street.Detail.Constraint != "required" {
		t.Fatalf("detail %+v", street.Detail)
	}
}

func TestMissingNullEmptyZero(t *testing.T) {
	rep := check(t, "/profiles", `{"display_name":null,"count":0,"note":"","nickname":null}`,
		`display_name: must be a string, got null`,
		`count: must be at least 1, got 0`,
		`note: must be at least 1 character long, got ""`,
	)
	ps := rep.Problems()
	if ps[0].Value.State != tsgo.SourceNull || ps[1].Value.State != tsgo.SourcePresent || ps[2].Value.Text != `""` {
		t.Fatalf("values %+v", ps)
	}
	check(t, "/profiles", `{}`, `display_name: is required`)
}

func TestSourceSpelling(t *testing.T) {
	// Numbers, escapes and whitespace as the client wrote them: 1, 1.0, 1e0 and "1" differ.
	check(t, "/profiles", `{"display_name":"A", "count" : 0.0e0, "labels":{"a":1.50,"b":"1","c":1E400}, "pair":["é", "b\n"]}`,
		`count: must be at least 1, got 0.0e0`,
		`labels.a: must be an integer, got 1.50`,
		`labels.b: must be an integer, got "1"`,
		`labels.c: must be at most 2147483647, got 1E400`,
		`pair[1]: must be an integer, got "b\n"`,
	)
	// Large exact numbers are not rounded; the schema bound is preferred to the int32 bound.
	check(t, "/profiles", `{"display_name":"x","count":-123456789012345678901234567890}`,
		`count: must be at least 1, got -123456789012345678901234567890`,
	)
	check(t, "/profiles", `{"display_name":"x","labels":{"n":-123456789012345678901234567890}}`,
		`labels.n: must be at least -2147483648, got -123456789012345678901234567890`,
	)
}

func TestKeysAndWireNames(t *testing.T) {
	rep := check(t, "/profiles", `{"displayName":"x","address":{"street":"s","city":"ab","zip":"z","zip ":1}}`,
		`displayName: is not a field of the request (fields: display_name, labels, pair, tags, nickname, count, note, address), got "displayName"`,
		`address["zip "]: is not a field of Address (fields: street, city, zip), got "zip "`,
		`display_name: is required`,
	)
	ps := rep.Problems()
	if !ps[0].Key || ps[0].Value.Offset != 1 || ps[0].Object != "the request" || len(ps[0].Fields) != 8 {
		t.Fatalf("key problem %+v", ps[0])
	}
}

func TestRootArray(t *testing.T) {
	check(t, "/batch", `[{"display_name":"a","count":0},{"x":1}]`,
		`body[0].count: must be at least 1, got 0`,
		`body[1].x: is not a field of Profile (fields: display_name, labels, pair, tags, nickname, count, note, address), got "x"`,
		`body[1].display_name: is required`,
	)
	check(t, "/batch", `{"a":1}`, `body: must be an array, got {"a":1}`)
}

func TestMalformedJSON(t *testing.T) {
	// Syntax errors have no position in an unparsable source: the value is unavailable.
	rep := check(t, "/library", `{"docs":[{"type":"doc","version":1,"title":"x"}`, `docs: is not valid JSON`)
	if v := rep.Problems()[0].Value; v.State != tsgo.SourceUnavailable || v.Positioned {
		t.Fatalf("value %+v", v)
	}
}

func TestUnionDiagnostics(t *testing.T) {
	rep := check(t, "/library", `{"docs":[{"type":"doc","version":2,"title":"ab","pages":"x"},{"type":"doc","version":3},{"type":"doc","version":1,"title":5},{"type":"doc"},{"title":"x"},5],"shapes":[{"kind":"group","members":[{"kind":"circle","radius":-1},{"kind":"group","members":[{"kind":"circle","radius":"r"}]},{"kind":"square"}]}],"pets":[{"kind":"cat","lives":"9","fur":1},{"kind":"dog","nmae":"x"},{}],"owner":{"name":"a","age":3}}`,
		// Variants identified by a combination of constants, labelled by the template.
		`docs[0].title (doc 2): must be at least 3 characters long, got "ab"`,
		`docs[0].pages (doc 2): must be an integer, got "x"`,
		`docs[1].version: must be 1 or 2, got 3`,
		`docs[2].title (doc 1): must be a string, got 5`,
		`docs[3].version: is required and must be 1 or 2`,
		`docs[4].type: is required and must be "doc"`,
		`docs[5]: must be an object, got 5`,
		// Nested and recursive unions: the innermost identified variant is shown.
		`shapes[0].members[0].radius (circle): must be at least 0, got -1`,
		`shapes[0].members[1].members[0].radius (circle): must be a number, got "r"`,
		`shapes[0].members[2].kind (group): must be "circle" or "group", got "square"`,
		// An explicit label, and an object name.
		`pets[0].lives (kitty): must be an integer, got "9"`,
		`pets[0].fur (kitty): is not a field of kitty (fields: kind, lives), got "fur"`,
		`pets[1].nmae (dog): is not a field of dog (fields: kind, name), got "nmae"`,
		`pets[1].name (dog): is required`,
		`pets[2].kind: is required and must be "cat" or "dog"`,
		`owner.age: is not a field of owner record (fields: name), got "age"`,
	)
	ps := rep.Problems()
	// The complete context, outermost first, with typed positions.
	inner := ps[8]
	want := []tsgo.VariantContext{
		{Path: tsgo.Path{"shapes", 0}, Variant: "Group", Label: "group"},
		{Path: tsgo.Path{"shapes", 0, "members", 1}, Variant: "Group", Label: "group"},
		{Path: tsgo.Path{"shapes", 0, "members", 1, "members", 0}, Variant: "Circle", Label: "circle"},
	}
	if !reflect.DeepEqual(inner.Variants, want) {
		t.Fatalf("variants %#v", inner.Variants)
	}
	// Unidentified variants assert none; their candidates are kept.
	if d := ps[2]; len(d.Variants) != 0 || !reflect.DeepEqual(d.Candidates, []string{"doc 1", "doc 2"}) {
		t.Fatalf("unidentified %+v", d)
	}
	// No variant accepts a number: none was tried.
	if d := ps[6]; len(d.Variants) != 0 || len(d.Candidates) != 0 || d.Constraint != "union" {
		t.Fatalf("no variant %+v", d)
	}
	// Existing union metadata is unchanged.
	if d := ps[1].Detail; d.Variant != "V2" || !reflect.DeepEqual(d.Unions, []tsgo.UnionChoice{{Path: "/docs/0", Variant: "V2"}}) {
		t.Fatalf("unions %#v", d.Unions)
	}
}

func TestUnionSelectionUnchanged(t *testing.T) {
	for _, body := range []string{
		`{"docs":[{"type":"doc","version":1,"title":"x"},{"type":"doc","version":2,"title":"abc","pages":1}]}`,
		`{"shapes":[{"kind":"group","members":[{"kind":"circle","radius":0}]}],"pets":[{"kind":"cat","lives":9}]}`,
	} {
		s := &server{}
		if code, rep := post(t, s, "/library", body, exposed); code != 204 || !s.called || rep != nil {
			t.Fatalf("%s: status %d", body, code)
		}
	}
}

func TestParameters(t *testing.T) {
	s := &server{}
	req := request("GET", "/search?limit=0", "")
	req.Header.Set("x-tag", "c")
	code, rep := serve(t, s, nil, req, exposed)
	if code != 400 || s.called {
		t.Fatalf("status %d", code)
	}
	expectLines(t, lines(rep, exposed),
		`header["x-tag"]: must be "a" or "b", got "c"`,
		`query.limit: must be at least 1, got "0"`,
	)
	_, rep = serve(t, s, nil, request("GET", "/search?limit=abc", ""), exposed)
	expectLines(t, lines(rep, exposed), `query.limit: must be an integer, got "abc"`)
	_, rep = serve(t, s, nil, request("GET", "/search", ""), exposed)
	expectLines(t, lines(rep, exposed), `query.limit: is required`)
	if v := rep.Problems()[0].Value; v.State != tsgo.SourceMissing || v.Positioned {
		t.Fatalf("value %+v", v)
	}
}

func TestVisibilityProjection(t *testing.T) {
	// The read-only id is not a field of the request representation.
	check(t, "/shelves", `{"widget":{"id":"w1","name":"a"}}`,
		`widget.id: is not a field of Widget (fields: name), got "id"`,
	)
}
