package gen

import (
	"encoding/json"
	"reflect"
	"strings"
	"testing"
	"time"

	"example.com/gen/tsgo"
)

func decode[T any](t *testing.T, s string) T {
	t.Helper()
	var v T
	if err := json.Unmarshal([]byte(s), &v); err != nil {
		t.Fatalf("decode %s: %v", s, err)
	}
	return v
}

// getters lists the methods of a type whose name starts with Get.
func getters(v any) []string {
	var out []string
	rt := reflect.TypeOf(v)
	for i := 0; i < rt.NumMethod(); i++ {
		if name := rt.Method(i).Name; strings.HasPrefix(name, "Get") {
			out = append(out, name)
		}
	}
	return out
}

func sameStrings(t *testing.T, what string, got, want []string) {
	t.Helper()
	if strings.Join(got, ",") != strings.Join(want, ",") {
		t.Errorf("%s: got %v, want %v", what, got, want)
	}
}

func TestGettersReturnDeclaredDefaults(t *testing.T) {
	var w Widget
	if w.GetSize() != 1 || w.GetLabel() != "w" || w.GetColor() != ColorGreen || w.GetRatio() != float32(0.1) {
		t.Fatalf("scalar defaults: %v %q %v %v", w.GetSize(), w.GetLabel(), w.GetColor(), w.GetRatio())
	}
	if n, ok := w.GetNote().Get(); !ok || n != "n" {
		t.Fatalf("nullable default: %v %v", n, ok)
	}
	if !w.GetCleared().IsNull() {
		t.Fatal("a null default reads as null")
	}
	if got := w.GetTags(); !reflect.DeepEqual(got, []string{"a", "b"}) {
		t.Fatalf("array default: %v", got)
	}
	if got := w.GetLabels(); !reflect.DeepEqual(got, map[string]string{"k": "v"}) {
		t.Fatalf("record default: %v", got)
	}
	inner := w.GetInner()
	if inner.X == nil || *inner.X != 5 || inner.Y != nil || inner.GetX() != 5 {
		t.Fatalf("model default: %+v", inner)
	}
	want := time.Date(2024, 1, 2, 3, 4, 5, 0, time.UTC)
	if !w.GetWhen().Equal(want) || !w.GetStamp().Equal(want) {
		t.Fatalf("date-time defaults (RFC 3339 and Unix timestamp encodings): %v %v", w.GetWhen(), w.GetStamp())
	}
	if w.GetBig().String() != "123456789012345678901234567890.5" {
		t.Fatalf("exact decimal default: %v", w.GetBig())
	}
	// Reading never changes the value: absent stays absent, on the wire too.
	if w.Size != nil || w.Note != nil || w.Tags != nil || w.Inner != nil {
		t.Fatal("a getter set a field")
	}
	if b, _ := json.Marshal(w); string(b) != `{"required":0}` {
		t.Fatalf("encoding changed: %s", b)
	}
}

func TestGettersReturnPresentValues(t *testing.T) {
	w := decode[Widget](t, `{"required":1,"size":0,"label":"","note":null,"cleared":"set","tags":[],"inner":{},"color":"red"}`)
	if w.GetSize() != 0 || w.GetLabel() != "" || w.GetColor() != ColorRed {
		t.Fatalf("present zero values: %v %q %v", w.GetSize(), w.GetLabel(), w.GetColor())
	}
	if !w.GetNote().IsNull() {
		t.Fatal("an explicit null must not be replaced by the default")
	}
	if c, ok := w.GetCleared().Get(); !ok || c != "set" {
		t.Fatalf("value of a property whose default is null: %v %v", c, ok)
	}
	if got := w.GetTags(); got == nil || len(got) != 0 {
		t.Fatalf("an empty array is a value: %#v", got)
	}
	if inner := w.GetInner(); inner.X != nil || inner.GetX() != 2 {
		t.Fatalf("a present model is returned as stored (its own getters apply its defaults): %+v", inner)
	}
}

// The getters return what ApplyDefaults stores, for absent and present properties.
func TestGettersMatchApplyDefaults(t *testing.T) {
	for _, input := range []string{`{"required":1}`, `{"required":1,"size":9,"note":null,"tags":["x"],"labels":{},"color":"red","ratio":2.5}`} {
		w := decode[Widget](t, input)
		applied := w
		applied.ApplyDefaults()
		pairs := []struct {
			name      string
			got, want any
		}{
			{"size", w.GetSize(), *applied.Size},
			{"label", w.GetLabel(), *applied.Label},
			{"note", w.GetNote(), *applied.Note},
			{"cleared", w.GetCleared(), *applied.Cleared},
			{"tags", w.GetTags(), *applied.Tags},
			{"labels", w.GetLabels(), *applied.Labels},
			{"inner", w.GetInner(), *applied.Inner},
			{"color", w.GetColor(), *applied.Color},
			{"when", w.GetWhen(), *applied.When},
			{"stamp", w.GetStamp(), *applied.Stamp},
			{"big", w.GetBig(), *applied.Big},
			{"ratio", w.GetRatio(), *applied.Ratio},
		}
		for _, p := range pairs {
			if !reflect.DeepEqual(p.got, p.want) {
				t.Errorf("%s: %s: getter %#v, ApplyDefaults %#v", input, p.name, p.got, p.want)
			}
		}
		// Reading does not apply defaults: the decoded value is unchanged.
		if b, _ := json.Marshal(w); !tsgo.EquivalentJSON(b, []byte(input)) {
			t.Errorf("%s: encoding changed to %s", input, b)
		}
	}
}

func TestMutableDefaultsAreNeverShared(t *testing.T) {
	var w Widget
	tags := w.GetTags()
	tags[0] = "changed"
	labels := w.GetLabels()
	labels["k"] = "changed"
	labels["new"] = "x"
	inner := w.GetInner()
	*inner.X = 99
	if w.GetTags()[0] != "a" || w.GetLabels()["k"] != "v" || len(w.GetLabels()) != 1 || w.GetInner().GetX() != 5 {
		t.Fatal("a mutation of one result changed later results")
	}
	// Nor with the values ApplyDefaults stores.
	var applied Widget
	applied.ApplyDefaults()
	(*applied.Tags)[1] = "changed"
	if w.GetTags()[1] != "b" {
		t.Fatal("ApplyDefaults and the getter share a default")
	}
}

func TestGetterSet(t *testing.T) {
	// Required properties (even with a default) and optional ones without a default have no getter.
	sameStrings(t, "Widget", getters(Widget{}), []string{"GetBig", "GetCleared", "GetColor", "GetInner", "GetLabel", "GetLabels", "GetNote", "GetRatio", "GetSize", "GetStamp", "GetTags", "GetWhen"})
	// Fields keep their names; the getter of size gives way to the field GetSize.
	sameStrings(t, "Clash", getters(Clash{}), []string{"GetSize_"})
	c := Clash{GetSize: tsgo.Ptr("field")}
	if c.GetSize_() != 3 || *c.GetSize != "field" {
		t.Fatal("collision")
	}
	// Inherited properties (flattened) have getters in derived models.
	sameStrings(t, "Derived", getters(Derived{}), []string{"GetExtra", "GetLevel"})
	if d := (Derived{}); d.GetLevel() != 1 || d.GetExtra() != "e" {
		t.Fatal("inherited default")
	}
	// Visibility projections have the getters of their properties; a merge patch has none
	// (absent means "unchanged", so there is no default to read).
	sameStrings(t, "ItemCreate", getters(ItemCreate{}), []string{"GetName", "GetSecret"})
	sameStrings(t, "ItemRead", getters(ItemRead{}), []string{"GetID", "GetName"})
	sameStrings(t, "ItemUpdateMergePatch", getters(ItemUpdateMergePatch{}), nil)
	if (ItemRead{}).GetID() != "generated" || (ItemCreate{}).GetSecret() != "s" {
		t.Fatal("visibility defaults")
	}
}

func TestGettersInCollections(t *testing.T) {
	b := decode[Bag](t, `{"items":[{},{"x":1}],"byName":{"a":{},"b":{"x":-1}}}`)
	if b.Items[0].GetX() != 2 || b.Items[1].GetX() != 1 || b.ByName["a"].GetX() != 2 || b.ByName["b"].GetX() != -1 {
		t.Fatal("getters of models in arrays and records")
	}
	if b.First != nil {
		t.Fatal("absent")
	}
}

func TestUnsetUnionsReportFalse(t *testing.T) {
	var s Shape
	if v, ok := s.GetName(); ok || v != "" {
		t.Fatal("GetName of an unset union")
	}
	if v, ok := s.GetSides(); ok || v != 0 {
		t.Fatal("a default is never fabricated for an unset union")
	}
	if v, ok := s.GetColor(); ok || v != nil {
		t.Fatal("GetColor of an unset union")
	}
	if v, ok := s.GetNote(); ok || !v.IsNull() {
		t.Fatal("GetNote of an unset union")
	}
	// A nested union that is unset reports false through the outer union.
	o := NewOuterShape(Shape{})
	if _, ok := o.GetName(); ok {
		t.Fatal("unset nested union")
	}
	for _, u := range []interface{ GetName() (string, bool) }{Outer{}, Pet{}, Wrapped{}, Open{}, AnimalUnion{}, Twin{}} {
		if _, ok := u.GetName(); ok {
			t.Fatalf("%T: unset union", u)
		}
	}
}

func TestUndiscriminatedUnionAccessors(t *testing.T) {
	red := ColorRed
	c := NewShapeCircle(Circle{Name: "c", Color: &red, Note: tsgo.Ptr(tsgo.Null[string]())})
	if n, ok := c.GetName(); !ok || n != "c" {
		t.Fatal("name")
	}
	if v, ok := c.GetSides(); !ok || v != 0 {
		t.Fatal("the circle's default sides")
	}
	if v, ok := c.GetColor(); !ok || v != &red {
		t.Fatal("an optional property is returned as stored")
	}
	if v, ok := c.GetNote(); !ok || !v.IsNull() {
		t.Fatal("an explicit null is kept")
	}
	sq := decode[Shape](t, `{"kind":"square","name":"s","area":1,"tag":"t","opt":"o"}`)
	if sq.Kind() != ShapeKindSquare {
		t.Fatal("selection")
	}
	if v, ok := sq.GetSides(); !ok || v != 4 {
		t.Fatal("the square's default sides")
	}
	if v, ok := sq.GetColor(); !ok || v != nil {
		t.Fatal("an absent optional property is nil, with true")
	}
	if v, ok := sq.GetNote(); !ok || v.MustGet() != "square" {
		t.Fatal("the square's default note")
	}
	if v, _ := NewShapeSquare(Square{Sides: tsgo.Ptr(int32(7))}).GetSides(); v != 7 {
		t.Fatal("a present value wins over the default")
	}
	// kind is a constant, area has different Go types, tag different nullability, opt different
	// presence: no accessor (the union's doc comment lists them).
	sameStrings(t, "Shape", getters(Shape{}), []string{"GetColor", "GetName", "GetNote", "GetSides"})
	sameStrings(t, "Mixed", getters(Mixed{}), nil)
}

func TestNestedUnionAccessors(t *testing.T) {
	o := NewOuterShape(NewShapeSquare(Square{Name: "s"}))
	if n, ok := o.GetName(); !ok || n != "s" {
		t.Fatal("name through the nested union")
	}
	if v, ok := o.GetSides(); !ok || v != 4 {
		t.Fatal("default through the nested union")
	}
	tri := NewOuterTriangle(Triangle{Name: "t", Sides: 3})
	if v, ok := tri.GetSides(); !ok || v != 3 {
		t.Fatal("required sides of the triangle")
	}
	if v, ok := tri.GetNote(); !ok || v.MustGet() != "triangle" {
		t.Fatal("triangle note default")
	}
	sameStrings(t, "Outer", getters(Outer{}), []string{"GetColor", "GetName", "GetNote", "GetSides"})
}

func TestDiscriminatedUnionAccessors(t *testing.T) {
	cat := decode[Pet](t, `{"type":"cat","name":"c"}`)
	dog := decode[Pet](t, `{"type":"dog","name":"d","lives":2}`)
	if l, ok := cat.GetLives(); !ok || l != 9 {
		t.Fatal("cat default")
	}
	if l, ok := dog.GetLives(); !ok || l != 2 {
		t.Fatal("dog value")
	}
	w := decode[Wrapped](t, `{"kind":"cat","value":{"type":"cat","name":"wrapped"}}`)
	if n, ok := w.GetName(); !ok || n != "wrapped" {
		t.Fatal("envelope: the accessor reads the variant value")
	}
	if l, _ := w.GetLives(); l != 9 {
		t.Fatal("envelope default")
	}
	other := decode[Open](t, `{"type":"parrot","name":"p","lives":3}`)
	if other.Kind() != OpenKindDefault {
		t.Fatal("default variant")
	}
	if l, ok := other.GetLives(); !ok || l != 3 {
		t.Fatal("required lives of the default variant")
	}
	if l, _ := decode[Open](t, `{"type":"cat","name":"c"}`).GetLives(); l != 9 {
		t.Fatal("named variant of an open union")
	}
	// type is constant in Cat and Dog: no accessor; Open's Other declares it as a plain string, but Cat does not.
	sameStrings(t, "Pet", getters(Pet{}), []string{"GetLives", "GetName"})
	sameStrings(t, "Open", getters(Open{}), []string{"GetLives", "GetName"})
}

func TestPolymorphicAccessors(t *testing.T) {
	for _, c := range []struct {
		input string
		legs  int32
	}{
		{`{"kind":"bird","name":"b","wings":2}`, 4},
		{`{"kind":"fish","name":"f"}`, 0},
		{`{"kind":"fish","name":"f","legs":1}`, 1},
		{`{"kind":"snake","name":"s"}`, 4},
		{`{"kind":"snake","name":"s","legs":0}`, 0},
	} {
		a := decode[AnimalUnion](t, c.input)
		if l, ok := a.GetLegs(); !ok || l != c.legs {
			t.Errorf("%s: legs %d, %v", c.input, l, ok)
		}
		if n, ok := a.GetName(); !ok || n == "" {
			t.Errorf("%s: name", c.input)
		}
	}
	sameStrings(t, "AnimalUnion", getters(AnimalUnion{}), []string{"GetLegs", "GetName"})
}

func TestAccessorNameCollisions(t *testing.T) {
	tw := NewTwinTwo(V2{Name: "lower", Name_: "upper"})
	a, _ := tw.GetName()
	b, _ := tw.GetName_()
	if a != "lower" || b != "upper" {
		t.Fatalf("%q %q", a, b)
	}
}

func TestAccessorsThroughCollectionsAndNull(t *testing.T) {
	z := decode[Zoo](t, `{"shape":null,"shapes":[{"kind":"circle","name":"a","area":1,"tag":null},{"kind":"square","name":"b","area":1,"tag":"x","opt":"y"}]}`)
	var sides []int32
	for _, s := range *z.Shapes {
		v, ok := s.GetSides()
		if !ok {
			t.Fatal("decoded union is set")
		}
		sides = append(sides, v)
	}
	if !reflect.DeepEqual(sides, []int32{0, 4}) {
		t.Fatalf("sides %v", sides)
	}
	if !z.Shape.IsNull() {
		t.Fatal("null union property")
	}
	// Decoding, accessors and encoding agree: reading changes nothing.
	b, _ := json.Marshal(z)
	if !strings.Contains(string(b), `"shape":null`) || strings.Contains(string(b), `"sides"`) {
		t.Fatalf("encoding %s", b)
	}
}
