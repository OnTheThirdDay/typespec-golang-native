package tsgo

import (
	"bytes"
	"encoding/json"
	"fmt"
	"math"
	"math/big"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

// The default English presentation of diagnostics (readable messages and formatted paths). It
// reads only structured metadata, never the technical messages, except where a problem has no
// structured description (documented fallbacks).

// maxNumberText bounds formatted numbers; longer exact values are cut and marked with "…".
const maxNumberText = 100

// FormatPath formats a typed path for people: identifier keys with dots, other keys and indices
// in brackets (`items[0].filter["a b"]`). root names the value the path starts at; a path
// that is empty, or starts with an index or a non-identifier key, begins with it (`body`,
// `body[0]`, `body["a b"]`).
//
// An identifier is a non-empty key whose first character is a Unicode letter or "_" and whose
// other characters are letters, decimal digits or "_". Other keys, including "", "0", and keys
// with spaces, dots, brackets, quotes or slashes, are written as JSON strings in brackets, as
// is a first key equal to root (`body["body"]`), so that every path has its own text.
func FormatPath(root string, p Path) string {
	return formatPath(root, p, false)
}

// formatPath formats a path; keep begins it with root also before an identifier key
// (`query.limit`).
func formatPath(root string, p Path, keep bool) string {
	var b strings.Builder
	if keep && len(p) > 0 {
		b.WriteString(root)
	}
	for i, seg := range p {
		switch s := seg.(type) {
		case int:
			if i == 0 && !keep {
				b.WriteString(root)
			}
			b.WriteByte('[')
			b.WriteString(strconv.Itoa(s))
			b.WriteByte(']')
		case string:
			// A first key spelled like the root is bracketed: `body["body"]` is not `body`.
			if identifier(s) && (i > 0 || keep || s != root) {
				if i > 0 || keep {
					b.WriteByte('.')
				}
				b.WriteString(s)
			} else {
				if i == 0 && !keep {
					b.WriteString(root)
				}
				b.WriteByte('[')
				b.WriteString(jsonText(s))
				b.WriteByte(']')
			}
		default:
			if i == 0 && !keep {
				b.WriteString(root)
			}
			b.WriteString("[?]")
		}
	}
	if len(p) == 0 {
		return root
	}
	return b.String()
}

func identifier(s string) bool {
	if s == "" {
		return false
	}
	for i, r := range s {
		if r == utf8.RuneError {
			return false
		}
		if !(r == '_' || unicode.IsLetter(r) || i > 0 && unicode.IsDigit(r)) {
			return false
		}
	}
	return true
}

// jsonText encodes a string as JSON without HTML escaping.
func jsonText(s string) string {
	var b bytes.Buffer
	e := json.NewEncoder(&b)
	e.SetEscapeHTML(false)
	_ = e.Encode(s)
	return strings.TrimSuffix(b.String(), "\n")
}

// formatValue writes a declared value in JSON notation: strings quoted and escaped, numbers in
// canonical decimal notation, booleans and null.
func formatValue(v any) string {
	switch x := v.(type) {
	case nil:
		return "null"
	case string:
		return jsonText(x)
	case bool:
		return strconv.FormatBool(x)
	}
	if s, ok := formatNumber(v); ok {
		return s
	}
	return jsonText(fmt.Sprint(v))
}

// valueKey identifies a value for deduplication: JSON type and canonical text.
func valueKey(v any) string {
	switch v.(type) {
	case nil:
		return "null"
	case string:
		return "s" + formatValue(v)
	case bool:
		return "b" + formatValue(v)
	}
	if s, ok := formatNumber(v); ok {
		return "n" + s
	}
	return "?" + fmt.Sprint(v)
}

// formatNumber formats a number exactly and canonically (1, 0.5, 100, 1e300).
func formatNumber(v any) (string, bool) {
	switch x := v.(type) {
	case int:
		return strconv.Itoa(x), true
	case int8, int16, int32, int64:
		return fmt.Sprint(x), true
	case uint, uint8, uint16, uint32, uint64:
		return fmt.Sprint(x), true
	case float32:
		return formatFloat(float64(x), 32), true
	case float64:
		return formatFloat(x, 64), true
	case json.Number:
		return formatDecimal(string(x))
	case *big.Int:
		if x == nil {
			return "", false
		}
		return boundNumber(x.String()), true
	case *big.Rat:
		if x == nil {
			return "", false
		}
		return formatRat(x), true
	case Integer:
		return boundNumber(x.String()), true
	case Decimal:
		return formatDecimal(x.String())
	case string:
		return formatDecimal(x)
	}
	return "", false
}

// formatFloat writes a float in decimal notation, or with an exponent when it is very large or
// small (from 1e21, or below 1e-6, as JavaScript does), using its shortest exact digits.
func formatFloat(f float64, bits int) string {
	if math.IsNaN(f) || math.IsInf(f, 0) {
		return strconv.FormatFloat(f, 'g', -1, bits)
	}
	if f == 0 {
		return "0"
	}
	if a := math.Abs(f); a >= 1e21 || a < 1e-6 {
		s := strconv.FormatFloat(f, 'e', -1, bits)
		return strings.Replace(strings.Replace(s, "e+", "e", 1), "e-0", "e-", 1)
	}
	return strconv.FormatFloat(f, 'f', -1, bits)
}

// formatDecimal writes exact decimal text (a JSON number, an exact bound or a fraction "1/2")
// canonically: without exponent where ordinary notation is short enough, without trailing zeros.
func formatDecimal(s string) (string, bool) {
	r, ok := new(big.Rat).SetString(strings.TrimSpace(s))
	if !ok {
		return "", false
	}
	return formatRat(r), true
}

func formatRat(r *big.Rat) string {
	if r.IsInt() {
		return boundNumber(r.Num().String())
	}
	// A terminating decimal has a denominator of the form 2^a·5^b: max(a, b) digits.
	d := new(big.Int).Set(r.Denom())
	digits := 0
	for _, p := range []int64{2, 5} {
		n := 0
		q, m := new(big.Int), new(big.Int)
		for {
			q.QuoRem(d, big.NewInt(p), m)
			if m.Sign() != 0 {
				break
			}
			d.Set(q)
			n++
		}
		digits = max(digits, n)
	}
	if d.Cmp(big.NewInt(1)) != 0 || digits > maxNumberText {
		f, _ := r.Float64()
		return formatFloat(f, 64)
	}
	return boundNumber(r.FloatString(digits))
}

func boundNumber(s string) string {
	if len(s) > maxNumberText {
		return s[:maxNumberText] + "…"
	}
	return s
}

// listValues formats a set of values: X, X or Y, one of X, Y, Z (equal values once).
func listValues(values []any) string {
	var out []string
	seen := map[string]bool{}
	for _, v := range values {
		k := valueKey(v)
		if seen[k] {
			continue
		}
		seen[k] = true
		out = append(out, formatValue(v))
	}
	switch len(out) {
	case 0:
		return ""
	case 1:
		return out[0]
	case 2:
		return out[0] + " or " + out[1]
	}
	return "one of " + strings.Join(out, ", ")
}

// typePhrase names JSON types with their articles: "a string, an integer or null".
func typePhrase(types []string) string {
	var out []string
	seen := map[string]bool{}
	for _, t := range types {
		if seen[t] {
			continue
		}
		seen[t] = true
		switch t {
		case "null":
			out = append(out, "null")
		case "integer", "array", "object":
			out = append(out, "an "+t)
		case "string", "number", "boolean":
			out = append(out, "a "+t)
		default:
			out = append(out, t)
		}
	}
	switch len(out) {
	case 0:
		return ""
	case 1:
		return out[0]
	}
	return strings.Join(out[:len(out)-1], ", ") + " or " + out[len(out)-1]
}

func plural(n string, unit string) string {
	if n == "1" {
		return n + " " + unit
	}
	return n + " " + unit + "s"
}

// declaration is what a problem's readable message can rely on.
type declaration struct {
	types  []string
	values []any
	field  *FieldInfo
	object string
	fields []string
	absent bool // the value is missing (a union constant property)
}

// readable returns the default English message fragment of a diagnostic.
func readable(d *Diagnostic, decl declaration) string {
	det := d.Detail
	switch d.Kind {
	case ErrorTraversalLimit:
		return "could not be examined (too many problems)"
	case ErrorContentType, ErrorUnauthenticated, ErrorBodyTooLarge, ErrorNotAcceptable:
		return det.Message
	}
	if d.Kind == ErrorValidation {
		return readableValidation(d, decl)
	}
	values := decl.values
	if len(values) == 0 {
		values = det.Allowed
	}
	switch ProblemKind(det.Constraint) {
	case ProblemRequired:
		if len(values) > 0 {
			return "is required and must be " + listValues(values)
		}
		return "is required"
	case ProblemUnknownProperty, ProblemNever:
		msg := "is not a field of " + decl.object
		if len(decl.fields) > 0 {
			msg += " (fields: " + strings.Join(decl.fields, ", ") + ")"
		}
		return msg
	case ProblemDuplicateProperty:
		return "is a duplicate field"
	case ProblemLiteral, ProblemEnum, ProblemDiscriminator:
		if decl.absent && len(values) > 0 {
			return "is required and must be " + listValues(values)
		}
		if len(values) > 0 {
			return "must be " + listValues(values)
		}
	case ProblemType:
		if len(values) > 0 {
			return "must be " + listValues(values)
		}
		if types := decl.types; len(types) > 0 {
			return "must be " + typePhrase(types)
		}
		if jsonTypeName(det.Expected) {
			return "must be " + typePhrase([]string{det.Expected})
		}
	case ProblemUnion:
		if len(decl.types) > 0 {
			return "must be " + typePhrase(decl.types)
		}
		return "does not match any union variant"
	case ProblemRange:
		return readableRange(d, decl)
	case ProblemPrecision:
		return "is too large or too precise to be represented exactly"
	case ProblemFormat:
		// A parameter is text: its value is the number itself, not a JSON string.
		text := d.Location != "" && d.Location != "body"
		switch {
		case text && (strings.HasPrefix(det.Expected, "int") || strings.HasPrefix(det.Expected, "uint") || det.Expected == "integer"):
			return "must be an integer"
		case text && (strings.HasPrefix(det.Expected, "float") || det.Expected == "number" || det.Expected == "decimal"):
			return "must be a number"
		case strings.HasPrefix(det.Expected, "int") || strings.HasPrefix(det.Expected, "uint") || det.Expected == "integer":
			return "must be a string containing an integer"
		case strings.HasPrefix(det.Expected, "float") || det.Expected == "number" || det.Expected == "decimal":
			return "must be a string containing a number"
		case det.Expected != "":
			return "must be a valid " + det.Expected
		}
	case ProblemUnicode:
		return "must be valid Unicode text"
	case ProblemItems:
		if n, ok := formatNumber(det.Minimum); ok {
			return "must have exactly " + plural(n, "item")
		}
	case ProblemSyntax:
		return "is not valid JSON"
	}
	return det.Message
}

// readableRange describes a number outside its Go representation, preferring the property's
// declared bound where it is the more restrictive one.
func readableRange(d *Diagnostic, decl declaration) string {
	det := d.Detail
	negative := false
	if raw, ok := det.Value.(json.RawMessage); ok {
		negative = bytes.HasPrefix(bytes.TrimSpace(raw), []byte("-"))
	} else if d.Value.Text != "" {
		negative = strings.HasPrefix(strings.TrimSpace(d.Value.Text), "-")
	}
	limit, exclusive := det.Maximum, false
	if negative {
		limit = det.Minimum
	}
	bound, ok := formatNumber(limit)
	if f := decl.field; f != nil {
		schema, schemaExclusive := f.Maximum, f.ExclusiveMaximum
		if negative {
			schema, schemaExclusive = f.Minimum, f.ExclusiveMinimum
		}
		if s, sok := formatDecimal(schema); schema != "" && sok {
			if !ok || moreRestrictive(schema, fmt.Sprint(limit), negative) {
				bound, exclusive, ok = s, schemaExclusive, true
			}
		}
	}
	if !ok {
		return "is outside the range of the declared type"
	}
	switch {
	case negative && exclusive:
		return "must be greater than " + bound
	case negative:
		return "must be at least " + bound
	case exclusive:
		return "must be less than " + bound
	}
	return "must be at most " + bound
}

// moreRestrictive reports whether bound a restricts more than b: smaller for an upper bound,
// larger for a lower bound.
func moreRestrictive(a, b string, lower bool) bool {
	x, ok1 := new(big.Rat).SetString(a)
	y, ok2 := new(big.Rat).SetString(b)
	if !ok1 || !ok2 {
		return ok1
	}
	if lower {
		return x.Cmp(y) > 0
	}
	return x.Cmp(y) < 0
}

func readableValidation(d *Diagnostic, decl declaration) string {
	det := d.Detail
	if det.Limit == nil && det.Constraint != "url" && det.Constraint != "number" && det.Constraint != "decimal128" {
		// An application-defined check (or one reusing a constraint name without its bound).
		return det.Message
	}
	bound := func() string {
		s, ok := formatNumber(det.Limit)
		if !ok {
			s = fmt.Sprint(det.Limit)
		}
		return s
	}
	switch det.Constraint {
	case "minimum":
		return "must be at least " + bound()
	case "maximum":
		return "must be at most " + bound()
	case "exclusiveMinimum":
		return "must be greater than " + bound()
	case "exclusiveMaximum":
		return "must be less than " + bound()
	case "minLength":
		return "must be at least " + plural(bound(), "character") + " long"
	case "maxLength":
		return "must be at most " + plural(bound(), "character") + " long"
	case "minItems":
		return "must have at least " + plural(bound(), "item")
	case "maxItems":
		return "must have at most " + plural(bound(), "item")
	case "pattern":
		if p, ok := det.Limit.(string); ok {
			return "must match the pattern " + jsonText(p)
		}
	case "enum":
		if values := anySlice(det.Limit); len(values) > 0 {
			return "must be " + listValues(values)
		}
	case "url":
		return "must be an absolute URL"
	case "number":
		return "must be a finite number"
	case "decimal128":
		return "must fit in a decimal128"
	case "safeint":
		if v, ok := det.Value.(int64); ok && v < 0 {
			return "must be at least -" + bound()
		}
		return "must be at most " + bound()
	case string(ErrorTraversalLimit):
		return "could not be examined (too many problems)"
	}
	// An application-defined check, or a problem without structured description.
	return det.Message
}
