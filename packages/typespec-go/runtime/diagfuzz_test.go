package tsgo

import (
	"bytes"
	"encoding/json"
	"strconv"
	"strings"
	"testing"
	"unicode/utf8"
)

// sourceEntry is a value of a document as encoding/json finds it: its path, its exact bytes,
// and the exact bytes of its property key.
type sourceEntry struct {
	path Path
	raw  []byte
	key  []byte
}

// jsonEntries lists the values of a valid document with encoding/json (keys of duplicated
// properties and their subtrees are left out: the source does not choose between them). ok is
// false when the document cannot be compared exactly (invalid UTF-8, keys with replaced
// characters).
func jsonEntries(data []byte) (entries []sourceEntry, ok bool) {
	if !json.Valid(data) || !utf8.Valid(data) {
		return nil, false
	}
	var walk func(raw json.RawMessage, path Path, key []byte) bool
	walk = func(raw json.RawMessage, path Path, key []byte) bool {
		if len(path) > maxSourceDepth {
			return true
		}
		entries = append(entries, sourceEntry{path: path, raw: raw, key: key})
		d := json.NewDecoder(bytes.NewReader(raw))
		d.UseNumber()
		tok, err := d.Token()
		if err != nil {
			return false
		}
		switch tok {
		case json.Delim('{'):
			seen := map[string]int{}
			type member struct {
				name  string
				key   []byte
				value json.RawMessage
			}
			var members []member
			for d.More() {
				start := d.InputOffset()
				k, err := d.Token()
				if err != nil {
					return false
				}
				name := k.(string)
				keyText := bytes.TrimLeft(raw[start:d.InputOffset()], " \t\r\n,")
				keyText = bytes.TrimRight(keyText, " \t\r\n:")
				var v json.RawMessage
				if err := d.Decode(&v); err != nil {
					return false
				}
				seen[name]++
				members = append(members, member{name, bytes.Clone(keyText), v})
			}
			for _, m := range members {
				if seen[m.name] == 1 && !walk(m.value, append(slicesClip(path), m.name), m.key) {
					return false
				}
			}
		case json.Delim('['):
			for i := 0; d.More(); i++ {
				var v json.RawMessage
				if err := d.Decode(&v); err != nil {
					return false
				}
				if !walk(v, append(slicesClip(path), i), nil) {
					return false
				}
			}
		}
		return true
	}
	var root json.RawMessage
	if json.Unmarshal(data, &root) != nil {
		return nil, false
	}
	return entries, walk(root, Path{}, nil)
}

func slicesClip(p Path) Path { return p[:len(p):len(p)] }

// FuzzJSONSource checks the JSON source against encoding/json: every value of a valid document
// is found with its exact spelling and offset, and keys at their own offsets. Any input is
// resolved without panicking, and whatever is found is the document's own text.
func FuzzJSONSource(f *testing.F) {
	for _, s := range []string{
		`{"a":1,"b":[1,2,{"c":"x"}]}`, ` [ 1.0 , 1e0 , "1" , null ] `, `{"0":{"":true},"a b":"é\"\\"}`,
		`{"a":1,"a":2,"b":{"c":3}}`, `{"a":[1,2`, `{"a":tru}`, `"\ud800"`, `{"é":"é"}`, `[[[[[]]]]]`, `-0.0e-0`, `{"a":1}x`,
	} {
		f.Add([]byte(s))
	}
	f.Fuzz(func(t *testing.T, data []byte) {
		if len(data) > 1<<16 {
			return
		}
		src := JSONSource(data).(*jsonSource)
		entries, exact := jsonEntries(data)
		var reqs []SourceRequest
		for _, e := range entries {
			reqs = append(reqs, SourceRequest{Path: e.path, MaxBytes: len(data) + 1})
			if e.key != nil {
				reqs = append(reqs, SourceRequest{Path: e.path, Key: true, MaxBytes: len(data) + 1})
			}
		}
		// Paths that need not exist: never more than the document's own text.
		all := len(data) + 1
		reqs = append(reqs, SourceRequest{Path: Path{}, MaxBytes: all}, SourceRequest{Path: Path{"a"}, MaxBytes: all}, SourceRequest{Path: Path{0, "x", 1}, Key: true, MaxBytes: all})
		values := src.lookupAll(reqs)
		for i, v := range values {
			if v.State == SourcePresent || v.State == SourceNull {
				if v.Truncated || !v.Positioned || v.Offset < 0 || v.Offset+len(v.Text) > len(data) || string(data[v.Offset:v.Offset+len(v.Text)]) != v.Text {
					t.Fatalf("%v: %+v is not the document's text", reqs[i].Path, v)
				}
			}
		}
		if !exact {
			return
		}
		i := 0
		for _, e := range entries {
			v := values[i]
			i++
			state := SourcePresent
			if string(e.raw) == "null" {
				state = SourceNull
			}
			if v.State != state || v.Text != string(e.raw) {
				t.Fatalf("%v: got %+v, want %s", e.path, v, e.raw)
			}
			if e.key != nil {
				k := values[i]
				i++
				if k.State != SourcePresent || k.Text != string(e.key) || k.Offset >= v.Offset {
					t.Fatalf("key of %v: got %+v, want %s before %d", e.path, k, e.key, v.Offset)
				}
			}
		}
	})
}

// parseFormattedPath reads a path formatted by FormatPath with root "body" back into segments.
func parseFormattedPath(s string) (Path, bool) {
	p := Path{}
	if rest, ok := strings.CutPrefix(s, "body"); ok && (rest == "" || rest[0] == '[') {
		s = rest
	} else {
		// An identifier first segment.
		end := strings.IndexAny(s, ".[")
		if end < 0 {
			end = len(s)
		}
		p = append(p, s[:end])
		s = s[end:]
	}
	for s != "" {
		switch s[0] {
		case '.':
			s = s[1:]
			end := strings.IndexAny(s, ".[")
			if end < 0 {
				end = len(s)
			}
			p = append(p, s[:end])
			s = s[end:]
		case '[':
			if len(s) > 1 && s[1] == '"' {
				d := json.NewDecoder(strings.NewReader(s[1:]))
				var key string
				if d.Decode(&key) != nil {
					return nil, false
				}
				n := 1 + int(d.InputOffset())
				if n >= len(s) || s[n] != ']' {
					return nil, false
				}
				p = append(p, key)
				s = s[n+1:]
			} else {
				end := strings.IndexByte(s, ']')
				if end < 0 {
					return nil, false
				}
				n, err := strconv.Atoi(s[1:end])
				if err != nil {
					return nil, false
				}
				p = append(p, n)
				s = s[end+1:]
			}
		default:
			return nil, false
		}
	}
	return p, true
}

// FuzzFormatPath checks that formatted paths are unambiguous: they read back as the same typed
// segments (an index is never a key, "0" never an index, a key with dots never two keys).
func FuzzFormatPath(f *testing.F) {
	f.Add("items", "0", "a b", 3, uint8(0b0101))
	f.Add("", "é", "x.y", 0, uint8(0b1111))
	f.Add("[\"]", " ", "_1", 10, uint8(0))
	f.Fuzz(func(t *testing.T, a, b, c string, n int, mask uint8) {
		if !utf8.ValidString(a) || !utf8.ValidString(b) || !utf8.ValidString(c) {
			return
		}
		if n < 0 {
			n = -n
		}
		if n < 0 {
			n = 0
		}
		var p Path
		for i, s := range []string{a, b, c, ""} {
			if mask&(1<<i) != 0 {
				p = append(p, n+i)
			} else if s != "" || i < 3 {
				p = append(p, s)
			}
		}
		out := FormatPath("body", p)
		if !utf8.ValidString(out) {
			t.Fatalf("%q", out)
		}
		back, ok := parseFormattedPath(out)
		if !ok || !samePath(back, p) {
			t.Fatalf("%#v formats as %s, which reads as %#v", p, out, back)
		}
	})
}
