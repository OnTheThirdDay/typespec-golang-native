package tsgo

import (
	"encoding/json"
	"net/http"
	"slices"
	"strings"
)

// Structured diagnostics: presentation-ready problems of a failure, for client-facing error
// messages. A Report is built from an error returned by generated code (decoding, validation,
// request binding) after the fact. It reads the error tree with the same bounded traversal as
// Details and changes nothing about decoding, validation, union selection or HTTP status.

// Diagnostic is one problem of a report.
type Diagnostic struct {
	Kind ErrorKind `json:"kind"`
	// Location is "body", "path", "query", "header" or "cookie" ("" outside a request);
	// Parameter names the parameter.
	Location  string `json:"location,omitempty"`
	Parameter string `json:"parameter,omitempty"`
	// Path is the typed position of the problem relative to the body (or the parameter value),
	// and Pointer the same position as a JSON Pointer. Untyped: the segment types could not be
	// established (a DecodeError whose Path an application set); Path is then nil and Pointer
	// holds the position.
	Path    Path   `json:"path"`
	Pointer string `json:"pointer"`
	Untyped bool   `json:"untyped,omitempty"`
	// Key: the problem is the property name or record key that Path's last segment names (an
	// undeclared property), not its value.
	Key bool `json:"key,omitempty"`
	// Constraint is the violated constraint or decoding problem (see ErrorDetail.Constraint).
	Constraint string `json:"constraint,omitempty"`
	// Message is the readable English description, which reads after the path and never
	// includes the offending value ("must be at most 100").
	Message string `json:"message"`
	// Value is the offending value (for key problems the key) as the diagnostic source has it.
	Value SourceValue `json:"value"`
	// Variants are the union variants the value was identified as, outermost first;
	// Candidates the labels (or names) of the variants tried when none was identified.
	Variants   []VariantContext `json:"variants,omitempty"`
	Candidates []string         `json:"candidates,omitempty"`
	// Object names the object an undeclared property was found in and Fields lists its
	// declared properties (emitter option diagnostics).
	Object string   `json:"object,omitempty"`
	Fields []string `json:"fields,omitempty"`
	// Application: the problem was added by the application (Report.Add).
	Application bool `json:"application,omitempty"`
	// Detail is the structured problem as Details reports it (unchanged), with its error.
	Detail ErrorDetail `json:"-"`

	seq int // order in which the problem was found or added
}

// DiagnosticOptions configures a report.
type DiagnosticOptions struct {
	// Source is the original input the report describes. By default it is the request's source
	// (WithDiagnosticSource) or the JSON body the generated decoder received (emitter option
	// diagnostics); without one, values are SourceUnavailable.
	Source DiagnosticSource
	// ExposeValues includes the offending values in Value.Text; otherwise values that are present
	// are SourceRedacted. Redact can withhold individual values.
	ExposeValues bool
	Redact       func(d *Diagnostic) bool
	// MaxValueBytes bounds Value.Text (default MaxDetailValueBytes); MaxProblems bounds the
	// problems taken from the error (default MaxCollectedErrors).
	MaxValueBytes int
	MaxProblems   int
	// Root names the value at the start of a path in Format (default "body").
	Root string
}

// Scope selects problems by position: those at Path in Location (and Parameter), and with
// Subtree those below it. Segments compare by type and value (index 0 is not key "0", and
// items[1] does not contain items[10]). Application also selects application problems.
type Scope struct {
	Location  string
	Parameter string
	Path      Path
	Subtree   bool
	// Application: the scope also hides problems added by the application.
	Application bool
}

// Report is the diagnostic report of a failure.
type Report struct {
	err        error
	opts       DiagnosticOptions
	source     DiagnosticSource
	generated  []Diagnostic
	added      []Diagnostic
	suppressed []Scope
	// Incomplete: the error does not list every problem (a collection stopped at
	// MaxCollectedErrors, the traversal budget or MaxProblems was reached), so neither does the
	// report.
	Incomplete bool
	next       int
}

// Diagnose builds the report of an error returned by generated code. Its source is
// opts.Source, or the request body recorded in err (emitter option diagnostics).
func Diagnose(err error, opts DiagnosticOptions) *Report {
	return diagnose(nil, err, opts)
}

// DiagnoseRequest builds the report of a request's error (in a RequestErrorHandler): its
// source is opts.Source, the request's WithDiagnosticSource, or the body recorded in err; the
// values of failed query, header and cookie parameters are taken from the request.
func DiagnoseRequest(r *http.Request, err error, opts DiagnosticOptions) *Report {
	if opts.Source == nil && r != nil {
		if s, ok := DiagnosticSourceFrom(r.Context()); ok {
			opts.Source = s
		}
	}
	return diagnose(r, err, opts)
}

func diagnose(r *http.Request, err error, opts DiagnosticOptions) *Report {
	if opts.MaxValueBytes <= 0 {
		opts.MaxValueBytes = MaxDetailValueBytes
	}
	if opts.MaxProblems <= 0 {
		opts.MaxProblems = MaxCollectedErrors
	}
	rep := &Report{err: err, opts: opts, source: opts.Source}
	var w errorWalk
	var decls []declaration
	w.run(err, treeVisitor{problem: func(p treeProblem) bool {
		if len(rep.generated) == opts.MaxProblems {
			rep.Incomplete = true
			return false
		}
		if p.truncated {
			rep.Incomplete = true // a collection stopped collecting
		}
		d, decl := diagnosticOf(p)
		d.seq = rep.next
		rep.next++
		rep.generated = append(rep.generated, d)
		decls = append(decls, decl)
		return true
	}})
	if w.limited {
		rep.Incomplete = true
	}
	if rep.source == nil && w.sourced {
		rep.source = JSONSource(w.source)
	}
	rep.resolve(r, rep.generated)
	for i := range rep.generated {
		rep.generated[i].Message = readable(&rep.generated[i], decls[i])
	}
	return rep
}

// Err returns the error the report describes.
func (rep *Report) Err() error { return rep.err }

// Generated returns every problem found in the error, in source order (see Problems), without
// suppression or deduplication.
func (rep *Report) Generated() []Diagnostic {
	out := slices.Clone(rep.generated)
	sortDiagnostics(out)
	return out
}

// Add adds an application-defined problem (Application is set). Its Kind defaults to
// ErrorValidation and its Location to the body; when its Value is SourceUnavailable it is
// looked up in the report's source (the key when Key is set). It hides the generated problems
// that the replace scopes select (Suppress).
func (rep *Report) Add(d Diagnostic, replace ...Scope) {
	d.Application = true
	if d.Kind == "" {
		d.Kind = ErrorValidation
	}
	if d.Pointer == "" && d.Path != nil {
		d.Pointer = pointerOf(d.Path)
	}
	d.seq = rep.next
	rep.next++
	ds := []Diagnostic{d}
	if d.Value.State == SourceUnavailable {
		rep.resolve(nil, ds)
	} else {
		rep.expose(&ds[0])
	}
	rep.added = append(rep.added, ds[0])
	rep.suppressed = append(rep.suppressed, replace...)
}

// Suppress hides the problems that the scopes select from Problems. It is a presentation
// choice: the error, its HTTP status and Generated are unchanged.
func (rep *Report) Suppress(scopes ...Scope) {
	rep.suppressed = append(rep.suppressed, scopes...)
}

// Problems returns the problems to present: generated and application problems, without the
// suppressed ones and with identical problems once, in source order. Body problems follow the
// source (keys before their values, containers before their contents, a missing property at
// the end of its object; equal positions in the order found); problems of other locations and
// problems without a source position follow in the order found, by location.
func (rep *Report) Problems() []Diagnostic {
	var out []Diagnostic
	seen := map[string]bool{}
	for _, list := range [][]Diagnostic{rep.generated, rep.added} {
		for _, d := range list {
			if rep.hidden(d) {
				continue
			}
			k := dedupKey(d)
			if seen[k] {
				continue
			}
			seen[k] = true
			out = append(out, d)
		}
	}
	sortDiagnostics(out)
	return out
}

func (rep *Report) hidden(d Diagnostic) bool {
	for _, s := range rep.suppressed {
		if d.Application && !s.Application {
			continue
		}
		if s.selects(d) {
			return true
		}
	}
	return false
}

func (s Scope) selects(d Diagnostic) bool {
	if !sameLocation(s.Location, d.Location) || s.Parameter != d.Parameter || d.Untyped {
		return false
	}
	if len(d.Path) < len(s.Path) || !s.Subtree && len(d.Path) != len(s.Path) {
		return false
	}
	for i, seg := range s.Path {
		if !sameSegment(seg, d.Path[i]) {
			return false
		}
	}
	return true
}

// documentLocation reports whether a location is the decoded JSON document: the body, or no
// location outside a request.
func documentLocation(loc string) bool { return loc == "" || loc == "body" }

func sameLocation(a, b string) bool {
	return a == b || documentLocation(a) && documentLocation(b)
}

func sameSegment(a, b any) bool {
	switch x := a.(type) {
	case int:
		y, ok := b.(int)
		return ok && x == y
	case string:
		y, ok := b.(string)
		return ok && x == y
	}
	return false
}

func dedupKey(d Diagnostic) string {
	b, _ := json.Marshal(struct {
		K          ErrorKind
		L, P       string
		Path       Path
		Ptr        string
		Key, App   bool
		Variants   []VariantContext
		Constraint string
		Message    string
	}{d.Kind, locationKey(d), d.Parameter, d.Path, d.Pointer, d.Key, d.Application, d.Variants, d.Constraint, d.Message})
	return string(b)
}

// locationKey groups problems by location; the document is the body, or no location.
func locationKey(d Diagnostic) string {
	if documentLocation(d.Location) && d.Parameter == "" {
		return "body"
	}
	return d.Location + "\x00" + d.Parameter
}

// sortDiagnostics orders problems: by location in order of appearance, then by source
// position (positionless last), then in the order found.
func sortDiagnostics(ds []Diagnostic) {
	rank := map[string]int{}
	for _, d := range ds {
		k := locationKey(d)
		if r, ok := rank[k]; !ok || d.seq < r {
			rank[k] = d.seq
		}
	}
	slices.SortStableFunc(ds, func(a, b Diagnostic) int {
		ra, rb := rank[locationKey(a)], rank[locationKey(b)]
		if ra != rb {
			return ra - rb
		}
		pa, pb := a.Value.Positioned, b.Value.Positioned
		switch {
		case pa && pb && a.Value.Offset != b.Value.Offset:
			return a.Value.Offset - b.Value.Offset
		case pa && !pb:
			return -1
		case !pa && pb:
			return 1
		}
		return a.seq - b.seq
	})
}

// resolve looks up the values of diagnostics in the source (body problems) or the request
// (parameters), then applies the exposure policy.
func (rep *Report) resolve(r *http.Request, ds []Diagnostic) {
	var reqs []SourceRequest
	var idx []int
	for i := range ds {
		d := &ds[i]
		switch {
		case documentLocation(d.Location) && d.Parameter == "" && !d.Untyped && rep.source != nil:
			reqs = append(reqs, SourceRequest{Path: d.Path, Key: d.Key, MaxBytes: rep.opts.MaxValueBytes})
			idx = append(idx, i)
		case r != nil && len(d.Path) == 0 && d.Parameter != "":
			switch text, state := parameterText(r, d.Location, d.Parameter); state {
			case SourcePresent:
				d.Value = boundedSource(SourcePresent, []byte(jsonText(text)), 0, rep.opts.MaxValueBytes)
				d.Value.Positioned, d.Value.Offset = false, 0
			case SourceMissing:
				d.Value = SourceValue{State: SourceMissing}
			}
		}
	}
	if len(reqs) > 0 {
		var values []SourceValue
		if js, ok := rep.source.(*jsonSource); ok {
			values = js.lookupAll(reqs)
		} else {
			for _, q := range reqs {
				values = append(values, rep.source.Lookup(q))
			}
		}
		for j, i := range idx {
			ds[i].Value = values[j]
		}
	}
	for i := range ds {
		rep.expose(&ds[i])
	}
}

// expose withholds values that the options do not expose.
func (rep *Report) expose(d *Diagnostic) {
	if d.Value.State != SourcePresent && d.Value.State != SourceNull {
		d.Value.Text, d.Value.Truncated = "", false
		return
	}
	if !rep.opts.ExposeValues || rep.opts.Redact != nil && rep.opts.Redact(d) {
		d.Value.State, d.Value.Text, d.Value.Truncated = SourceRedacted, "", false
	}
}

// parameterText returns the raw text of a query, header or cookie parameter: SourcePresent
// with one value, SourceMissing without one, SourceUnavailable otherwise (repeated values,
// other locations).
func parameterText(r *http.Request, location, name string) (string, SourceState) {
	var vs []string
	switch location {
	case "query":
		vs = r.URL.Query()[name]
	case "header":
		vs = r.Header.Values(name)
	case "cookie":
		c, err := r.Cookie(name)
		if err != nil {
			return "", SourceMissing
		}
		return c.Value, SourcePresent
	default:
		return "", SourceUnavailable
	}
	switch len(vs) {
	case 0:
		return "", SourceMissing
	case 1:
		return vs[0], SourcePresent
	}
	return "", SourceUnavailable
}

// Format formats a problem as one line: `<path> (<variant>): <message>, got <value>`. The
// variant is the label of the innermost identified union variant that has one; it is omitted
// without one. ", got …" is omitted when the value is missing, unavailable or withheld.
// Parameters are named `<location>.<name>` (`query.limit`, `header["x-tag"]`), and their
// positions continue from there (`query.ids[1]`).
func (d Diagnostic) Format(opts DiagnosticOptions) string {
	var b strings.Builder
	b.WriteString(d.FormatPath(opts))
	for i := len(d.Variants) - 1; i >= 0; i-- {
		if l := d.Variants[i].Label; l != "" {
			b.WriteString(" (" + l + ")")
			break
		}
	}
	b.WriteString(": ")
	b.WriteString(d.Message)
	if (d.Value.State == SourcePresent || d.Value.State == SourceNull) && d.Value.Text != "" {
		b.WriteString(", got ")
		b.WriteString(d.Value.Text)
	}
	return b.String()
}

// FormatPath formats the problem's position (see FormatPath).
func (d Diagnostic) FormatPath(opts DiagnosticOptions) string {
	root := opts.Root
	if root == "" {
		root = "body"
	}
	keep := false
	if d.Parameter != "" {
		root, keep = formatPath(d.Location, Path{d.Parameter}, d.Location != ""), true
	} else if !documentLocation(d.Location) {
		root, keep = d.Location, true
	}
	if d.Untyped {
		return root + d.Pointer
	}
	return formatPath(root, d.Path, keep)
}

// pointerOf returns the JSON Pointer of a typed path.
func pointerOf(p Path) string {
	var b strings.Builder
	for _, s := range p {
		b.WriteByte('/')
		switch x := s.(type) {
		case string:
			b.WriteString(escapePointer(x))
		default:
			b.WriteString(strings.TrimSpace(formatValue(x)))
		}
	}
	return b.String()
}

// diagnosticOf describes one problem of the tree, with what its message can rely on.
func diagnosticOf(p treeProblem) (Diagnostic, declaration) {
	det := problemDetail(p)
	d := Diagnostic{Kind: det.Kind, Location: det.Location, Parameter: det.Parameter, Constraint: det.Constraint, Detail: det}
	var decl declaration
	segs, typed := p.segments()
	variants := slices.Clone(p.variants)
	if v := p.validation; v != nil {
		variants = append(variants, v.Variants...)
		// A request's validation positions start with the location segment ("body", "query:x").
		if p.location == nil && det.Location != "" && typed && len(segs) > 0 {
			segs = segs[1:]
			variants = stripLocation(variants)
		}
	}
	if typed {
		d.Path = Path(slices.Clone(segs))
		d.Pointer = pointerOf(d.Path)
	} else {
		d.Untyped = true
		d.Pointer = p.position()
		if p.validation != nil && det.Location != "" && p.location == nil {
			if _, rest, ok := strings.Cut(strings.TrimPrefix(d.Pointer, "/"), "/"); ok {
				d.Pointer = "/" + rest
			} else {
				d.Pointer = ""
			}
		}
	}
	d.Variants = variants
	if p.validation == nil && det.Kind != ErrorTraversalLimit && d.Location == "" && p.request != nil {
		d.Location = "body"
	}
	switch ProblemKind(det.Constraint) {
	case ProblemUnknownProperty, ProblemNever, ProblemDuplicateProperty:
		if p.validation == nil {
			d.Key = true
		}
	}
	// Declared value: the problem's own, then the described field's.
	if prob, ok := p.leaf.(*DecodeProblem); ok && prob.Declared != nil {
		decl.types, decl.values = prob.Declared.Types, prob.Declared.Values
	}
	if ue, ok := p.leaf.(*UnionError); ok {
		decl.absent = ue.absent
		for _, v := range ue.Variants {
			if v.Label != "" {
				d.Candidates = append(d.Candidates, v.Label)
			} else {
				d.Candidates = append(d.Candidates, v.Variant)
			}
		}
	}
	if typed && len(segs) > 0 {
		parent := segs[:len(segs)-1]
		if obj := objectAt(p.objects, parent); obj != nil {
			if name, ok := segs[len(segs)-1].(string); ok {
				if f := obj.field(name); f != nil {
					decl.field = f
					if len(f.Types) > 0 {
						decl.types = f.Types
					}
					if len(f.Values) > 0 {
						decl.values = f.Values
					}
				}
			}
			for _, f := range obj.Fields {
				decl.fields = append(decl.fields, f.Name)
			}
			d.Object = obj.Name
		}
		if d.Key {
			// The object is named by the variant it was identified as, as the request body, or
			// by its declaration.
			label := ""
			for i := len(variants) - 1; i >= 0; i-- {
				if variants[i].Label != "" && samePath(variants[i].Path, parent) {
					label = variants[i].Label
					break
				}
			}
			switch {
			case label != "":
				d.Object = label
			case len(parent) == 0 && d.Location == "body" && d.Parameter == "":
				d.Object = "the request"
			}
			if d.Object == "" {
				d.Object = "the object"
			}
		}
	}
	if d.Key {
		decl.object = d.Object
		d.Fields = decl.fields
	} else {
		d.Object = ""
	}
	return d, decl
}

// stripLocation drops the location segment from the variant positions of request validation.
func stripLocation(vs []VariantContext) []VariantContext {
	out := make([]VariantContext, len(vs))
	for i, v := range vs {
		if len(v.Path) > 0 {
			v.Path = v.Path[1:]
		}
		out[i] = v
	}
	return out
}

func objectAt(objects []objectRef, at []any) *ObjectInfo {
	for i := len(objects) - 1; i >= 0; i-- {
		o := objects[i]
		if typedPointer(o.pointer, o.segs) && samePath(o.segs, at) {
			return o.info
		}
	}
	return nil
}

func samePath(a, b []any) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if !sameSegment(a[i], b[i]) {
			return false
		}
	}
	return true
}

// DiagnosticRequestErrorHandler writes the RFC 9457 problem document of DefaultRequestErrorHandler,
// with the same status, and adds the request's diagnostics (DiagnoseRequest, WriteProblem).
// Values are included only with opts.ExposeValues.
func DiagnosticRequestErrorHandler(opts DiagnosticOptions) func(http.ResponseWriter, *http.Request, error) {
	return func(w http.ResponseWriter, r *http.Request, err error) {
		DiagnoseRequest(r, err, opts).WriteProblem(w)
	}
}

// WriteProblem writes the problem document of DefaultRequestErrorHandler for the report's error,
// with the same status, and adds the presented problems (Problems, application problems
// included) as "diagnostics", each with its formatted "text" line, and "incomplete" when the
// report is incomplete.
func (rep *Report) WriteProblem(w http.ResponseWriter) {
	problems := rep.Problems()
	views := make([]DiagnosticText, len(problems))
	for i, d := range problems {
		views[i] = DiagnosticText{Text: d.Format(rep.opts), Diagnostic: d}
	}
	writeRequestProblemWith(w, rep.err, func(p *Problem) {
		p.Diagnostics = views
		p.Incomplete = rep.Incomplete
	})
}

// DiagnosticText is a diagnostic with its formatted line (DiagnosticRequestErrorHandler).
type DiagnosticText struct {
	Text string `json:"text"`
	Diagnostic
}
