package tsgo

import (
	"encoding/json"
	"unicode/utf8"
)

// A one-pass JSON splitter for the readers of objects and arrays. It accepts exactly the JSON
// that encoding/json accepts (RFC 8259: the escapes, control characters, numbers and literals
// that its scanner allows; bytes of strings are not checked as UTF-8, as encoding/json does not)
// and hands each member its span of the input, without copying. It is a fast path only: on
// anything else (a syntax error, nesting near encoding/json's limit, and for objects a key that
// is escaped, not UTF-8, or repeated) the caller falls back to the encoding/json reader, which
// gives the error. So what is accepted, and every error and its message, stay as they were.

// fastMaxDepth stays below encoding/json's limit of 10000 nested values: deeper input goes to the
// fallback, which decides.
const fastMaxDepth = 9000

func isJSONSpace(c byte) bool { return c == ' ' || c == '\t' || c == '\n' || c == '\r' }

func skipJSONSpace(data []byte, i int) int {
	for i < len(data) && isJSONSpace(data[i]) {
		i++
	}
	return i
}

// scanJSONString reads the string that starts at data[i] == '"'. It returns the index after the
// closing quote, and whether the string has an escape.
func scanJSONString(data []byte, i int) (end int, escaped, ok bool) {
	i++
	for i < len(data) {
		c := data[i]
		switch {
		case c == '"':
			return i + 1, escaped, true
		case c < 0x20:
			return 0, false, false
		case c == '\\':
			escaped = true
			i++
			if i >= len(data) {
				return 0, false, false
			}
			switch data[i] {
			case '"', '\\', '/', 'b', 'f', 'n', 'r', 't':
				i++
			case 'u':
				if i+4 >= len(data) {
					return 0, false, false
				}
				for _, h := range data[i+1 : i+5] {
					if !isHexDigit(h) {
						return 0, false, false
					}
				}
				i += 5
			default:
				return 0, false, false
			}
		default:
			i++
		}
	}
	return 0, false, false
}

func isHexDigit(c byte) bool {
	return '0' <= c && c <= '9' || 'a' <= c && c <= 'f' || 'A' <= c && c <= 'F'
}

func isDigit(c byte) bool { return '0' <= c && c <= '9' }

// scanJSONNumber reads -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)? from data[i].
func scanJSONNumber(data []byte, i int) (int, bool) {
	if i < len(data) && data[i] == '-' {
		i++
	}
	switch {
	case i < len(data) && data[i] == '0':
		i++
	case i < len(data) && '1' <= data[i] && data[i] <= '9':
		for i < len(data) && isDigit(data[i]) {
			i++
		}
	default:
		return 0, false
	}
	if i < len(data) && data[i] == '.' {
		i++
		if i >= len(data) || !isDigit(data[i]) {
			return 0, false
		}
		for i < len(data) && isDigit(data[i]) {
			i++
		}
	}
	if i < len(data) && (data[i] == 'e' || data[i] == 'E') {
		i++
		if i < len(data) && (data[i] == '+' || data[i] == '-') {
			i++
		}
		if i >= len(data) || !isDigit(data[i]) {
			return 0, false
		}
		for i < len(data) && isDigit(data[i]) {
			i++
		}
	}
	return i, true
}

func scanJSONLiteral(data []byte, i int, lit string) (int, bool) {
	if len(data)-i < len(lit) || string(data[i:i+len(lit)]) != lit {
		return 0, false
	}
	return i + len(lit), true
}

// scanJSONValue reads the value that starts at data[i] (not a space) and returns the index after
// it. depth is the number of arrays and objects around it.
func scanJSONValue(data []byte, i, depth int) (int, bool) {
	if i >= len(data) {
		return 0, false
	}
	switch c := data[i]; {
	case c == '"':
		end, _, ok := scanJSONString(data, i)
		return end, ok
	case c == '{':
		if depth >= fastMaxDepth {
			return 0, false
		}
		i = skipJSONSpace(data, i+1)
		if i < len(data) && data[i] == '}' {
			return i + 1, true
		}
		for {
			if i >= len(data) || data[i] != '"' {
				return 0, false
			}
			end, _, ok := scanJSONString(data, i)
			if !ok {
				return 0, false
			}
			i = skipJSONSpace(data, end)
			if i >= len(data) || data[i] != ':' {
				return 0, false
			}
			if i, ok = scanJSONValue(data, skipJSONSpace(data, i+1), depth+1); !ok {
				return 0, false
			}
			i = skipJSONSpace(data, i)
			if i >= len(data) {
				return 0, false
			}
			if data[i] == '}' {
				return i + 1, true
			}
			if data[i] != ',' {
				return 0, false
			}
			i = skipJSONSpace(data, i+1)
		}
	case c == '[':
		if depth >= fastMaxDepth {
			return 0, false
		}
		i = skipJSONSpace(data, i+1)
		if i < len(data) && data[i] == ']' {
			return i + 1, true
		}
		for {
			var ok bool
			if i, ok = scanJSONValue(data, i, depth+1); !ok {
				return 0, false
			}
			i = skipJSONSpace(data, i)
			if i >= len(data) {
				return 0, false
			}
			if data[i] == ']' {
				return i + 1, true
			}
			if data[i] != ',' {
				return 0, false
			}
			i = skipJSONSpace(data, i+1)
		}
	case c == '-' || isDigit(c):
		return scanJSONNumber(data, i)
	case c == 't':
		return scanJSONLiteral(data, i, "true")
	case c == 'f':
		return scanJSONLiteral(data, i, "false")
	case c == 'n':
		return scanJSONLiteral(data, i, "null")
	}
	return 0, false
}

// fastObjectReader splits data, which must be one JSON object with spaces around it at most, into
// an ObjectReader. ok is false when the encoding/json reader must decide (see above).
func fastObjectReader(data []byte) (*ObjectReader, bool) {
	i := skipJSONSpace(data, 0)
	if i >= len(data) || data[i] != '{' {
		return nil, false
	}
	r := newObjectReader()
	i = skipJSONSpace(data, i+1)
	if i < len(data) && data[i] == '}' {
		i++
	} else {
		for {
			if i >= len(data) || data[i] != '"' {
				return nil, false
			}
			end, escaped, ok := scanJSONString(data, i)
			if !ok || escaped || !utf8.Valid(data[i+1:end-1]) {
				return nil, false
			}
			key := data[i+1 : end-1 : end-1]
			i = skipJSONSpace(data, end)
			if i >= len(data) || data[i] != ':' {
				return nil, false
			}
			start := skipJSONSpace(data, i+1)
			if i, ok = scanJSONValue(data, start, 1); !ok {
				return nil, false
			}
			if !r.add(key, data[start:i:i]) {
				return nil, false
			}
			i = skipJSONSpace(data, i)
			if i >= len(data) {
				return nil, false
			}
			if data[i] == '}' {
				i++
				break
			}
			if data[i] != ',' {
				return nil, false
			}
			i = skipJSONSpace(data, i+1)
		}
	}
	if skipJSONSpace(data, i) != len(data) {
		return nil, false
	}
	return r, true
}

// fastArrayItems splits data, which must be one JSON array with spaces around it at most, into
// the spans of its items. ok is false when encoding/json must decide.
func fastArrayItems(data []byte) ([]json.RawMessage, bool) {
	i := skipJSONSpace(data, 0)
	if i >= len(data) || data[i] != '[' {
		return nil, false
	}
	items := []json.RawMessage{}
	i = skipJSONSpace(data, i+1)
	if i < len(data) && data[i] == ']' {
		i++
	} else {
		for {
			start := i
			var ok bool
			if i, ok = scanJSONValue(data, start, 1); !ok {
				return nil, false
			}
			items = append(items, data[start:i:i])
			i = skipJSONSpace(data, i)
			if i >= len(data) {
				return nil, false
			}
			if data[i] == ']' {
				i++
				break
			}
			if data[i] != ',' {
				return nil, false
			}
			i = skipJSONSpace(data, i+1)
		}
	}
	if skipJSONSpace(data, i) != len(data) {
		return nil, false
	}
	return items, true
}
