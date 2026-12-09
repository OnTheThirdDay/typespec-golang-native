package tsgo

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"
	"unicode/utf8"
)

// JSONKind is the kind of a JSON value, determined from its first significant byte.
type JSONKind int

// The JSON kinds. ProbeJSONKind is adapted from the Azure TypeSpec Go emitter
// (github.com/Azure/typespec-azure packages/typespec-go/src/codegen/core/unions.ts, commit
// 6d580c6702b01dc587a9948cb03c9c3350dda89b, MIT License).
const (
	KindUnknown JSONKind = iota
	KindObject
	KindArray
	KindString
	KindNumber
	KindBool
	KindNull
	KindEmpty
)

func (k JSONKind) String() string {
	switch k {
	case KindObject:
		return "object"
	case KindArray:
		return "array"
	case KindString:
		return "string"
	case KindNumber:
		return "number"
	case KindBool:
		return "boolean"
	case KindNull:
		return "null"
	case KindEmpty:
		return "empty input"
	}
	return "invalid JSON"
}

// ProbeJSONKind returns the kind of the JSON value in data without parsing it.
func ProbeJSONKind(data []byte) JSONKind {
	if len(data) == 0 {
		return KindEmpty
	}
	for _, b := range data {
		switch b {
		case ' ', '\t', '\r', '\n':
			continue
		case '{':
			return KindObject
		case '[':
			return KindArray
		case '"':
			return KindString
		case 't', 'f':
			return KindBool
		case 'n':
			return KindNull
		case '-', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9':
			return KindNumber
		default:
			return KindUnknown
		}
	}
	return KindEmpty
}

// UnionVariant is one candidate of an undiscriminated union, tried in declaration order.
type UnionVariant struct {
	Name string
	// Label is the variant's diagnostic label and Types the JSON types its values can take
	// ("integer" for integer types), when the generated code carries them (emitter option
	// diagnostics). They only affect diagnostics.
	Label string
	Types []string
	Kinds []JSONKind // JSON kinds the variant can accept (nil = any)
	// Consts are the variant's required constant (single-literal) properties. When no variant
	// decodes a value, they identify the variants the value was meant for, whose failures alone
	// are then reported; they never influence which variant is selected.
	Consts []UnionConst
	// Try decodes and validates data. It returns a function storing the decoded value (nil if
	// the data does not decode structurally), whether the variant accounts for every property
	// of a JSON object (see Covers), and the decoding or validation error. The validation checks
	// the declared constraints only (NewConstraintValidator): application checks never take part
	// in selecting a variant. A decoding error may carry the union holding the partially decoded
	// variant (WithPartial), kept when that variant is the one reported.
	Try func(data []byte) (commit func(), exact bool, err error)
}

// UnionConst is a constant property of a union variant: its JSON name and JSON value.
type UnionConst struct {
	Property string
	Value    string
}

// DecodeUnion implements the documented decoding policy for undiscriminated unions. Variants
// are tried in declaration order and the selected one is:
//
//  1. the first variant that decodes, validates and accounts for every property of an object;
//  2. otherwise the first variant that decodes and validates;
//  3. otherwise the first variant that decodes structurally (its constraint violations are then
//     reported by Validate, with the precise path, as for any other value).
//
// If no variant decodes, the error reports the failures of the variants whose constant
// properties the value matches: a single such variant's errors (all of them when several
// properties failed) are returned with their precise paths, each wrapped in a *VariantError, and
// with the partially decoded variant; several variants are reported as a *UnionError.
func DecodeUnion(data []byte, variants []UnionVariant) error {
	kind := ProbeJSONKind(data)
	var failed []VariantError
	var consts [][]UnionConst
	var valid, invalid func()
	for _, v := range variants {
		if v.Kinds != nil && !containsKind(v.Kinds, kind) {
			continue
		}
		commit, exact, err := v.Try(data)
		switch {
		case commit == nil:
			// Kept as values: formatting happens only if the error is reported.
			failed = append(failed, VariantError{Variant: v.Name, Label: v.Label, Err: err})
			consts = append(consts, v.Consts)
		case err != nil:
			if invalid == nil {
				invalid = commit
			}
		case exact:
			commit()
			return nil
		case valid == nil:
			valid = commit
		}
	}
	if valid != nil {
		valid()
		return nil
	}
	if invalid != nil {
		invalid()
		return nil
	}
	if len(failed) == 0 {
		return &DecodeError{Err: &DecodeProblem{Kind: ProblemUnion, Got: kind.String(), Message: fmt.Sprintf("no union variant accepts a JSON %s", kind), Declared: unionDeclared(variants)}}
	}
	return unionFailure(data, kind, failed, consts)
}

// unionDeclared summarizes the JSON types of a union's variants (nil when a variant can take any
// JSON value), for "no variant accepts" problems.
func unionDeclared(variants []UnionVariant) *Declared {
	var types []string
	add := func(t string) {
		if !slices.Contains(types, t) {
			types = append(types, t)
		}
	}
	for _, v := range variants {
		switch {
		case len(v.Types) > 0:
			for _, t := range v.Types {
				add(t)
			}
		case v.Kinds == nil:
			return nil
		default:
			for _, k := range v.Kinds {
				add(k.String())
			}
		}
	}
	return &Declared{Types: types}
}

// DecodeOneOfUnion decodes an undiscriminated union declared with OpenAPI's @oneOf: the value
// must be valid for exactly one variant (it decodes and satisfies the variant's declared
// constraints), as JSON Schema's oneOf requires. Every applicable variant is tried. A value that
// several variants accept is rejected with a ProblemUnion error naming them. Otherwise the result
// is DecodeUnion's: the one valid variant, else the first variant that decodes (Validate then
// reports its constraint violations), else the failures of the variants.
func DecodeOneOfUnion(data []byte, variants []UnionVariant) error {
	kind := ProbeJSONKind(data)
	var failed []VariantError
	var consts [][]UnionConst
	var valid, invalid func()
	var accepted []string
	for _, v := range variants {
		if v.Kinds != nil && !containsKind(v.Kinds, kind) {
			continue
		}
		commit, _, err := v.Try(data)
		switch {
		case commit == nil:
			failed = append(failed, VariantError{Variant: v.Name, Label: v.Label, Err: err})
			consts = append(consts, v.Consts)
		case err != nil:
			if invalid == nil {
				invalid = commit
			}
		default:
			accepted = append(accepted, v.Name)
			if valid == nil {
				valid = commit
			}
		}
	}
	switch {
	case len(accepted) > 1:
		return &DecodeError{Err: &DecodeProblem{Kind: ProblemUnion, Got: kind.String(), Message: fmt.Sprintf("the value matches %d variants of a oneOf union (%s); exactly one must match", len(accepted), strings.Join(accepted, ", "))}}
	case valid != nil:
		valid()
		return nil
	case invalid != nil:
		invalid()
		return nil
	case len(failed) == 0:
		return &DecodeError{Err: &DecodeProblem{Kind: ProblemUnion, Got: kind.String(), Message: fmt.Sprintf("no union variant accepts a JSON %s", kind), Declared: unionDeclared(variants)}}
	}
	return unionFailure(data, kind, failed, consts)
}

// unionFailure selects the variant failures worth reporting, using only the constant properties
// declared by the variants.
func unionFailure(data []byte, kind JSONKind, failed []VariantError, consts [][]UnionConst) error {
	candidates := failed
	if kind == KindObject {
		if r, err := NewObjectReader(data); err == nil {
			var matching []int
			for i := range failed {
				if constsMatch(r.fields, consts[i]) {
					matching = append(matching, i)
				}
			}
			if len(matching) > 0 {
				// A variant whose constants include those of every other matching variant is the
				// one identified (`type: "item"; version: 2` over `type: "item"`).
				if i, ok := mostSpecific(matching, consts); ok {
					return attribute(failed[i].Variant, failed[i].Label, failed[i].Err, false)
				}
				candidates = pick(failed, matching)
			} else if p, values, closest, ok := mismatchedConst(r.fields, consts); ok {
				// The variants matching the most constants all declare p, and the value matches
				// none of them: p is what fails (`version: 3` among `type: "item"` variants).
				got := "missing"
				raw, found := r.fields[p]
				if found {
					got = truncate(string(bytes.TrimSpace(raw)))
				}
				return WithPath(p, &UnionError{Kind: kind, Variants: pick(failed, closest), allowed: values, absent: !found, msg: fmt.Sprintf("%s identifies no union variant (expected %s)", got, joinLimited(values, " or "))})
			}
		}
	}
	if len(candidates) == 1 {
		return attribute(candidates[0].Variant, candidates[0].Label, candidates[0].Err, false)
	}
	return &DecodeError{Err: &UnionError{Kind: kind, Variants: candidates}}
}

func pick(failed []VariantError, indexes []int) []VariantError {
	out := make([]VariantError, len(indexes))
	for i, x := range indexes {
		out[i] = failed[x]
	}
	return out
}

// mostSpecific returns the variant among matching whose constant properties strictly include
// those of every other one. All of them match the value, so their shared constants agree.
func mostSpecific(matching []int, consts [][]UnionConst) (int, bool) {
	if len(matching) == 1 {
		return matching[0], true
	}
	declares := func(cs []UnionConst, p string) bool {
		for _, c := range cs {
			if c.Property == p {
				return true
			}
		}
		return false
	}
	for _, c := range matching {
		ok := true
		for _, m := range matching {
			if m == c {
				continue
			}
			if len(consts[m]) >= len(consts[c]) {
				ok = false
				break
			}
			for _, x := range consts[m] {
				ok = ok && declares(consts[c], x.Property)
			}
			if !ok {
				break
			}
		}
		if ok {
			return c, true
		}
	}
	return 0, false
}

// mismatchedConst finds the constant that rules out the variants: first a constant property that
// every variant declares and whose value matches none of them; otherwise one that all the
// variants matching the most constants declare, matching none of those. It returns the property,
// the distinct values the group declares for it and the group.
func mismatchedConst(fields map[string]json.RawMessage, consts [][]UnionConst) (string, []string, []int, bool) {
	all := make([]int, len(consts))
	best := -1
	var closest []int
	for i, cs := range consts {
		all[i] = i
		n := 0
		for _, c := range cs {
			if raw, ok := fields[c.Property]; ok && EquivalentJSON(raw, []byte(c.Value)) {
				n++
			}
		}
		switch {
		case n > best:
			best, closest = n, []int{i}
		case n == best:
			closest = append(closest, i)
		}
	}
	for _, group := range [][]int{all, closest} {
		if p, values, ok := mismatchIn(fields, consts, group); ok {
			return p, values, group, true
		}
	}
	return "", nil, nil, false
}

// mismatchIn returns a constant property every variant of group declares whose value matches
// none of them, with their distinct values for it.
func mismatchIn(fields map[string]json.RawMessage, consts [][]UnionConst, group []int) (string, []string, bool) {
	if len(group) == 0 {
		return "", nil, false
	}
	for _, c := range consts[group[0]] {
		var values []string
		declared, matched := true, false
		for _, i := range group {
			found := false
			for _, x := range consts[i] {
				if x.Property != c.Property {
					continue
				}
				found = true
				if !slices.Contains(values, x.Value) {
					values = append(values, x.Value)
				}
				if raw, ok := fields[x.Property]; ok && EquivalentJSON(raw, []byte(x.Value)) {
					matched = true
				}
			}
			declared = declared && found
		}
		if declared && !matched {
			return c.Property, values, true
		}
	}
	return "", nil, false
}

// InVariant attributes the decoding failures of a union's identified variant to it: every
// failure (all of a *MultiError) keeps its path and is wrapped in a *VariantError; the failed
// positions and the partially decoded value are kept.
func InVariant(variant string, err error) error {
	return attribute(variant, "", err, false)
}

// InLabeledVariant is InVariant with the variant's diagnostic label (emitter option diagnostics).
func InLabeledVariant(variant, label string, err error) error {
	return attribute(variant, label, err, false)
}

// InTaggedVariant is InVariant for the variant selected by a discriminator: messages are left
// unchanged (the discriminator names the variant).
func InTaggedVariant(variant string, err error) error {
	return attribute(variant, "", err, true)
}

// InLabeledTaggedVariant is InTaggedVariant with the variant's diagnostic label (by default its
// discriminator value; emitter option diagnostics).
func InLabeledTaggedVariant(variant, label string, err error) error {
	return attribute(variant, label, err, true)
}

func attribute(variant, label string, err error, quiet bool) error {
	switch e := err.(type) {
	case nil:
		return nil
	case *MultiError:
		out := make([]error, len(e.Errors))
		for i, x := range e.Errors {
			out[i] = attribute(variant, label, x, quiet)
		}
		return &MultiError{Errors: out, partialState: e.partialState}
	case *DecodeError:
		return &DecodeError{Path: e.Path, Err: &VariantError{Variant: variant, Label: label, Err: e.Err, at: e.Path, atTyped: typedPointer(e.Path, e.segs), quiet: quiet}, Value: e.Value, segs: e.segs, partialState: e.partialState}
	}
	return &DecodeError{Err: &VariantError{Variant: variant, Label: label, Err: err, quiet: quiet}}
}

func constsMatch(fields map[string]json.RawMessage, cs []UnionConst) bool {
	for _, c := range cs {
		raw, ok := fields[c.Property]
		if !ok || !EquivalentJSON(raw, []byte(c.Value)) {
			return false
		}
	}
	return true
}

// VariantError is the decoding failure of one variant of an undiscriminated union.
type VariantError struct {
	Variant string
	// Err is the variant's decoding error. In a UnionError, its *DecodeError path is relative to
	// the union value; when a single variant is reported, the enclosing *DecodeError has the path.
	Err error

	// Label is the variant's diagnostic label ("" when the generated code carries none).
	Label string

	at      string // path of the failure relative to the union value (Details)
	atTyped bool   // the segments of at are typed (diagnostics)
	quiet   bool   // the message is Err's (discriminated unions)
}

func (e *VariantError) Error() string {
	if e.quiet {
		return e.Err.Error()
	}
	return fmt.Sprintf("%v (union variant %s)", e.Err, e.Variant)
}

func (e *VariantError) Unwrap() error { return e.Err }

// UnionError reports that no variant of an undiscriminated union decodes a value. Variants holds
// the failures of the candidate variants (those consistent with the value's constant properties,
// or all variants tried when none is), in declaration order.
type UnionError struct {
	Kind     JSONKind // JSON kind of the value
	Variants []VariantError
	msg      string
	allowed  []string // constant values of the shared constant property (JSON), when it identifies none
	absent   bool     // the shared constant property is missing
}

// Bounds of UnionError messages: listed variants and length of each variant's message.
const (
	unionErrorVariants = 3
	unionErrorLength   = 200
)

func (e *UnionError) Error() string {
	if e.msg != "" {
		return e.msg
	}
	parts := make([]string, 0, unionErrorVariants)
	for i, v := range e.Variants {
		if i == unionErrorVariants {
			break
		}
		parts = append(parts, v.Variant+": "+truncate(fmt.Sprint(v.Err)))
	}
	s := "value matches no union variant (" + strings.Join(parts, "; ")
	if n := len(e.Variants) - unionErrorVariants; n > 0 {
		s += fmt.Sprintf("; and %d more", n)
	}
	return s + ")"
}

func truncate(s string) string {
	if len(s) <= unionErrorLength {
		return s
	}
	cut := unionErrorLength
	for cut > 0 && !utf8.RuneStart(s[cut]) {
		cut--
	}
	return s[:cut] + "…"
}

func joinLimited(values []string, sep string) string {
	if len(values) > 2*unionErrorVariants {
		return strings.Join(values[:2*unionErrorVariants], sep) + fmt.Sprintf("%s… (%d values)", sep, len(values))
	}
	return strings.Join(values, sep)
}

// EquivalentJSON compares complete JSON values, including nested objects and exact numbers.
func EquivalentJSON(a, b []byte) bool {
	if !json.Valid(a) || !json.Valid(b) {
		return false
	}
	if bytes.Equal(a, b) {
		return true
	}
	decode := func(data []byte) (any, error) {
		d := json.NewDecoder(bytes.NewReader(data))
		d.UseNumber()
		var v any
		err := d.Decode(&v)
		return v, err
	}
	x, err := decode(a)
	y, err2 := decode(b)
	return err == nil && err2 == nil && equalValues(x, y)
}

func equalValues(a, b any) bool {
	switch x := a.(type) {
	case map[string]any:
		y, ok := b.(map[string]any)
		if !ok || len(x) != len(y) {
			return false
		}
		for k, item := range x {
			v, found := y[k]
			if !found || !equalValues(item, v) {
				return false
			}
		}
	case []any:
		y, ok := b.([]any)
		if !ok || len(x) != len(y) {
			return false
		}
		for i := range x {
			if !equalValues(x[i], y[i]) {
				return false
			}
		}
	case json.Number:
		y, ok := b.(json.Number)
		if !ok || x == y {
			return ok
		}
		return SameNumberText(string(x), string(y))
	default:
		return a == b
	}
	return true
}

func containsKind(ks []JSONKind, k JSONKind) bool {
	for _, x := range ks {
		if x == k {
			return true
		}
	}
	return false
}

// ErrUnsetUnion is returned when encoding or validating a union value that holds no variant.
var ErrUnsetUnion = errors.New("union value has no variant set")

// ReadDiscriminator returns the string value of the discriminator property of a JSON object.
func ReadDiscriminator(data []byte, property string) (string, error) {
	return ReadDiscriminatorOf(data, property)
}

// ReadDiscriminatorOf is ReadDiscriminator recording the declared discriminator values in the
// problem of a missing or non-string discriminator, for readable diagnostics (generated code,
// emitter option diagnostics).
func ReadDiscriminatorOf(data []byte, property string, allowed ...string) (string, error) {
	tag, err := readDiscriminator(data, property)
	if err != nil && len(allowed) > 0 {
		values := make([]any, len(allowed))
		for i, a := range allowed {
			values[i] = a
		}
		err = withPrefixedDeclared(err, property, values)
	}
	return tag, err
}

// withPrefixedDeclared records declared values on the problem at /property of err.
func withPrefixedDeclared(err error, property string, values []any) error {
	de, ok := err.(*DecodeError)
	if !ok || de.Path != "/"+escapePointer(property) {
		return err
	}
	inner := *de
	inner.Path, inner.segs = "", nil
	return WithPath(property, WithDeclaredValues(&inner, values...))
}

func readDiscriminator(data []byte, property string) (string, error) {
	r, err := NewObjectReader(data)
	if err != nil {
		return "", err
	}
	raw, ok := r.fields[property]
	if !ok {
		return "", WithPath(property, problemf(ProblemRequired, "discriminator property is missing"))
	}
	s, err := StringCodec.Decode(raw)
	if err != nil {
		return "", WithPath(property, err)
	}
	return s, nil
}
