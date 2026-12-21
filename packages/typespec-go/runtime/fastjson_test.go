package tsgo

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"math/rand"
	"strings"
	"testing"
	"unicode/utf8"
)

// The fast splitter against encoding/json (fastjson.go): what it accepts, encoding/json accepts,
// with the same members; and it accepts every valid value it is meant to, so that it is used.

func agreeObject(t *testing.T, data []byte) {
	t.Helper()
	fast, ok := fastObjectReader(data)
	ref, err := newObjectReaderJSON(data)
	if !ok {
		// Left to encoding/json. An object that it reads, without escapes and not deep, is not.
		if err == nil && !bytes.ContainsRune(data, '\\') && !deep(data) {
			t.Fatalf("%s: valid, but left to encoding/json", show(data))
		}
		return
	}
	if err != nil {
		t.Fatalf("%s: fast path accepts, encoding/json refuses: %v", show(data), err)
	}
	if len(fast.members) != len(ref.members) {
		t.Fatalf("%s: %d properties, encoding/json %d", show(data), len(fast.members), len(ref.members))
	}
	for i, m := range ref.members {
		f := fast.members[i]
		if string(f.key) != string(m.key) || !bytes.Equal(f.raw, m.raw) {
			t.Fatalf("%s: property %d is %q: %q, encoding/json %q: %q", show(data), i, f.key, f.raw, m.key, m.raw)
		}
		if j := fast.find(string(m.key)); j != i {
			t.Fatalf("%s: %q found at %d, not %d", show(data), m.key, j, i)
		}
	}
}

func deep(data []byte) bool {
	return bytes.Contains(data, []byte(strings.Repeat("[", fastMaxDepth-1))) || bytes.Contains(data, []byte(strings.Repeat("{", fastMaxDepth-1)))
}

func agreeArray(t *testing.T, data []byte) {
	t.Helper()
	fast, ok := fastArrayItems(data)
	ref, err := arrayItemsJSON(data)
	if !ok {
		// arrayItems is called only for data that starts like an array.
		if err == nil && ProbeJSONKind(data) == KindArray && !deep(data) {
			t.Fatalf("%s: valid, but left to encoding/json", show(data))
		}
		return
	}
	if err != nil {
		t.Fatalf("%s: fast path accepts, encoding/json refuses: %v", show(data), err)
	}
	if len(fast) != len(ref) {
		t.Fatalf("%s: %d items, encoding/json %d", show(data), len(fast), len(ref))
	}
	for i := range ref {
		if !bytes.Equal(fast[i], ref[i]) {
			t.Fatalf("%s: item %d is %q, encoding/json %q", show(data), i, fast[i], ref[i])
		}
	}
}

// The scanner reads exactly the values json.Valid accepts (below the depth limit).
func agreeValue(t *testing.T, data []byte) {
	t.Helper()
	end, ok := scanJSONValue(data, skipJSONSpace(data, 0), 0)
	fast := ok && skipJSONSpace(data, end) == len(data)
	// Deep values are left to encoding/json: there the scanner may only refuse.
	if fast != json.Valid(data) && (fast || !deep(data)) {
		t.Fatalf("%s: scanner %v, json.Valid %v", show(data), fast, json.Valid(data))
	}
}

// show quotes data, cut short.
func show(data []byte) string {
	if len(data) > 200 {
		return fmt.Sprintf("%q... (%d bytes)", data[:200], len(data))
	}
	return fmt.Sprintf("%q", data)
}

func agree(t *testing.T, data []byte) {
	t.Helper()
	agreeValue(t, data)
	agreeObject(t, data)
	agreeArray(t, data)
}

var jsonSeeds = []string{
	`{}`, `[]`, ` { } `, "\t[ ]\n", `{"a":1}`, `[1,2,3]`, `{"a":{"b":[1,{"c":null}]},"d":"x"}`,
	`{"a":1,"a":2}`, `{"a":1,}`, `[1,]`, `{"a" 1}`, `{"a":}`, `{a:1}`, `{"a":1}x`, `{"a":1} {}`,
	`{"\u0061":1}`, `{"a\"b":1}`, `{"é":1}`, "{\"\xff\":1}", "{\"a\":\"\xff\"}", `{"a":"\ud800"}`,
	`[01]`, `[-0]`, `[1.]`, `[.5]`, `[1e]`, `[1e+]`, `[1E-2]`, `[-]`, `[1.5e300]`, `[tru]`, `[nul]`,
	`[true,false,null]`, `["\t"]`, "[\"\t\"]", `["\x"]`, `["\u12"]`, `["\u12g4"]`, `["\/\b\f\n\r\t"]`,
	`[[[[[]]]]]`, `{"a":[{"b":{}}]}`, `"x"`, `1`, `null`, ``, ` `, `{`, `[`, `}`, `]`, `{"a":1]`, `[1}`,
}

func TestFastJSONSeeds(t *testing.T) {
	for _, s := range jsonSeeds {
		agree(t, []byte(s))
	}
}

// Random JSON values, and the same with random bytes changed.
func TestFastJSONRandom(t *testing.T) {
	rnd := rand.New(rand.NewSource(1))
	alphabet := []byte("{}[]\":,0123456789-+.eEtrufalsn \t\n\\/bu\x01\xffaé")
	for n := 0; n < 30000; n++ {
		v := randomJSON(rnd, 3)
		data, _ := json.Marshal(v)
		if rnd.Intn(2) == 0 {
			data = []byte(strings.ReplaceAll(string(data), ",", " , "))
		}
		agree(t, data)
		for k := rnd.Intn(4); k >= 0; k-- {
			if len(data) == 0 {
				break
			}
			i := rnd.Intn(len(data))
			switch rnd.Intn(3) {
			case 0:
				data = append(data[:i:i], data[i+1:]...)
			case 1:
				data = append(data[:i:i], append([]byte{alphabet[rnd.Intn(len(alphabet))]}, data[i:]...)...)
			default:
				data = append([]byte{}, data...)
				data[i] = alphabet[rnd.Intn(len(alphabet))]
			}
			agree(t, data)
		}
	}
}

func randomJSON(rnd *rand.Rand, depth int) any {
	switch r := rnd.Intn(9); {
	case depth > 0 && r < 2:
		m := map[string]any{}
		for i := rnd.Intn(4); i > 0; i-- {
			m[[]string{"a", "b", "é", "a b", "\"q\"", "\\", "\x01", ""}[rnd.Intn(8)]] = randomJSON(rnd, depth-1)
		}
		return m
	case depth > 0 && r < 4:
		a := []any{}
		for i := rnd.Intn(4); i > 0; i-- {
			a = append(a, randomJSON(rnd, depth-1))
		}
		return a
	case r < 5:
		return []string{"", "x", "é", "\"", "\\", "\n", "\u2028", "\U0001F600"}[rnd.Intn(8)]
	case r < 7:
		return []any{0, -1, 1.5, 1e300, -2.5e-7, 123456789012345678}[rnd.Intn(6)]
	case r < 8:
		return rnd.Intn(2) == 0
	}
	return nil
}

func TestFastJSONDepth(t *testing.T) {
	for _, n := range []int{fastMaxDepth - 2, fastMaxDepth + 2, 10001} {
		deep := strings.Repeat("[", n) + strings.Repeat("]", n)
		agree(t, []byte(deep))
		agree(t, []byte(`{"a":`+deep+`}`))
	}
}

func FuzzFastJSON(f *testing.F) {
	for _, s := range jsonSeeds {
		f.Add([]byte(s))
	}
	f.Fuzz(func(t *testing.T, data []byte) { agree(t, data) })
}

// The fast paths of the codecs give the value and the error of their references.

func sameResult[T comparable](t *testing.T, what string, data []byte, v T, err error, rv T, rerr error) {
	t.Helper()
	if (err == nil) != (rerr == nil) || err != nil && err.Error() != rerr.Error() || err == nil && v != rv {
		t.Fatalf("%s %s: %v %v, reference %v %v", what, show(data), v, err, rv, rerr)
	}
}

func agreeCodecs(t *testing.T, data []byte) {
	t.Helper()
	s, err := StringCodec.Decode(data)
	rs, rerr := decodeStringJSON(data)
	sameResult(t, "string", data, s, err, rs, rerr)
	agreeInt[int8](t, data)
	agreeInt[int16](t, data)
	agreeInt[int32](t, data)
	agreeInt[int64](t, data)
	agreeInt[uint8](t, data)
	agreeInt[uint32](t, data)
	agreeInt[uint64](t, data)
	if ProbeJSONKind(data) == KindNumber {
		n, err := jsonNumberText(data)
		var rn string
		var rerr error
		if rn = string(bytes.TrimSpace(data)); !json.Valid(data) {
			rn, rerr = "", problemf(ProblemSyntax, "invalid number %q", rn)
		}
		sameResult(t, "number", data, n, err, rn, rerr)
	}
}

func agreeInt[T intType](t *testing.T, data []byte) {
	t.Helper()
	v, err := IntCodec[T]().Decode(data)
	rv, rerr := decodeIntJSON[T](data)
	sameResult(t, fmt.Sprintf("%T", v), data, v, err, rv, rerr)
}

var numberSeeds = []string{
	"0", "-0", "1", "-1", "127", "128", "-128", "-129", "255", "256", "32767", "-32768", "65535",
	"2147483647", "2147483648", "-2147483648", "-2147483649", "4294967295", "4294967296",
	"999999999999999999", "-999999999999999999", "1000000000000000000", "9223372036854775807",
	"9223372036854775808", "-9223372036854775808", "18446744073709551615", "18446744073709551616",
	"1.0", "1e2", "1E+2", "-1.5", "1e-2", "0.0", "00", "01", "-", "+1", " 7 ", "\t-7\n", "7x", "1_0",
	`"7"`, "null", "true", "\"\"", "\"a\"", "\" é \"", "\"\\n\"", "\"\xff\"", "\"a\"b", " \"a\" ",
}

func TestFastCodecs(t *testing.T) {
	for _, s := range append(append([]string{}, jsonSeeds...), numberSeeds...) {
		agreeCodecs(t, []byte(s))
	}
	rnd := rand.New(rand.NewSource(2))
	for n := 0; n < 20000; n++ {
		s := numberSeeds[rnd.Intn(len(numberSeeds))]
		b := []byte(s)
		if len(b) > 0 && rnd.Intn(2) == 0 {
			i := rnd.Intn(len(b))
			b = append(b[:i:i], append([]byte{"0123456789-+.eE \"x"[rnd.Intn(17)]}, b[i:]...)...)
		}
		agreeCodecs(t, b)
		v, _ := json.Marshal(randomJSON(rnd, 1))
		agreeCodecs(t, v)
	}
}

func FuzzFastCodecs(f *testing.F) {
	for _, s := range append(append([]string{}, jsonSeeds...), numberSeeds...) {
		f.Add([]byte(s))
	}
	f.Fuzz(func(t *testing.T, data []byte) { agreeCodecs(t, data) })
}

// Objects around len(ObjectReader.small) and indexAfter members: every member found, repeated
// names refused.
func TestFastJSONLargeObjects(t *testing.T) {
	for _, n := range []int{1, 3, 4, 5, 7, 8, 9, 30} {
		var b strings.Builder
		b.WriteByte('{')
		for i := 0; i < n; i++ {
			fmt.Fprintf(&b, `"k%d":%d,`, i, i)
		}
		body := b.String()
		agree(t, []byte(body[:len(body)-1]+"}"))
		for _, dup := range []int{0, n / 2, n - 1} {
			data := []byte(fmt.Sprintf(`%s"k%d":0}`, body, dup))
			agree(t, data)
			if _, err := NewObjectReader(data); err == nil || !strings.Contains(err.Error(), "duplicate property") {
				t.Fatalf("%s: %v", show(data), err)
			}
		}
		r, err := NewObjectReader([]byte(body[:len(body)-1] + "}"))
		if err != nil {
			t.Fatal(err)
		}
		for i := n - 1; i >= 0; i-- {
			if raw, ok := r.Raw(fmt.Sprintf("k%d", i)); !ok || string(raw) != fmt.Sprint(i) {
				t.Fatalf("%d members: k%d is %q %v", n, i, raw, ok)
			}
		}
		if r.Has("k") || r.Has(fmt.Sprintf("k%d", n)) {
			t.Fatalf("%d members: found a name that is not there", n)
		}
		if err := r.Finish(RejectUnknown); err != nil {
			t.Fatalf("%d members: %v", n, err)
		}
	}
}

// Nothing decoded keeps a view of the input: after the input is overwritten, every value, key and
// raw value handed out is unchanged (the views of fastjson.go stay inside the package).
func TestViewsDoNotEscape(t *testing.T) {
	const doc = `{"alpha":"x","beta":{"c":[1,2]},"gamma":[true,"s"]}`
	fresh := func() []byte { return []byte(doc) }
	wipe := func(b []byte) {
		for i := range b {
			b[i] = 'X'
		}
	}

	data := fresh()
	raws, err := MapCodec(RawCodec).Decode(data)
	if err != nil {
		t.Fatal(err)
	}
	words := []byte(`{"k1":"v1","k2":"v2"}`)
	strs, err := MapCodec(StringCodec).Decode(words)
	if err != nil {
		t.Fatal(err)
	}
	r, err := NewObjectReader(data)
	if err != nil {
		t.Fatal(err)
	}
	beta, _ := r.Raw("beta")
	gamma := ReadRawRequired(r, "gamma")
	wipe(data)
	wipe(words)
	want := map[string]string{"alpha": `"x"`, "beta": `{"c":[1,2]}`, "gamma": `[true,"s"]`}
	for k, v := range want {
		if string(raws[k]) != v {
			t.Fatalf("record %q: %q after the input changed", k, raws[k])
		}
	}
	if len(strs) != 2 || strs["k1"] != "v1" || strs["k2"] != "v2" {
		t.Fatalf("record of strings %q after the input changed", strs)
	}
	if string(beta) != want["beta"] || string(gamma) != want["gamma"] {
		t.Fatalf("Raw %q, ReadRawRequired %q after the input changed", beta, gamma)
	}

	items := []byte(`["one",{"two":2},"three"]`)
	items3, err := ArrayCodec(RawCodec).Decode(items)
	if err != nil {
		t.Fatal(err)
	}
	tuple, err := DecodeTuple(items, 3)
	if err != nil {
		t.Fatal(err)
	}
	names, err := ArrayCodec(StringCodec).Decode([]byte(`["a","b"]`))
	if err != nil {
		t.Fatal(err)
	}
	wipe(items)
	for i, v := range []string{`"one"`, `{"two":2}`, `"three"`} {
		if string(items3[i]) != v || string(tuple[i]) != v {
			t.Fatalf("item %d: %q %q after the input changed", i, items3[i], tuple[i])
		}
	}
	if names[0] != "a" || names[1] != "b" {
		t.Fatalf("strings %q", names)
	}
}

// The encoders before the plain-string fast path.
func referenceString(s string) ([]byte, error) {
	if !utf8.ValidString(s) {
		return nil, errors.New("string is not valid UTF-8")
	}
	return marshalNoEscape(s)
}

func referenceObject(e Escaping, names []string) ([]byte, error) {
	b := []byte{'{'}
	for i, n := range names {
		if i > 0 {
			b = append(b, ',')
		}
		k, err := e.encode(n)
		if err != nil {
			return nil, err
		}
		b = append(append(append(b, k...), ':'), '1')
	}
	return append(b, '}'), nil
}

func agreeEncode(t *testing.T, s string) {
	t.Helper()
	got, err := StringCodec.Encode(s)
	want, werr := referenceString(s)
	if string(got) != string(want) || (err == nil) != (werr == nil) || err != nil && err.Error() != werr.Error() {
		t.Fatalf("StringCodec.Encode(%q) = %q, %v; want %q, %v", s, got, err, want, werr)
	}
	if plainString(s) {
		if m, err := minimalString(s); err != nil || string(m) != string(got) {
			t.Fatalf("minimalString(%q) = %q, %v; plain gives %q", s, m, err, got)
		}
	}
	for _, e := range []Escaping{EscapeDefault, EscapeMinimal} {
		names := []string{"a", s, s + "x"}
		w := NewObjectWriterEscaping(e)
		for _, n := range names {
			w.WriteRaw(n, []byte("1"))
		}
		got, err := w.Finish()
		want, werr := referenceObject(e, names)
		if string(got) != string(want) || (err == nil) != (werr == nil) || err != nil && err.Error() != werr.Error() {
			t.Fatalf("object keys %q (escaping %d) = %q, %v; want %q, %v", names, e, got, err, want, werr)
		}
	}
}

var stringSeeds = []string{"", "a", "plain text", "<a href=\"x\">&amp;</a>", "\x7f", "\x00", "\x1f", "\b\f\n\r\t",
	"\"", "\\", "é", "日本", "😀", "\u2028", "\u2029", "a\u2028b", "\u2027\u202a", "\xff", "a\xc3", "\xed\xa0\x80",
	"\ufffd", "\xef\xbf\xbd", "</script>"}

func TestFastStringEncode(t *testing.T) {
	for _, s := range stringSeeds {
		agreeEncode(t, s)
	}
	rnd := rand.New(rand.NewSource(3))
	pieces := append([]string{"x", "Z", "0", " ", "~"}, stringSeeds...)
	for range 20000 {
		var b strings.Builder
		for n := rnd.Intn(6); n >= 0; n-- {
			if rnd.Intn(4) == 0 {
				b.WriteByte(byte(rnd.Intn(256)))
			} else {
				b.WriteString(pieces[rnd.Intn(len(pieces))])
			}
		}
		agreeEncode(t, b.String())
	}
}

func FuzzFastStringEncode(f *testing.F) {
	for _, s := range stringSeeds {
		f.Add(s)
	}
	f.Fuzz(agreeEncode)
}
