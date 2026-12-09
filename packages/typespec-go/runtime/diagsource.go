package tsgo

import (
	"context"
	"encoding/json"
	"sync"
	"unicode/utf8"
)

// SourceState tells what a diagnostic source knows about a value or key.
type SourceState uint8

const (
	// SourceUnavailable: the source cannot tell (no source, input that is not JSON, a position
	// beyond a syntax error, an ambiguous duplicate key, a resolver that does not know).
	SourceUnavailable SourceState = iota
	// SourcePresent: the value (or key) is in the source; Text holds it.
	SourcePresent
	// SourceNull: the value is an explicit JSON null in the source.
	SourceNull
	// SourceMissing: the property is absent from the source (also a value that normalization
	// inserted before decoding).
	SourceMissing
	// SourceRedacted: the value is in the source but withheld (DiagnosticOptions).
	SourceRedacted
)

var sourceStateNames = [...]string{"unavailable", "present", "null", "missing", "redacted"}

func (s SourceState) String() string {
	if int(s) < len(sourceStateNames) {
		return sourceStateNames[s]
	}
	return "unavailable"
}

// MarshalText encodes the state as its name.
func (s SourceState) MarshalText() ([]byte, error) { return []byte(s.String()), nil }

// SourceValue is what a diagnostic source knows about a value or a key.
type SourceValue struct {
	State SourceState `json:"state"`
	// Text is the original JSON text of the value (Present, Null), or the key as a JSON string
	// with its original escapes (key lookups). Truncated: Text was cut at the byte limit, on a
	// UTF-8 boundary, and ends with "…"; it is then no longer JSON.
	Text      string `json:"text,omitempty"`
	Truncated bool   `json:"truncated,omitempty"`
	// Offset is a byte offset into the source when Positioned: the first byte of the value (the
	// opening quote of the key for key lookups), or for Missing the closing brace of the object
	// that lacks the property. Diagnostics are ordered by it.
	Offset     int  `json:"offset,omitempty"`
	Positioned bool `json:"positioned,omitempty"`
}

// SourceRequest asks a diagnostic source about the value at Path (Key: about the property name
// or record key that Path's last segment names). MaxBytes bounds the text to return.
type SourceRequest struct {
	Path     Path
	Key      bool
	MaxBytes int
}

// DiagnosticSource gives the original text and position of the values a diagnostic report
// describes. The default source of a generated handler is the JSON body its decoder received
// (emitter option diagnostics); an application that normalizes request bodies before decoding
// supplies the original with WithDiagnosticSource, mapping the decoder's paths to it.
//
// A source affects reporting only. Its Lookup is called on the request's goroutine while a
// report is built, at most once per problem; it must do bounded work, must not retain the
// request beyond it, and must report what it does not know as SourceUnavailable or
// SourceMissing rather than present normalized values as the client's input.
type DiagnosticSource interface {
	Lookup(SourceRequest) SourceValue
}

type sourceKey struct{}

// WithDiagnosticSource returns a context whose requests report diagnostics against source
// (DiagnoseRequest): for example the original body when a middleware normalized it.
func WithDiagnosticSource(ctx context.Context, source DiagnosticSource) context.Context {
	return context.WithValue(ctx, sourceKey{}, source)
}

// DiagnosticSourceFrom returns the source set by WithDiagnosticSource, if any.
func DiagnosticSourceFrom(ctx context.Context) (DiagnosticSource, bool) {
	s, ok := ctx.Value(sourceKey{}).(DiagnosticSource)
	return s, ok && s != nil
}

// JSONSource is a diagnostic source over a JSON document. It returns the exact source spelling
// (number tokens, string escapes, whitespace inside values) and byte offsets. Lookups scan the
// document without decoding it: Diagnose resolves all of a report's lookups in one pass, and
// direct Lookup calls share a scanning budget of a few passes over the document, beyond which
// they report SourceUnavailable. Values after a syntax error and values of duplicated keys are
// SourceUnavailable; the key of a duplicated property is its second occurrence.
func JSONSource(data []byte) DiagnosticSource {
	return &jsonSource{data: data, budget: 8*len(data) + 1<<20}
}

type jsonSource struct {
	data   []byte
	mu     sync.Mutex
	budget int // bytes left to scan
}

func (s *jsonSource) Lookup(req SourceRequest) SourceValue {
	return s.lookupAll([]SourceRequest{req})[0]
}

// lookupAll resolves several requests in one scan of the document.
func (s *jsonSource) lookupAll(reqs []SourceRequest) []SourceValue {
	out := make([]SourceValue, len(reqs))
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.budget < len(s.data) {
		return out
	}
	s.budget -= len(s.data)
	root := &scanNode{}
	nodes := make([]*scanNode, len(reqs))
	for i, r := range reqs {
		if len(r.Path) > maxSourceDepth {
			continue
		}
		n := root
		for _, seg := range r.Path {
			n = n.child(seg)
		}
		nodes[i] = n
	}
	sc := scanner{data: s.data}
	sc.ws()
	if sc.value(root) {
		sc.ws()
	}
	for i, r := range reqs {
		if n := nodes[i]; n != nil {
			out[i] = n.result(s.data, r)
		}
	}
	return out
}

// maxSourceDepth bounds the paths the JSON source resolves (and so its recursion).
const maxSourceDepth = 1000

// scanNode is a position of the requested paths and what the scan found there.
type scanNode struct {
	children map[any]*scanNode
	state    SourceState // SourcePresent, SourceNull, SourceMissing or SourceUnavailable
	start    int         // value
	end      int
	keyStart int // property key
	keyEnd   int
	hasKey   bool
	missing  int // closing brace of the object lacking the property
	dup      bool
}

func (n *scanNode) child(seg any) *scanNode {
	if n.children == nil {
		n.children = map[any]*scanNode{}
	}
	c := n.children[seg]
	if c == nil {
		c = &scanNode{}
		n.children[seg] = c
	}
	return c
}

func (n *scanNode) result(data []byte, r SourceRequest) SourceValue {
	if r.Key {
		if !n.hasKey {
			if n.state == SourceMissing {
				return SourceValue{State: SourceMissing, Offset: n.missing, Positioned: true}
			}
			return SourceValue{}
		}
		return boundedSource(SourcePresent, data[n.keyStart:n.keyEnd], n.keyStart, r.MaxBytes)
	}
	switch {
	case n.dup:
		return SourceValue{}
	case n.state == SourceMissing:
		return SourceValue{State: SourceMissing, Offset: n.missing, Positioned: true}
	case n.state == SourcePresent || n.state == SourceNull:
		return boundedSource(n.state, data[n.start:n.end], n.start, r.MaxBytes)
	}
	return SourceValue{}
}

// boundedSource returns text cut at max bytes on a UTF-8 boundary, marked with "…".
func boundedSource(state SourceState, text []byte, offset, max int) SourceValue {
	v := SourceValue{State: state, Offset: offset, Positioned: true}
	if max <= 0 {
		max = MaxDetailValueBytes
	}
	if len(text) > max {
		cut := max
		for cut > 0 && !utf8.RuneStart(text[cut]) {
			cut--
		}
		v.Text, v.Truncated = string(text[:cut])+"…", true
		return v
	}
	v.Text = string(text)
	return v
}

// scanner walks a JSON document, recording the requested positions. It stops at the first
// syntax error: positions after it stay unavailable.
type scanner struct {
	data []byte
	pos  int
}

func (sc *scanner) ws() {
	for sc.pos < len(sc.data) {
		switch sc.data[sc.pos] {
		case ' ', '\t', '\n', '\r':
			sc.pos++
		default:
			return
		}
	}
}

// value scans the value at pos for node n (nil: skip it).
func (sc *scanner) value(n *scanNode) bool {
	if n == nil || n.children == nil {
		start := sc.pos
		if !sc.skip() {
			return false
		}
		if n != nil {
			n.start, n.end, n.state = start, sc.pos, SourcePresent
			if string(sc.data[start:sc.pos]) == "null" {
				n.state = SourceNull
			}
		}
		return true
	}
	n.start, n.state = sc.pos, SourcePresent
	if sc.pos >= len(sc.data) {
		n.state = SourceUnavailable
		return false
	}
	var ok bool
	switch sc.data[sc.pos] {
	case '{':
		ok = sc.object(n)
	case '[':
		ok = sc.array(n)
	default:
		ok = sc.skip()
		if ok && string(sc.data[n.start:sc.pos]) == "null" {
			n.state = SourceNull
		}
	}
	if !ok {
		n.state = SourceUnavailable
		return false
	}
	n.end = sc.pos
	return true
}

func (sc *scanner) object(n *scanNode) bool {
	sc.pos++ // {
	seen := map[string]bool{}
	sc.ws()
	if sc.pos < len(sc.data) && sc.data[sc.pos] == '}' {
		sc.pos++
		n.missingChildren(sc.pos-1, seen)
		return true
	}
	for {
		sc.ws()
		keyStart := sc.pos
		if !sc.str() {
			return false
		}
		keyEnd := sc.pos
		key, ok := jsonKey(sc.data[keyStart:keyEnd])
		if !ok {
			return false
		}
		sc.ws()
		if sc.pos >= len(sc.data) || sc.data[sc.pos] != ':' {
			return false
		}
		sc.pos++
		sc.ws()
		c := n.children[key]
		if c != nil && seen[key] {
			// A duplicate: its value is ambiguous; its key is reported at this occurrence.
			if !c.dup {
				c.keyStart, c.keyEnd = keyStart, keyEnd
			}
			c.dup = true
			if !sc.skip() {
				return false
			}
		} else {
			seen[key] = true
			if c != nil {
				c.keyStart, c.keyEnd, c.hasKey = keyStart, keyEnd, true
			}
			if !sc.value(c) {
				return false
			}
		}
		sc.ws()
		if sc.pos >= len(sc.data) {
			return false
		}
		switch sc.data[sc.pos] {
		case ',':
			sc.pos++
		case '}':
			sc.pos++
			n.missingChildren(sc.pos-1, seen)
			return true
		default:
			return false
		}
	}
}

// missingChildren marks the requested properties the object does not have.
func (n *scanNode) missingChildren(end int, seen map[string]bool) {
	for k, c := range n.children {
		if s, ok := k.(string); ok && !seen[s] {
			c.state, c.missing = SourceMissing, end
		}
	}
}

func (sc *scanner) array(n *scanNode) bool {
	sc.pos++ // [
	sc.ws()
	if sc.pos < len(sc.data) && sc.data[sc.pos] == ']' {
		sc.pos++
		return true
	}
	for i := 0; ; i++ {
		sc.ws()
		if !sc.value(n.children[i]) {
			return false
		}
		sc.ws()
		if sc.pos >= len(sc.data) {
			return false
		}
		switch sc.data[sc.pos] {
		case ',':
			sc.pos++
		case ']':
			sc.pos++
			return true
		default:
			return false
		}
	}
}

// skip moves past one value without recording anything (iteratively, any depth).
func (sc *scanner) skip() bool {
	depth := 0
	for {
		sc.ws()
		if sc.pos >= len(sc.data) {
			return false
		}
		switch c := sc.data[sc.pos]; c {
		case '{', '[':
			depth++
			sc.pos++
			continue
		case '}', ']':
			if depth == 0 {
				return false
			}
			depth--
			sc.pos++
		case '"':
			if !sc.str() {
				return false
			}
			if depth > 0 {
				sc.ws()
				if sc.pos < len(sc.data) && sc.data[sc.pos] == ':' {
					sc.pos++
					continue
				}
			}
		case ',', ':':
			if depth == 0 {
				return false
			}
			sc.pos++
			continue
		default:
			start := sc.pos
			for sc.pos < len(sc.data) && literalByte(sc.data[sc.pos]) {
				sc.pos++
			}
			if !literalToken(sc.data[start:sc.pos]) {
				return false
			}
		}
		if depth == 0 {
			return true
		}
		sc.ws()
		if sc.pos < len(sc.data) && sc.data[sc.pos] == ',' {
			sc.pos++
		}
	}
}

// literalToken reports whether t is true, false, null or a JSON number.
func literalToken(t []byte) bool {
	switch string(t) {
	case "true", "false", "null":
		return true
	case "":
		return false
	}
	return (t[0] == '-' || t[0] >= '0' && t[0] <= '9') && json.Valid(t)
}

// literalByte reports whether c can be part of a number or of true, false and null.
func literalByte(c byte) bool {
	return c >= '0' && c <= '9' || c >= 'a' && c <= 'z' || c == '-' || c == '+' || c == '.' || c == 'E'
}

// str moves past a JSON string starting at pos.
func (sc *scanner) str() bool {
	if sc.pos >= len(sc.data) || sc.data[sc.pos] != '"' {
		return false
	}
	for i := sc.pos + 1; i < len(sc.data); i++ {
		switch sc.data[i] {
		case '\\':
			i++
		case '"':
			sc.pos = i + 1
			return true
		}
	}
	return false
}

// jsonKey decodes a JSON string (a property key).
func jsonKey(raw []byte) (string, bool) {
	inner := raw[1 : len(raw)-1]
	for _, c := range inner {
		if c == '\\' {
			var s string
			if json.Unmarshal(raw, &s) != nil {
				return "", false
			}
			return s, true
		}
	}
	return string(inner), true
}
