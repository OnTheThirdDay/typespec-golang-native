package tsgo

import "slices"

// Diagnostic metadata carried by the error tree. Decoding and validation record where a problem
// is (typed paths), which union variant and object it belongs to, and what the declared value
// is; Diagnose (report.go) turns that into presentation-ready Diagnostics. None of it affects
// decoding, validation, union selection or HTTP status classification.

// Path is a typed location within a value: an int element is an array or tuple index, a string
// element an object property name or record key. The object key "0" and the index 0 are
// different segments. It encodes as a JSON array (["items", 0, "quantity"]).
type Path []any

// VariantContext is a union variant that a value was identified as: the union's position, the
// variant's Go name and its diagnostic label (the discriminator value, a declared label, or ""
// when the generated code carries no label; see the emitter option diagnostics).
type VariantContext struct {
	Path    Path   `json:"path"`
	Variant string `json:"variant"`
	Label   string `json:"label,omitempty"`
}

// ObjectInfo describes a generated model for diagnostics (emitter option diagnostics): its
// name and its declared properties in declaration order, as the model is decoded (encoded
// names, visibility projection).
type ObjectInfo struct {
	Name   string
	Fields []FieldInfo
}

// FieldInfo describes a declared property for diagnostics.
type FieldInfo struct {
	Name string // wire name
	// Types are the declared JSON types of the property ("integer" for integer types, "null"
	// when it is nullable) and Values its literal or enum values when the type is a set of values.
	Types  []string
	Values []any
	// Minimum and Maximum are the property's effective value bounds as exact decimal text ("" when
	// there is none), exclusive when the flag is set.
	Minimum, Maximum                   string
	ExclusiveMinimum, ExclusiveMaximum bool
}

// field returns the description of a property, if any.
func (o *ObjectInfo) field(name string) *FieldInfo {
	if o == nil {
		return nil
	}
	for i := range o.Fields {
		if o.Fields[i].Name == name {
			return &o.Fields[i]
		}
	}
	return nil
}

// Declared describes the declared value at the position of a decoding problem, for readable
// diagnostics: its JSON types ("integer" for integer types even when the JSON token is a number,
// "null" when the value is nullable) and, when the declared type is a set of values, those
// values. It describes what the client must send.
type Declared struct {
	Types  []string
	Values []any
}

// declare returns err with the declared value of a problem at err's own position updated by f
// (a *DecodeError at "" whose cause is a *DecodeProblem; other errors are returned unchanged).
func declare(err error, f func(*Declared)) error {
	de, ok := err.(*DecodeError)
	if !ok || de.Path != "" {
		return err
	}
	p, ok := de.Err.(*DecodeProblem)
	if !ok {
		return err
	}
	cp := *p
	d := Declared{}
	if p.Declared != nil {
		d = Declared{Types: append([]string(nil), p.Declared.Types...), Values: append([]any(nil), p.Declared.Values...)}
	}
	f(&d)
	cp.Declared = &d
	c := *de
	c.Err = &cp
	return &c
}

// declaredTypes sets the declared types of a type problem when none are known yet.
func declaredTypes(err error, types ...string) error {
	return declare(err, func(d *Declared) {
		if len(d.Types) == 0 {
			d.Types = types
		}
	})
}

// declareNullable adds null to the declared value of a problem at err's position (the inner
// value of a nullable type failed): its JSON types, or its values when it is a set of values.
func declareNullable(err error) error {
	de, ok := err.(*DecodeError)
	if !ok || de.Path != "" {
		return err
	}
	p, ok := de.Err.(*DecodeProblem)
	if !ok {
		return err
	}
	return declare(err, func(d *Declared) {
		if len(d.Values) > 0 && !slices.Contains(d.Values, any(nil)) {
			d.Values = append(d.Values, nil)
		}
		if len(d.Types) == 0 && p.Kind == ProblemType && jsonTypeName(p.Expected) {
			d.Types = []string{p.Expected}
		}
		if len(d.Types) > 0 && !slices.Contains(d.Types, "null") {
			d.Types = append(d.Types, "null")
		}
	})
}

// jsonTypeName reports whether t names a JSON type (or "integer").
func jsonTypeName(t string) bool {
	switch t {
	case "string", "number", "integer", "boolean", "array", "object", "null":
		return true
	}
	return false
}

// WithDeclaredValues records the declared values (an enum's members) of a decoding problem at
// err's position, for readable diagnostics (generated code, emitter option diagnostics).
func WithDeclaredValues(err error, values ...any) error {
	return declare(err, func(d *Declared) {
		if len(d.Values) == 0 {
			d.Values = values
		}
	})
}
