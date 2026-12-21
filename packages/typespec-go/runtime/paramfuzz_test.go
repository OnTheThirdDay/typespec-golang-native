package tsgo

import (
	"net/http"
	"slices"
	"strings"
	"testing"
)

// The properties that verified/Params.dfy proves of the model of these functions
// (verified/ParamSpec.dfy), checked on the Go code itself. The seeds run with every go test;
// go test -fuzz=FuzzHeaderArray (and the others) searches further.

// ArrayReadBack and ArrayRefusal: what FormatHeaderArray writes reads back as the same items, and
// it refuses exactly the items a list cannot carry.
func FuzzHeaderArray(f *testing.F) {
	for _, s := range []string{"a", "a\x00b", "a b\x00c", "", "\x00", "a,b", " a", "a\t", "a\x00\x00b", "é\x00ü", "\"q\"\x00x"} {
		f.Add(s)
	}
	f.Fuzz(func(t *testing.T, data string) {
		items := strings.Split(data, "\x00")
		// The text codec refuses some texts (invalid UTF-8); of the others, a list cannot carry an
		// empty item, or one with a comma or with spaces or tabs at its ends.
		refuse := slices.ContainsFunc(items, func(s string) bool {
			if _, err := StringText.Format(s); err != nil {
				return true
			}
			return s == "" || strings.Contains(s, ",") || strings.Trim(s, " \t") != s
		})
		s, err := FormatHeaderArray(items, StringText)
		if refuse != (err != nil) {
			t.Fatalf("FormatHeaderArray(%q): error %v, want refused %v", items, err, refuse)
		}
		if err != nil {
			return
		}
		h := http.Header{}
		h.Add("X-Items", s)
		got, present, err := DecodeHeaderArray(h, "X-Items", StringText)
		if err != nil || !present || !slices.Equal(got, items) {
			t.Fatalf("%q wrote %q, read back %q (present %v, error %v)", items, s, got, present, err)
		}
	})
}

// ListCorrect and CombineInvariant: the items of a list header are the non-empty elements of its
// lines without the spaces and tabs around them, however its lines are split or combined.
func FuzzHeaderLines(f *testing.F) {
	for _, s := range []string{"a,b", "a\nb", "a, ,b", " a ,\tb\n,c", "", "\n", ",,", "a,\n,b"} {
		f.Add(s)
	}
	f.Fuzz(func(t *testing.T, data string) {
		lines := strings.Split(data, "\n")
		var want []string
		for _, l := range lines {
			for _, e := range strings.Split(l, ",") {
				if e = strings.Trim(e, " \t"); e != "" {
					want = append(want, e)
				}
			}
		}
		split := http.Header{"X-Items": lines}
		joined := http.Header{"X-Items": {strings.Join(lines, ", ")}}
		a, _, errA := DecodeHeaderArray(split, "X-Items", StringText)
		b, _, errB := DecodeHeaderArray(joined, "X-Items", StringText)
		// The text codec refuses some elements (invalid UTF-8): then both readings fail.
		refused := slices.ContainsFunc(want, func(e string) bool { _, err := StringText.parse(e); return err != nil })
		if (errA != nil) != refused || (errB != nil) != refused {
			t.Fatalf("%q: errors %v, %v, want refused %v", lines, errA, errB, refused)
		}
		if refused {
			return
		}
		if !slices.Equal(a, want) || !slices.Equal(b, want) {
			t.Fatalf("%q: read %q split and %q joined, want %q", lines, a, b, want)
		}
	})
}

// ValueRefusal: SetResponseHeader refuses exactly the values that would not arrive as they are.
func FuzzResponseHeader(f *testing.F) {
	for _, s := range []string{"a", "", " a", "a\t", "a b", "a\x7f", "a\nb", "\t", "é"} {
		f.Add(s)
	}
	f.Fuzz(func(t *testing.T, value string) {
		control := strings.ContainsFunc(value, func(r rune) bool { return r == 0x7f || r < 0x20 && r != '\t' })
		refuse := control || strings.Trim(value, " \t") != value
		h := http.Header{}
		err := SetResponseHeader(h, "X-Value", value)
		if refuse != (err != nil) {
			t.Fatalf("SetResponseHeader(%q): error %v, want refused %v", value, err, refuse)
		}
		if err == nil && h.Get("X-Value") != value {
			t.Fatalf("SetResponseHeader(%q) set %q", value, h.Get("X-Value"))
		}
	})
}
