package tsgo

// The proofs of the verified emitter core (packages/typespec-go/verified) rest on a model of
// this Go code (verified/GoModel.dfy) and of IEEE 754 rounding (the axioms of verified/Spec.dfy).
// That link cannot be proven; these tests pin each clause of the model at its boundaries:
// what each helper reports (keyword and limit, exactly), how Go rounds float constants and
// decoded numbers, and what encoding/json reads and writes.

import (
	"encoding/json"
	"math"
	"math/big"
	"reflect"
	"strconv"
	"testing"
)

// report is a GoModel.Report: the keyword and the limit, a number as an exact rational or a
// pattern.
type report struct {
	constraint, limit string
}

// exact is the number a recorded limit denotes, as an exact rational.
func exact(t *testing.T, x any) string {
	t.Helper()
	v := reflect.ValueOf(x)
	switch v.Kind() {
	case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:
		return new(big.Rat).SetInt64(v.Int()).RatString()
	case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64:
		return new(big.Rat).SetUint64(v.Uint()).RatString()
	case reflect.Float32, reflect.Float64:
		return new(big.Rat).SetFloat64(v.Float()).RatString() // float32 widens exactly
	case reflect.String: // MinimumRat/MaximumRat record bound.RatString()
		r, ok := new(big.Rat).SetString(v.String())
		if !ok {
			t.Fatalf("limit %q is not a number", v.String())
		}
		return r.RatString()
	}
	t.Fatalf("limit %v (%T) is not a number", x, x)
	return ""
}

// reports runs check and returns what it recorded, as GoModel.Reports lists it.
func reports(t *testing.T, check func(v *Validator)) []report {
	t.Helper()
	v := NewValidator()
	check(v)
	var out []report
	for _, e := range *v.errs {
		if e.Constraint == "pattern" {
			out = append(out, report{e.Constraint, "pattern " + e.Limit.(string)})
		} else {
			out = append(out, report{e.Constraint, exact(t, e.Limit)})
		}
	}
	return out
}

func rep1(constraint, limit string) []report { return []report{{constraint, limit}} }

func TestHelpersMatchGoModel(t *testing.T) {
	declared := `^\p{L}+$`
	re := CompilePattern(declared, `^\p{L}+$`)
	f32tenth := new(big.Rat).SetFloat64(float64(float32(0.1))).RatString()
	cases := []struct {
		name  string
		check func(v *Validator)
		want  []report // GoModel.Reports(chk, g)
	}{
		// CMinLength(n): RuneCount(s) < n, limit n. "é" is 1 code point in 2 bytes, "😀" 1 in 4.
		{"minLength below", func(v *Validator) { MinLength(v, "é😀", 3) }, rep1("minLength", "3")},
		{"minLength at", func(v *Validator) { MinLength(v, "é😀", 2) }, nil},
		// invalid UTF-8: each byte that starts no valid sequence is one code point (U+FFFD)
		{"minLength invalid UTF-8", func(v *Validator) { MinLength(v, "\xed\xa0\x80", 4) }, rep1("minLength", "4")},
		{"minLength invalid UTF-8 at", func(v *Validator) { MinLength(v, "\xed\xa0\x80", 3) }, nil},
		// CMaxLength(n): RuneCount(s) > n
		{"maxLength above", func(v *Validator) { MaxLength(v, "é😀", 1) }, rep1("maxLength", "1")},
		{"maxLength at", func(v *Validator) { MaxLength(v, "é😀", 2) }, nil},
		// CPattern(p): !re(p, s), limit the declared pattern
		{"pattern mismatch", func(v *Validator) { Pattern(v, "a1", re) }, rep1("pattern", "pattern "+declared)},
		{"pattern match", func(v *Validator) { Pattern(v, "é", re) }, nil},
		// CMinItems(n): len(xs) < n; CMaxItems(n): len(xs) > n
		{"minItems below", func(v *Validator) { MinItems(v, []int{1}, 2) }, rep1("minItems", "2")},
		{"minItems at", func(v *Validator) { MinItems(v, []int{1, 2}, 2) }, nil},
		{"maxItems above", func(v *Validator) { MaxItems(v, []int{1, 2, 3}, 2) }, rep1("maxItems", "2")},
		{"maxItems at", func(v *Validator) { MaxItems(v, []int{1, 2}, 2) }, nil},
		// CIntBound(k, isMax, exclusive, b): BoundFails, keyword BoundName(isMax, exclusive), limit b
		{"int minimum below", func(v *Validator) { Minimum(v, int8(-128), int8(-127), false) }, rep1("minimum", "-127")},
		{"int minimum at", func(v *Validator) { Minimum(v, int8(-127), int8(-127), false) }, nil},
		{"int exclusiveMinimum at", func(v *Validator) { Minimum(v, int8(-127), int8(-127), true) }, rep1("exclusiveMinimum", "-127")},
		{"int exclusiveMinimum above", func(v *Validator) { Minimum(v, int8(-126), int8(-127), true) }, nil},
		{"int maximum above", func(v *Validator) { Maximum(v, uint64(1<<64-1), uint64(1<<64-2), false) }, rep1("maximum", "18446744073709551614")},
		{"int maximum at", func(v *Validator) { Maximum(v, uint64(1<<64-2), uint64(1<<64-2), false) }, nil},
		{"int exclusiveMaximum at", func(v *Validator) { Maximum(v, int64(math.MaxInt64), int64(math.MaxInt64), true) }, rep1("exclusiveMaximum", "9223372036854775807")},
		{"int exclusiveMaximum below", func(v *Validator) { Maximum(v, int64(math.MaxInt64-1), int64(math.MaxInt64), true) }, nil},
		// CFloatBound(f32, ...): compares in the float type with the constant F(text), limit that constant
		{"float32 maximum at the rounded bound", func(v *Validator) { Maximum(v, float32(0.1), float32(0.1), false) }, nil},
		{"float32 exclusiveMaximum at", func(v *Validator) { Maximum(v, float32(0.1), float32(0.1), true) }, rep1("exclusiveMaximum", f32tenth)},
		{"float32 maximum above", func(v *Validator) { Maximum(v, math.Nextafter32(0.1, 1), float32(0.1), false) }, rep1("maximum", f32tenth)},
		{"float64 minimum below", func(v *Validator) { Minimum(v, math.Nextafter(-0.25, -1), float64(-0.25), false) }, rep1("minimum", "-1/4")},
		{"float64 exclusiveMinimum above", func(v *Validator) { Minimum(v, math.Nextafter(-0.25, 0), float64(-0.25), true) }, nil},
		// CExactBound(conv, ...): exact comparison of ExactValue(conv, g) with the bound, limit the bound
		{"rat minimum at", func(v *Validator) { MinimumRat(v, big.NewRat(-1, 4), RatBound("-2.5e-1"), false) }, nil},
		{"rat exclusiveMinimum at", func(v *Validator) { MinimumRat(v, big.NewRat(-1, 4), RatBound("-2.5e-1"), true) }, rep1("exclusiveMinimum", "-1/4")},
		{"rat minimum under", func(v *Validator) { MinimumRat(v, big.NewRat(-26, 100), RatBound("-2.5e-1"), false) }, rep1("minimum", "-1/4")},
		{"rat maximum at", func(v *Validator) { MaximumRat(v, big.NewRat(120, 1), RatBound("12E+1"), false) }, nil},
		{"rat exclusiveMaximum at", func(v *Validator) { MaximumRat(v, big.NewRat(120, 1), RatBound("12E+1"), true) }, rep1("exclusiveMaximum", "120")},
		{"rat maximum above", func(v *Validator) { MaximumRat(v, big.NewRat(1201, 10), RatBound("12E+1"), false) }, rep1("maximum", "120")},
		// the conversions: each gives the exact value of x
		{"FromInt64", func(v *Validator) { MinimumRat(v, new(big.Rat).SetInt64(int64(int8(1))), RatBound("1.5"), false) }, rep1("minimum", "3/2")},
		{"FromUint64", func(v *Validator) {
			MaximumRat(v, new(big.Rat).SetUint64(uint64(uint64(1<<64-1))), RatBound("18446744073709551614.5"), false)
		}, rep1("maximum", "36893488147419103229/2")},
		{"FromFloat64 of a float32", func(v *Validator) {
			MaximumRat(v, new(big.Rat).SetFloat64(float64(float32(0.1))), RatBound("0.1"), false)
		}, rep1("maximum", "1/10")},
		{"FromInteger", func(v *Validator) { MinimumRat(v, IntegerRat(mustInteger(t, "-3")), RatBound("-2.5"), false) }, rep1("minimum", "-5/2")},
		{"FromDecimal", func(v *Validator) { MinimumRat(v, DecimalRat(mustDecimal(t, "0.25")), RatBound("0.25"), true) }, rep1("exclusiveMinimum", "1/4")},
	}
	for _, c := range cases {
		if got := reports(t, c.check); !reflect.DeepEqual(got, c.want) {
			t.Errorf("%s: reports %v, GoModel.Reports says %v", c.name, got, c.want)
		}
	}
}

func mustInteger(t *testing.T, s string) Integer {
	t.Helper()
	var i Integer
	if err := json.Unmarshal([]byte(s), &i); err != nil {
		t.Fatal(err)
	}
	return i
}

func mustDecimal(t *testing.T, s string) Decimal {
	t.Helper()
	var d Decimal
	if err := json.Unmarshal([]byte(s), &d); err != nil {
		t.Fatal(err)
	}
	return d
}

// tsgo.RatBound(text) is the rational Spec.ParseDecimal(text) denotes, for every text the
// grammar admits: -?D+(.D+)?([eE][+-]?D+)?
func TestRatBoundMatchesParseDecimal(t *testing.T) {
	cases := map[string]*big.Rat{
		"0":       big.NewRat(0, 1),
		"-0":      big.NewRat(0, 1),
		"007":     big.NewRat(7, 1),
		"1.5":     big.NewRat(3, 2),
		"-2.50":   big.NewRat(-5, 2),
		"1e3":     big.NewRat(1000, 1),
		"1E+3":    big.NewRat(1000, 1),
		"-2.5e-1": big.NewRat(-1, 4),
		"12E+1":   big.NewRat(120, 1),
		"0.001e2": big.NewRat(1, 10),
		"1e-30":   new(big.Rat).SetFrac(big.NewInt(1), new(big.Int).Exp(big.NewInt(10), big.NewInt(30), nil)),
		"18446744073709551615.5": new(big.Rat).SetFrac(
			new(big.Int).Add(new(big.Int).Mul(new(big.Int).SetUint64(1<<64-1), big.NewInt(10)), big.NewInt(5)), big.NewInt(10)),
	}
	for text, want := range cases {
		if got := RatBound(text); got.Cmp(want) != 0 {
			t.Errorf("RatBound(%q) = %s, Spec.ParseDecimal gives %s", text, got.RatString(), want.RatString())
		}
	}
}

// Spec.RoundBinary is IEEE 754 round-to-nearest-even; the generated code relies on Go constants
// float32(text)/float64(text) and decoding rounding the exact decimal once, that way.
func TestFloatRoundingMatchesSpec(t *testing.T) {
	// Go constants are exact and convert with one rounding to nearest even: the same as
	// strconv.ParseFloat, which is correctly rounded.
	consts := []struct {
		text string
		f32  float32
		f64  float64
	}{
		{"0.1", float32(0.1), float64(0.1)},
		{"-0.25", float32(-0.25), float64(-0.25)},
		{"16777217", float32(16777217), float64(16777217)},                         // halfway between float32s: to even
		{"16777219", float32(16777219), float64(16777219)},                         // halfway: to even (up)
		{"9007199254740993", float32(9007199254740993), float64(9007199254740993)}, // halfway between float64s
		{"1.0000000596046448", float32(1.0000000596046448), float64(1.0000000596046448)},
		{"1e-50", float32(1e-50), float64(1e-50)}, // underflows to 0 in float32
	}
	for _, c := range consts {
		if p, _ := strconv.ParseFloat(c.text, 32); float32(p) != c.f32 {
			t.Errorf("float32(%s) = %v, correctly rounded %v", c.text, c.f32, float32(p))
		}
		if p, _ := strconv.ParseFloat(c.text, 64); p != c.f64 {
			t.Errorf("float64(%s) = %v, correctly rounded %v", c.text, c.f64, p)
		}
	}

	// Spec.RoundOverflow: the rounding is infinite exactly from Overflow(f32) on:
	// float32 (2^25-1)*2^103, float64 (2^54-1)*2^970 (halfway past the largest finite value).
	overflow := func(bits int) *big.Int { // exact
		m, e := int64(1<<25-1), uint(103)
		if bits == 64 {
			m, e = 1<<54-1, 970
		}
		return new(big.Int).Lsh(big.NewInt(m), e)
	}
	for _, bits := range []int{32, 64} {
		o := overflow(bits)
		at := o.String()
		below := new(big.Int).Sub(o, big.NewInt(1)).String()
		if f, err := strconv.ParseFloat(at, bits); !math.IsInf(f, 1) || err == nil {
			t.Errorf("float%d: Overflow rounds to %v, Spec says +Inf", bits, f)
		}
		if f, err := strconv.ParseFloat("-"+at, bits); !math.IsInf(f, -1) || err == nil {
			t.Errorf("float%d: -Overflow rounds to %v, Spec says -Inf", bits, f)
		}
		if f, err := strconv.ParseFloat(below, bits); math.IsInf(f, 0) || err != nil {
			t.Errorf("float%d: just below Overflow rounds to %v, Spec says finite", bits, f)
		}
	}
}

// GoModel.Decodes and GoModel.Encodes: what encoding/json reads into and writes from the Go
// types constraints are checked on.
func TestJSONMatchesGoModel(t *testing.T) {
	// GoFloat: decoding rounds the exact decimal once to the field's type (no double rounding
	// through float64); 1.0000000596046448 is just above halfway between 1 and the next float32,
	// and rounds to 1 through float64.
	var f float32
	if err := json.Unmarshal([]byte("1.0000000596046448"), &f); err != nil || f != math.Nextafter32(1, 2) {
		t.Errorf("decoded %v (%v), Spec.RoundBinary gives %v", f, err, math.Nextafter32(1, 2))
	}
	// a number whose rounding overflows is rejected
	if err := json.Unmarshal([]byte("3.5e38"), &f); err == nil {
		t.Errorf("3.5e38 decoded into a float32 as %v", f)
	}
	// encoding writes a decimal that rounds back to the value
	for _, x := range []float32{0.1, -0.25, math.MaxFloat32, math.SmallestNonzeroFloat32, 16777216, 1e-7} {
		b, err := json.Marshal(x)
		if err != nil {
			t.Fatal(err)
		}
		if p, err := strconv.ParseFloat(string(b), 32); err != nil || float32(p) != x {
			t.Errorf("float32 %v encodes as %s, which rounds to %v", x, b, p)
		}
	}
	for _, x := range []float64{0.1, -0.25, math.MaxFloat64, math.SmallestNonzeroFloat64, 9007199254740993} {
		b, err := json.Marshal(x)
		if err != nil {
			t.Fatal(err)
		}
		if p, err := strconv.ParseFloat(string(b), 64); err != nil || p != x {
			t.Errorf("float64 %v encodes as %s, which rounds to %v", x, b, p)
		}
	}

	// GoInt: decoding accepts exactly the integers of the type (and rejects at least what
	// Spec says is out of range: the model may accept more than Go, never less)
	var i8 int8
	for _, s := range []string{"128", "-129", "1.5"} {
		if err := json.Unmarshal([]byte(s), &i8); err == nil {
			t.Errorf("%s decoded into an int8 as %d", s, i8)
		}
	}
	if err := json.Unmarshal([]byte("-128"), &i8); err != nil || i8 != -128 {
		t.Errorf("-128 decoded into an int8 as %d (%v)", i8, err)
	}

	// GoString: encoding writes the code points Utf8Decode gives (each byte that starts no valid
	// sequence as U+FFFD); verified.test.ts checks Utf8Decode against []rune
	for _, s := range []string{"é😀", "\xed\xa0\x80", "a\xffb", "\xe2\x82", "\xf4\x90\x80\x80"} {
		b, err := json.Marshal(s)
		if err != nil {
			t.Fatal(err)
		}
		var back string
		if err := json.Unmarshal(b, &back); err != nil {
			t.Fatal(err)
		}
		if back != string([]rune(s)) {
			t.Errorf("%q encodes as %s, whose code points are %q, not %q", s, b, back, string([]rune(s)))
		}
	}
}

// The float32 bound fix: a bound is compared with the value in the field's own type, so the
// JSON number the bound names is accepted (comparing in float64 rejected 0.1 under
// @maxValue(0.1), as float32(0.1) widens to 0.10000000149011612).
func TestFloat32BoundAcceptsItsOwnNumber(t *testing.T) {
	var x float32
	if err := json.Unmarshal([]byte("0.1"), &x); err != nil {
		t.Fatal(err)
	}
	if got := reports(t, func(v *Validator) { Maximum(v, x, float32(0.1), false) }); got != nil {
		t.Errorf("0.1 under maximum 0.1 reports %v", got)
	}
	if got := reports(t, func(v *Validator) { Maximum(v, float64(x), 0.1, false) }); got == nil {
		t.Errorf("the float64 comparison no longer shows the old bug; revisit this test")
	}
}
