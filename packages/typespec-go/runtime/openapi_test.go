package tsgo

import (
	"errors"
	"strings"
	"testing"
)

// accepting is a variant that decodes; invalid makes its constraints fail.
func accepting(name string, picked *string, invalid bool) UnionVariant {
	return UnionVariant{Name: name, Try: func([]byte) (func(), bool, error) {
		var err error
		if invalid {
			err = errors.New("constraint")
		}
		return func() { *picked = name }, true, err
	}}
}

func TestDecodeOneOfUnion(t *testing.T) {
	var picked string
	// Exactly one valid variant: selected, whatever its position.
	if err := DecodeOneOfUnion([]byte(`{}`), []UnionVariant{failing("A", errors.New("no")), accepting("B", &picked, false), accepting("C", &picked, true)}); err != nil || picked != "B" {
		t.Fatalf("%v %q", err, picked)
	}
	// Two valid variants: rejected, naming both; nothing is stored.
	picked = ""
	err := DecodeOneOfUnion([]byte(`{}`), []UnionVariant{accepting("A", &picked, false), accepting("B", &picked, false)})
	var p *DecodeProblem
	if !errors.As(err, &p) || p.Kind != ProblemUnion || !strings.Contains(err.Error(), "matches 2 variants of a oneOf union (A, B)") || picked != "" {
		t.Fatalf("%v %q", err, picked)
	}
	// No valid variant: the first that decodes is stored (Validate reports its violations).
	if err := DecodeOneOfUnion([]byte(`{}`), []UnionVariant{accepting("A", &picked, true), accepting("B", &picked, true)}); err != nil || picked != "A" {
		t.Fatalf("%v %q", err, picked)
	}
	// Variants of other JSON kinds are not tried.
	other := UnionVariant{Name: "S", Kinds: []JSONKind{KindString}, Try: func([]byte) (func(), bool, error) { t.Fatal("tried"); return nil, false, nil }}
	if err := DecodeOneOfUnion([]byte(`{}`), []UnionVariant{other, accepting("O", &picked, false)}); err != nil || picked != "O" {
		t.Fatalf("%v %q", err, picked)
	}
}

// both is a union of an int and a string, for BindUnionParam.
type both struct {
	n   *int
	s   *string
	bad bool
}

func (b both) ValidateWith(v *Validator) {
	if b.bad {
		v.Add("test", "invalid")
	}
}

func TestBindUnionParam(t *testing.T) {
	variant := func(name string, b both, present bool, err error) ParamVariant[both] {
		return ParamVariant[both]{Name: name, Bind: func() (both, bool, error) { return b, present, err }}
	}
	n, s := 1, "x"
	// The first variant that binds and validates.
	v, present, err := BindUnionParam([]ParamVariant[both]{variant("Int", both{}, true, errors.New("not an int")), variant("String", both{s: &s}, true, nil)})
	if err != nil || !present || v.s == nil {
		t.Fatalf("%+v %v %v", v, present, err)
	}
	// A variant that binds but violates its constraints gives way to a later valid one.
	v, _, _ = BindUnionParam([]ParamVariant[both]{variant("Int", both{n: &n, bad: true}, true, nil), variant("String", both{s: &s}, true, nil)})
	if v.s == nil {
		t.Fatal("valid variant preferred")
	}
	// Otherwise the first that binds.
	v, _, _ = BindUnionParam([]ParamVariant[both]{variant("Int", both{n: &n, bad: true}, true, nil), variant("String", both{}, true, errors.New("no"))})
	if v.n == nil {
		t.Fatal("first that binds")
	}
	// Absent.
	if _, present, err := BindUnionParam([]ParamVariant[both]{variant("Int", both{}, false, nil)}); present || err != nil {
		t.Fatal("absent")
	}
	// None binds: every failure is kept.
	_, _, err = BindUnionParam([]ParamVariant[both]{variant("Int", both{}, true, errors.New("e1")), variant("String", both{}, true, errors.New("e2"))})
	if err == nil || !strings.Contains(err.Error(), "none of Int, String") {
		t.Fatalf("%v", err)
	}
}

func TestJSONText(t *testing.T) {
	tc := JSONText(ArrayCodec(IntCodec[int32]()))
	s, err := tc.Format([]int32{1, 2})
	if err != nil || s != "[1,2]" {
		t.Fatalf("%q %v", s, err)
	}
	if v, err := tc.Parse("[3]"); err != nil || len(v) != 1 || v[0] != 3 {
		t.Fatalf("%v %v", v, err)
	}
	if _, err := tc.parse(`["x"]`); err == nil {
		t.Fatal("invalid JSON text")
	}
}
