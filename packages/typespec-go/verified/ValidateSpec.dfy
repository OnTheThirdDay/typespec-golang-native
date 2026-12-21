// What validating a whole value means: which checks apply to which parts of it, and at which
// paths their violations are reported. Also the model of the statements generated in
// ValidateWith methods.
//
// Trusted: this is the specification of Validate.dfy.
module ValidateSpec {
  import Spec
  import GoModel

  // ------------------------------------------------------------------ types

  // A position in a JSON value: a property name or an array index.
  datatype Step = Key(name: string) | Index(i: nat)
  type Path = seq<Step>

  // What there is to validate in the values of a type.
  datatype Shape =
    | Unchecked                        // nothing, at any depth
    | Checked(site: nat, rest: Shape)  // the checks of a site, then rest, on the same value
    | Named(decl: nat)                 // a declared type
    | Items(elem: Shape)               // T[]
    | Entries(elem: Shape)             // Record<T>
    | OrNull(inner: Shape)             // T | null

  datatype Member = Member(step: Step, optional: bool, shape: Shape)

  // A union variant. sites are checks of the union value itself when it holds the variant.
  datatype Variant = Variant(shape: Shape, sites: seq<nat>)

  datatype Body =
    // A scalar, an enum or an array model.
    | Alias(shape: Shape)
    // A model (or a tuple): its members, the names no additional property can have, and the
    // type of its additional properties.
    | Object(members: seq<Member>, reserved: seq<string>, additional: Spec.Option<Shape>)
    // A union; its variants are validated at the path inner below the union (an envelope).
    | Union(variants: seq<Variant>, inner: Path)

  // after: the application's check of the value, which runs last (validation hooks).
  datatype Decl = Decl(body: Body, after: seq<nat>)

  // ------------------------------------------------------------------ values

  // A Go value, as validation sees it.
  datatype Val =
    | Atom(id: int)
    | Absent                                                  // an unset optional property, null
    | Present(v: Val)                                         // a set optional or nullable value
    | Array(items: seq<Val>)
    | Dict(entries: seq<(string, Val)>)                       // in iteration order
    | Struct(fields: seq<Val>, extra: seq<(string, Val)>)     // members in order
    | Case(k: nat, held: Val)                                 // a union: 0 is unset
    | Of(d: Val)                                              // a value of a declared type

  // What is wrong at a path.
  datatype What =
    | Violated(report: Spec.Report) // a declared constraint
    | Collision                     // an additional property named like a declared one
    | Unset                         // a union without a variant
    | Other(name: string)           // anything else a check reports

  datatype Finding = Finding(path: Path, what: What)

  // What the checks of a site report for a value, at paths below the value.
  type Checks = (nat, Val) -> seq<Finding>

  function Found(path: Path, fs: seq<Finding>): seq<Finding> {
    seq(|fs|, i requires 0 <= i < |fs| => Finding(path + fs[i].path, fs[i].what))
  }

  function Sites(sites: seq<nat>, chk: Checks, v: Val, path: Path): seq<Finding> {
    if |sites| == 0 then [] else Found(path, chk(sites[0], v)) + Sites(sites[1..], chk, v, path)
  }

  // ------------------------------------------------------------------ the checks of a site

  // A place where a value is checked: the constraints declared on it, or a check whose meaning
  // is left open (a literal or enum value, a finite number, a URL, the discriminator of a union
  // value, the application's check).
  datatype Site =
    | Constraints(t: GoModel.GoType, c: Spec.Constraints)
    | Open

  ghost function Here(rs: seq<Spec.Report>): seq<Finding> {
    seq(|rs|, i requires 0 <= i < |rs| => Finding([], Violated(rs[i])))
  }

  // What each site must report. json gives the JSON value checked at a site; open is the
  // meaning of the open checks.
  ghost function Declared(sites: seq<Site>, json: (nat, Val) -> Spec.Value, m: Spec.Matcher, open: Checks): Checks {
    (n: nat, v: Val) =>
      if n < |sites| && sites[n].Constraints? && Spec.WellFormed(sites[n].c)
      then Here(Spec.SpecReports(GoModel.PrecisionOf(sites[n].t), sites[n].c, json(n, v), m))
      else open(n, v)
  }

  // The JSON value of the Go value at each site with constraints (view): what json.Marshal
  // writes for it.
  ghost function JsonView(sites: seq<Site>, view: (nat, Val) -> GoModel.GoValue): (nat, Val) -> Spec.Value {
    (n: nat, v: Val) => if n < |sites| && sites[n].Constraints? then GoModel.JsonOf(view(n, v)) else Spec.VNumber(0.0)
  }

  // ------------------------------------------------------------------ the specification

  // Every violation in a value of a shape, at its path: parents before children, children in
  // order.
  function Findings(ds: seq<Decl>, chk: Checks, s: Shape, v: Val, path: Path): seq<Finding>
    decreases v, 1, s
  {
    match s
    case Unchecked => []
    case Checked(site, rest) => Found(path, chk(site, v)) + Findings(ds, chk, rest, v, path)
    case Named(d) => if d < |ds| && v.Of? then DeclFindings(ds, chk, ds[d], v.d, path) else []
    case Items(e) => if v.Array? then ItemFindings(ds, chk, e, v.items, 0, path) else []
    case Entries(e) => if v.Dict? then EntryFindings(ds, chk, e, [], v.entries, path) else []
    case OrNull(i) => if v.Present? then Findings(ds, chk, i, v.v, path) else []
  }

  function ItemFindings(ds: seq<Decl>, chk: Checks, e: Shape, items: seq<Val>, from: nat, path: Path): seq<Finding>
    decreases items, 2, e
  {
    if |items| == 0 then []
    else Findings(ds, chk, e, items[0], path + [Index(from)]) + ItemFindings(ds, chk, e, items[1..], from + 1, path)
  }

  // Properties named like a declared one collide with it.
  function EntryFindings(ds: seq<Decl>, chk: Checks, e: Shape, reserved: seq<string>, entries: seq<(string, Val)>, path: Path): seq<Finding>
    decreases entries, 2, e
  {
    if |entries| == 0 then []
    else
      var (k, x) := entries[0];
      assert x < entries[0];
      (if k in reserved then [Finding(path + [Key(k)], Collision)] else [])
      + Findings(ds, chk, e, x, path + [Key(k)])
      + EntryFindings(ds, chk, e, reserved, entries[1..], path)
  }

  function MemberFindings(ds: seq<Decl>, chk: Checks, ms: seq<Member>, fields: seq<Val>, path: Path): seq<Finding>
    decreases fields, 2
  {
    if |ms| == 0 || |fields| == 0 then []
    else
      var x := fields[0];
      (if !ms[0].optional then Findings(ds, chk, ms[0].shape, x, path + [ms[0].step])
       else if x.Present? then (assert x.v < x; Findings(ds, chk, ms[0].shape, x.v, path + [ms[0].step]))
       else [])
      + MemberFindings(ds, chk, ms[1..], fields[1..], path)
  }

  function DeclFindings(ds: seq<Decl>, chk: Checks, d: Decl, v: Val, path: Path): seq<Finding>
    decreases v, 3
  {
    (match d.body
     case Alias(s) => Findings(ds, chk, s, v, path)
     case Object(ms, reserved, additional) =>
       if !v.Struct? then []
       else
         MemberFindings(ds, chk, ms, v.fields, path)
         + (if additional.Some? then EntryFindings(ds, chk, additional.value, reserved, v.extra, path) else [])
     case Union(vs, inner) =>
       if !v.Case? then []
       else if v.k == 0 then [Finding(path, Unset)]
       else if v.k <= |vs| then Findings(ds, chk, vs[v.k - 1].shape, v.held, path + inner) + Sites(vs[v.k - 1].sites, chk, v, path)
       else [])
    + Sites(d.after, chk, v, path)
  }

  // ------------------------------------------------------------------ generated statements

  // Each statement works on a current value and a current path. The emitter prints them with Go
  // variables that are distinct for every enclosing loop.
  datatype Stmt =
    | Check(site: nat)            // the checks of the site
    | Call(decl: nat)             // x.ValidateWith(v)
    | ForItems(body: seq<Stmt>)   // for i, e := range x { body with v.At(i) }
    | ForEntries(body: seq<Stmt>) // for k, e := range x { body with v.At(k) }
    | IfSet(body: seq<Stmt>)      // if x, ok := x.Get(); ok { body }

  // Field i of a struct: body on it, or, when guarded, inside "if field != nil".
  datatype FieldStmt = FieldStmt(i: nat, step: Step, guarded: bool, body: seq<Stmt>)

  // The body of a ValidateWith method.
  datatype Method =
    | MAlias(body: seq<Stmt>, after: seq<nat>)
    // extra: for k, e := range AdditionalProperties { if k is reserved: report; body }
    | MObject(fields: seq<FieldStmt>, reserved: seq<string>, extra: Spec.Option<seq<Stmt>>, after: seq<nat>)
    // switch on the variant; bodies[i] runs for variant i + 1; variant 0 is reported as unset
    | MUnion(bodies: seq<seq<Stmt>>, sites: seq<seq<nat>>, inner: Path, after: seq<nat>)

  function Run(ms: seq<Method>, chk: Checks, b: seq<Stmt>, v: Val, path: Path): seq<Finding>
    decreases v, 1, b
  {
    if |b| == 0 then []
    else
      (match b[0]
       case Check(site) => Found(path, chk(site, v))
       case Call(d) => if d < |ms| && v.Of? then RunMethod(ms, chk, ms[d], v.d, path) else []
       case ForItems(body) => if v.Array? then RunItems(ms, chk, body, v.items, 0, path) else []
       case ForEntries(body) => if v.Dict? then RunEntries(ms, chk, body, [], v.entries, path) else []
       case IfSet(body) => if v.Present? then Run(ms, chk, body, v.v, path) else [])
      + Run(ms, chk, b[1..], v, path)
  }

  function RunItems(ms: seq<Method>, chk: Checks, b: seq<Stmt>, items: seq<Val>, from: nat, path: Path): seq<Finding>
    decreases items, 2, b
  {
    if |items| == 0 then []
    else Run(ms, chk, b, items[0], path + [Index(from)]) + RunItems(ms, chk, b, items[1..], from + 1, path)
  }

  function RunEntries(ms: seq<Method>, chk: Checks, b: seq<Stmt>, reserved: seq<string>, entries: seq<(string, Val)>, path: Path): seq<Finding>
    decreases entries, 2, b
  {
    if |entries| == 0 then []
    else
      var (k, x) := entries[0];
      assert x < entries[0];
      (if k in reserved then [Finding(path + [Key(k)], Collision)] else [])
      + Run(ms, chk, b, x, path + [Key(k)])
      + RunEntries(ms, chk, b, reserved, entries[1..], path)
  }

  function RunFields(ms: seq<Method>, chk: Checks, fs: seq<FieldStmt>, fields: seq<Val>, path: Path): seq<Finding>
    decreases fields, 2, |fs|
  {
    if |fs| == 0 then []
    else
      var f := fs[0];
      (if f.i >= |fields| then []
       else if !f.guarded then Run(ms, chk, f.body, fields[f.i], path + [f.step])
       else if fields[f.i].Present? then (assert fields[f.i].v < fields[f.i]; Run(ms, chk, f.body, fields[f.i].v, path + [f.step]))
       else [])
      + RunFields(ms, chk, fs[1..], fields, path)
  }

  function RunMethod(ms: seq<Method>, chk: Checks, m: Method, v: Val, path: Path): seq<Finding>
    decreases v, 3
  {
    (match m
     case MAlias(b, _) => Run(ms, chk, b, v, path)
     case MObject(fs, reserved, extra, _) =>
       if !v.Struct? then []
       else
         RunFields(ms, chk, fs, v.fields, path)
         + (if extra.Some? then RunEntries(ms, chk, extra.value, reserved, v.extra, path) else [])
     case MUnion(bodies, sites, inner, _) =>
       if !v.Case? then []
       else if v.k == 0 then [Finding(path, Unset)]
       else if v.k <= |bodies| && v.k <= |sites| then Run(ms, chk, bodies[v.k - 1], v.held, path + inner) + Sites(sites[v.k - 1], chk, v, path)
       else [])
    + Sites(m.after, chk, v, path)
  }
}
