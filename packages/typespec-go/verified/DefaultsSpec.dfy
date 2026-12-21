// What applying defaults to a value means, and what the generated ApplyDefaults methods do.
//
// Trusted: this is the specification of Defaults.dfy, and a model of the generated Go. Values
// are those of ValidateSpec (Absent: an unset optional property, or null).
module DefaultsSpec {
  import Spec
  import V = ValidateSpec

  type Option<T> = Spec.Option<T>
  type Val = V.Val

  // ------------------------------------------------------------------ types

  datatype Shape =
    | Plain                 // no declared type inside
    | Named(decl: nat)
    | Items(elem: Shape)    // T[]
    | Entries(elem: Shape)  // Record<T>
    | OrNull(inner: Shape)  // T | null

  // default: the number of the property's default value.
  datatype Field = Field(optional: bool, default: Option<nat>, shape: Shape)

  datatype Body =
    | Alias(shape: Shape)
    | Object(fields: seq<Field>, additional: Option<Shape>)
    | Union(variants: seq<Shape>)

  // The Go value each default decodes to.
  type Decoded = nat -> Val

  // The values a default can decode to, read off its JSON. Only a union leaves a choice: which
  // of its variants reads the value.
  datatype Pattern =
    | PAtom
    | PAbsent
    | PPresent(p: Pattern)
    | PArray(items: seq<Pattern>)
    | PDict(entries: seq<Pattern>)
    | PStruct(fields: seq<Pattern>, extra: seq<Pattern>)
    | PCase(options: seq<(nat, Pattern)>)  // a union that holds one of these variants
    | POf(p: Pattern)

  ghost predicate Matches(v: Val, p: Pattern)
    decreases v
  {
    match v
    case Atom(_) => p.PAtom?
    case Absent => p.PAbsent?
    case Present(x) => p.PPresent? && Matches(x, p.p)
    case Array(xs) => p.PArray? && |p.items| == |xs| && forall i | 0 <= i < |xs| :: Matches(xs[i], p.items[i])
    case Dict(es) => p.PDict? && |p.entries| == |es| && forall i | 0 <= i < |es| :: assert es[i].1 < es[i]; Matches(es[i].1, p.entries[i])
    case Struct(fs, es) =>
      p.PStruct? && |p.fields| == |fs| && |p.extra| == |es|
      && (forall i | 0 <= i < |fs| :: Matches(fs[i], p.fields[i]))
      && (forall i | 0 <= i < |es| :: assert es[i].1 < es[i]; Matches(es[i].1, p.extra[i]))
    case Case(k, held) => p.PCase? && exists i | 0 <= i < |p.options| :: p.options[i].0 == k && Matches(held, p.options[i].1)
    case Of(x) => p.POf? && Matches(x, p.p)
  }

  // ------------------------------------------------------------------ the specification

  // r is v with its absent properties set to their defaults, at every depth, also inside the
  // defaults. Everything that is set, null included, stays.
  ghost predicate Filled(ds: seq<Body>, dec: Decoded, s: Shape, v: Val, r: Val)
    decreases r, 1, s
  {
    match s
    case Plain => r == v
    case Named(d) => if d < |ds| && v.Of? then r.Of? && FilledDecl(ds, dec, ds[d], v.d, r.d) else r == v
    case Items(e) =>
      if !v.Array? then r == v
      else r.Array? && |r.items| == |v.items| && forall i | 0 <= i < |r.items| :: Filled(ds, dec, e, v.items[i], r.items[i])
    case Entries(e) =>
      if !v.Dict? then r == v else r.Dict? && FilledEntries(ds, dec, e, v.entries, r.entries)
    case OrNull(i) => if v.Present? then r.Present? && Filled(ds, dec, i, v.v, r.v) else r == v
  }

  ghost predicate FilledEntries(ds: seq<Body>, dec: Decoded, e: Shape, v: seq<(string, Val)>, r: seq<(string, Val)>)
    decreases r, 0
  {
    |r| == |v| && forall i | 0 <= i < |r| ::
      r[i].0 == v[i].0 && (assert r[i].1 < r[i]; Filled(ds, dec, e, v[i].1, r[i].1))
  }

  ghost predicate FilledDecl(ds: seq<Body>, dec: Decoded, b: Body, v: Val, r: Val)
    decreases r, 2
  {
    match b
    case Alias(s) => Filled(ds, dec, s, v, r)
    case Object(fs, additional) =>
      if !v.Struct? then r == v
      else
        r.Struct? && |r.fields| == |v.fields|
        && (forall i | 0 <= i < |r.fields| ::
              if i < |fs| then FilledField(ds, dec, fs[i], v.fields[i], r.fields[i]) else r.fields[i] == v.fields[i])
        && (if additional.Some? then FilledEntries(ds, dec, additional.value, v.extra, r.extra) else r.extra == v.extra)
    case Union(vs) =>
      if v.Case? && 0 < v.k <= |vs| then r.Case? && r.k == v.k && Filled(ds, dec, vs[v.k - 1], v.held, r.held) else r == v
  }

  ghost predicate FilledField(ds: seq<Body>, dec: Decoded, f: Field, x: Val, y: Val)
    decreases y, 3
  {
    if !f.optional then Filled(ds, dec, f.shape, x, y)
    else if x.Present? then y.Present? && Filled(ds, dec, f.shape, x.v, y.v)
    else if x.Absent? && f.default.Some? then y.Present? && Filled(ds, dec, f.shape, dec(f.default.value), y.v)
    else y == x
  }

  // ------------------------------------------------------------------ generated code

  // A statement changes one value in place.
  datatype Stmt =
    | Skip
    | Call(decl: nat)          // x.ApplyDefaults()
    | ForItems(body: Stmt)     // for i := range x { body on x[i] }
    | ForEntries(body: Stmt)   // for k, e := range x { body on e; x[k] = e }
    | IfSet(body: Stmt)        // if p := x.Ptr(); p != nil { body on *p }

  // default: if m.F == nil { m.F = tsgo.Ptr(tsgo.MustDecode(...)) }; then body on m.F, or, when
  // guarded, if m.F != nil { body on *m.F }.
  datatype FieldStmt = FieldStmt(default: Option<nat>, guarded: bool, body: Stmt)

  // The body of an ApplyDefaults method.
  datatype Method =
    | MAlias(body: Stmt)
    | MObject(fields: seq<FieldStmt>, extra: Stmt)  // extra: on every additional property
    | MUnion(bodies: seq<Stmt>)                     // on the held variant

  // Running generated code. None: more than fuel nested calls; a method that does not end has no
  // result for any fuel.
  function Run(ms: seq<Method>, dec: Decoded, b: Stmt, v: Val, fuel: nat): Option<Val>
    decreases fuel, 1, b, 0
  {
    match b
    case Skip => Spec.Some(v)
    case Call(d) =>
      if d >= |ms| || !v.Of? then Spec.Some(v)
      else if fuel == 0 then Spec.None
      else
        var r := RunMethod(ms, dec, ms[d], v.d, fuel - 1);
        if r.Some? then Spec.Some(V.Of(r.value)) else Spec.None
    case ForItems(body) =>
      if !v.Array? then Spec.Some(v)
      else var r := RunItems(ms, dec, body, v.items, fuel); if r.Some? then Spec.Some(V.Array(r.value)) else Spec.None
    case ForEntries(body) =>
      if !v.Dict? then Spec.Some(v)
      else var r := RunEntries(ms, dec, body, v.entries, fuel); if r.Some? then Spec.Some(V.Dict(r.value)) else Spec.None
    case IfSet(body) =>
      if !v.Present? then Spec.Some(v)
      else var r := Run(ms, dec, body, v.v, fuel); if r.Some? then Spec.Some(V.Present(r.value)) else Spec.None
  }

  function RunItems(ms: seq<Method>, dec: Decoded, b: Stmt, items: seq<Val>, fuel: nat): Option<seq<Val>>
    decreases fuel, 1, b, 1 + |items|
  {
    if |items| == 0 then Spec.Some([])
    else
      var x := Run(ms, dec, b, items[0], fuel);
      var rest := RunItems(ms, dec, b, items[1..], fuel);
      if x.Some? && rest.Some? then Spec.Some([x.value] + rest.value) else Spec.None
  }

  function RunEntries(ms: seq<Method>, dec: Decoded, b: Stmt, es: seq<(string, Val)>, fuel: nat): Option<seq<(string, Val)>>
    decreases fuel, 1, b, 1 + |es|
  {
    if |es| == 0 then Spec.Some([])
    else
      var x := Run(ms, dec, b, es[0].1, fuel);
      var rest := RunEntries(ms, dec, b, es[1..], fuel);
      if x.Some? && rest.Some? then Spec.Some([(es[0].0, x.value)] + rest.value) else Spec.None
  }

  function RunField(ms: seq<Method>, dec: Decoded, f: FieldStmt, x: Val, fuel: nat): Option<Val>
    decreases fuel, 2, f, 0
  {
    var y := if x.Absent? && f.default.Some? then V.Present(dec(f.default.value)) else x;
    if !f.guarded then Run(ms, dec, f.body, y, fuel)
    else if !y.Present? then Spec.Some(y)
    else var r := Run(ms, dec, f.body, y.v, fuel); if r.Some? then Spec.Some(V.Present(r.value)) else Spec.None
  }

  function RunFields(ms: seq<Method>, dec: Decoded, fs: seq<FieldStmt>, xs: seq<Val>, fuel: nat): Option<seq<Val>>
    decreases fuel, 2, fs, 1
  {
    if |fs| == 0 || |xs| == 0 then Spec.Some(xs)
    else
      var x := RunField(ms, dec, fs[0], xs[0], fuel);
      var rest := RunFields(ms, dec, fs[1..], xs[1..], fuel);
      if x.Some? && rest.Some? then Spec.Some([x.value] + rest.value) else Spec.None
  }

  function RunMethod(ms: seq<Method>, dec: Decoded, m: Method, v: Val, fuel: nat): Option<Val>
    decreases fuel, 3
  {
    match m
    case MAlias(b) => Run(ms, dec, b, v, fuel)
    case MObject(fs, extra) =>
      if !v.Struct? then Spec.Some(v)
      else
        var xs := RunFields(ms, dec, fs, v.fields, fuel);
        var es := RunEntries(ms, dec, extra, v.extra, fuel);
        if xs.Some? && es.Some? then Spec.Some(V.Struct(xs.value, es.value)) else Spec.None
    case MUnion(bodies) =>
      if !v.Case? || v.k == 0 || v.k > |bodies| then Spec.Some(v)
      else var r := Run(ms, dec, bodies[v.k - 1], v.held, fuel); if r.Some? then Spec.Some(V.Case(v.k, r.value)) else Spec.None
  }
}
