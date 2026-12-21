// The generator of ApplyDefaults methods (GenMethods), the check that applying defaults ends
// (Rank), and the proof that together they give exactly the specified value: DefaultsCorrect.
module Defaults {
  import Spec
  import V = ValidateSpec
  import opened DefaultsSpec

  // ------------------------------------------------------------------ the generator

  function Gen(need: seq<bool>, s: Shape): Stmt {
    match s
    case Plain => Skip
    case Named(d) => if d < |need| && need[d] then Call(d) else Skip
    case Items(e) => var b := Gen(need, e); if b == Skip then Skip else ForItems(b)
    case Entries(e) => var b := Gen(need, e); if b == Skip then Skip else ForEntries(b)
    case OrNull(i) => var b := Gen(need, i); if b == Skip then Skip else IfSet(b)
  }

  function GenField(need: seq<bool>, f: Field): FieldStmt {
    FieldStmt(if f.optional then f.default else Spec.None, f.optional, Gen(need, f.shape))
  }

  function GenMethod(need: seq<bool>, b: Body): Method {
    match b
    case Alias(s) => MAlias(Gen(need, s))
    case Object(fs, additional) =>
      MObject(seq(|fs|, i requires 0 <= i < |fs| => GenField(need, fs[i])), if additional.Some? then Gen(need, additional.value) else Skip)
    case Union(vs) => MUnion(seq(|vs|, i requires 0 <= i < |vs| => Gen(need, vs[i])))
  }

  function GenMethods(need: seq<bool>, ds: seq<Body>): seq<Method> {
    seq(|ds|, d requires 0 <= d < |ds| => GenMethod(need, ds[d]))
  }

  // ------------------------------------------------------------------ which types need a method

  // The method does nothing.
  predicate Idle(m: Method) {
    match m
    case MAlias(b) => b == Skip
    case MObject(fs, extra) => extra == Skip && forall i | 0 <= i < |fs| :: fs[i].default.None? && fs[i].body == Skip
    case MUnion(bodies) => forall i | 0 <= i < |bodies| :: bodies[i] == Skip
  }

  predicate Closed(need: seq<bool>, ds: seq<Body>) {
    |need| == |ds| && forall d | 0 <= d < |ds| :: need[d] || Idle(GenMethod(need, ds[d]))
  }

  function Spread(ds: seq<Body>, need: seq<bool>, rounds: nat): (r: seq<bool>)
    requires |need| == |ds|
    ensures |r| == |ds|
    decreases rounds
  {
    if rounds == 0 then need
    else Spread(ds, seq(|ds|, d requires 0 <= d < |ds| => need[d] || !Idle(GenMethod(need, ds[d]))), rounds - 1)
  }

  // The types with defaults inside. Checked on the result, so the search needs no proof.
  function Needed(ds: seq<Body>): (need: seq<bool>)
    ensures Closed(need, ds)
  {
    var need := Spread(ds, seq(|ds|, d => false), |ds|);
    if Closed(need, ds) then need else seq(|ds|, d => true)
  }

  // ------------------------------------------------------------------ defaults end

  // Every default that is missing in v has a rank below limit.
  predicate Below(ds: seq<Body>, ranks: seq<nat>, s: Shape, v: Val, limit: nat)
    decreases v, 1, s
  {
    match s
    case Plain => true
    case Named(d) => d < |ds| && v.Of? ==> BelowDecl(ds, ranks, ds[d], v.d, limit)
    case Items(e) => v.Array? ==> forall i | 0 <= i < |v.items| :: Below(ds, ranks, e, v.items[i], limit)
    case Entries(e) => v.Dict? ==> BelowEntries(ds, ranks, e, v.entries, limit)
    case OrNull(i) => v.Present? ==> Below(ds, ranks, i, v.v, limit)
  }

  predicate BelowEntries(ds: seq<Body>, ranks: seq<nat>, e: Shape, es: seq<(string, Val)>, limit: nat)
    decreases es, 0
  {
    forall i | 0 <= i < |es| :: assert es[i].1 < es[i]; Below(ds, ranks, e, es[i].1, limit)
  }

  predicate BelowDecl(ds: seq<Body>, ranks: seq<nat>, b: Body, v: Val, limit: nat)
    decreases v, 2
  {
    match b
    case Alias(s) => Below(ds, ranks, s, v, limit)
    case Object(fs, additional) =>
      v.Struct? ==>
        (forall i | 0 <= i < |v.fields| && i < |fs| :: BelowField(ds, ranks, fs[i], v.fields[i], limit))
        && (additional.Some? ==> BelowEntries(ds, ranks, additional.value, v.extra, limit))
    case Union(vs) => v.Case? && 0 < v.k <= |vs| ==> Below(ds, ranks, vs[v.k - 1], v.held, limit)
  }

  predicate BelowField(ds: seq<Body>, ranks: seq<nat>, f: Field, x: Val, limit: nat)
    decreases x, 3
  {
    if !f.optional then Below(ds, ranks, f.shape, x, limit)
    else if x.Present? then Below(ds, ranks, f.shape, x.v, limit)
    else x.Absent? && f.default.Some? ==> f.default.value < |ranks| && ranks[f.default.value] < limit
  }

  // Below, for every value of a pattern.
  predicate AllBelow(ds: seq<Body>, ranks: seq<nat>, s: Shape, p: Pattern, limit: nat)
    decreases p, 1, s
  {
    match s
    case Plain => true
    case Named(d) => d < |ds| && p.POf? ==> AllBelowDecl(ds, ranks, ds[d], p.p, limit)
    case Items(e) => p.PArray? ==> forall i | 0 <= i < |p.items| :: AllBelow(ds, ranks, e, p.items[i], limit)
    case Entries(e) => p.PDict? ==> forall i | 0 <= i < |p.entries| :: AllBelow(ds, ranks, e, p.entries[i], limit)
    case OrNull(i) => p.PPresent? ==> AllBelow(ds, ranks, i, p.p, limit)
  }

  predicate AllBelowDecl(ds: seq<Body>, ranks: seq<nat>, b: Body, p: Pattern, limit: nat)
    decreases p, 2
  {
    match b
    case Alias(s) => AllBelow(ds, ranks, s, p, limit)
    case Object(fs, additional) =>
      p.PStruct? ==>
        (forall i | 0 <= i < |p.fields| && i < |fs| :: AllBelowField(ds, ranks, fs[i], p.fields[i], limit))
        && (additional.Some? ==> forall i | 0 <= i < |p.extra| :: AllBelow(ds, ranks, additional.value, p.extra[i], limit))
    case Union(vs) =>
      p.PCase? ==> forall i | 0 <= i < |p.options| ::
        assert p.options[i].1 < p.options[i];
        0 < p.options[i].0 <= |vs| ==> AllBelow(ds, ranks, vs[p.options[i].0 - 1], p.options[i].1, limit)
  }

  predicate AllBelowField(ds: seq<Body>, ranks: seq<nat>, f: Field, p: Pattern, limit: nat)
    decreases p, 3
  {
    if !f.optional then AllBelow(ds, ranks, f.shape, p, limit)
    else if p.PPresent? then AllBelow(ds, ranks, f.shape, p.p, limit)
    else p.PAbsent? && f.default.Some? ==> f.default.value < |ranks| && ranks[f.default.value] < limit
  }

  // defaults[n]: the values default n can decode to. Every default a default lacks has a lower
  // rank.
  predicate RankedField(ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, f: Field) {
    f.optional && f.default.Some? ==>
      var n := f.default.value;
      n < |defaults| && n < |ranks| && AllBelow(ds, ranks, f.shape, defaults[n], ranks[n])
  }

  predicate Ranked(ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>) {
    |ranks| == |defaults|
    && forall d | 0 <= d < |ds| :: ds[d].Object? ==> forall i | 0 <= i < |ds[d].fields| :: RankedField(ds, defaults, ranks, ds[d].fields[i])
  }

  // Default n of field f can be given the rank.
  predicate Fits(ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, shapes: seq<Shape>, n: nat, rank: nat)
    requires n < |defaults| && n < |shapes|
  {
    AllBelow(ds, ranks, shapes[n], defaults[n], rank)
  }

  function Assign(ds: seq<Body>, defaults: seq<Pattern>, shapes: seq<Shape>, ranks: seq<nat>, rank: nat, limit: nat): (r: seq<nat>)
    requires |ranks| == |defaults| == |shapes|
    ensures |r| == |defaults|
    decreases limit - rank
  {
    if rank >= limit then ranks
    else
      var next := seq(|defaults|, n requires 0 <= n < |defaults| =>
        if ranks[n] > limit && Fits(ds, defaults, ranks, shapes, n, rank) then rank else ranks[n]);
      Assign(ds, defaults, shapes, next, rank + 1, limit)
  }

  // The ranks found (above the number of defaults: none). shapes[n]: the type of default n.
  function Search(ds: seq<Body>, defaults: seq<Pattern>, shapes: seq<Shape>): (r: seq<nat>)
    requires |defaults| == |shapes|
    ensures |r| == |defaults|
  {
    var limit := |defaults| + 1;
    Assign(ds, defaults, shapes, seq(|defaults|, n => limit + 1), 0, limit)
  }

  // None: some default contains itself, through the defaults it lacks.
  function Rank(ds: seq<Body>, defaults: seq<Pattern>, shapes: seq<Shape>): (r: Option<seq<nat>>)
    requires |defaults| == |shapes|
    ensures r.Some? ==> Ranked(ds, defaults, r.value)
  {
    var ranks := Search(ds, defaults, shapes);
    if Ranked(ds, defaults, ranks) then Spec.Some(ranks) else Spec.None
  }

  // ------------------------------------------------------------------ skipped types

  // A type without a statement is already filled.
  lemma SkipFilled(need: seq<bool>, ds: seq<Body>, dec: Decoded, s: Shape, v: Val)
    requires Closed(need, ds) && Gen(need, s) == Skip
    ensures Filled(ds, dec, s, v, v)
    decreases v, 1, s
  {
    match s
    case Plain =>
    case Named(d) =>
      if d < |ds| && v.Of? {
        assert Idle(GenMethod(need, ds[d]));
        IdleFilled(need, ds, dec, ds[d], v.d);
      }
    case Items(e) => if v.Array? { forall i | 0 <= i < |v.items| ensures Filled(ds, dec, e, v.items[i], v.items[i]) { SkipFilled(need, ds, dec, e, v.items[i]); } }
    case Entries(e) => if v.Dict? { SkipEntries(need, ds, dec, e, v.entries); }
    case OrNull(i) => if v.Present? { SkipFilled(need, ds, dec, i, v.v); }
  }

  lemma SkipEntries(need: seq<bool>, ds: seq<Body>, dec: Decoded, e: Shape, es: seq<(string, Val)>)
    requires Closed(need, ds) && Gen(need, e) == Skip
    ensures FilledEntries(ds, dec, e, es, es)
    decreases es, 0
  {
    forall i | 0 <= i < |es| ensures Filled(ds, dec, e, es[i].1, es[i].1) {
      assert es[i].1 < es[i];
      SkipFilled(need, ds, dec, e, es[i].1);
    }
  }

  lemma IdleFilled(need: seq<bool>, ds: seq<Body>, dec: Decoded, b: Body, v: Val)
    requires Closed(need, ds) && Idle(GenMethod(need, b))
    ensures FilledDecl(ds, dec, b, v, v)
    decreases v, 2
  {
    match b
    case Alias(s) => SkipFilled(need, ds, dec, s, v);
    case Object(fs, additional) =>
      if v.Struct? {
        var m := GenMethod(need, b);
        forall i | 0 <= i < |v.fields| && i < |fs| ensures FilledField(ds, dec, fs[i], v.fields[i], v.fields[i]) {
          assert m.fields[i] == GenField(need, fs[i]);
          var x := v.fields[i];
          if !fs[i].optional { SkipFilled(need, ds, dec, fs[i].shape, x); }
          else if x.Present? { SkipFilled(need, ds, dec, fs[i].shape, x.v); }
        }
        if additional.Some? { SkipEntries(need, ds, dec, additional.value, v.extra); }
      }
    case Union(vs) =>
      if v.Case? && 0 < v.k <= |vs| {
        assert GenMethod(need, b).bodies[v.k - 1] == Gen(need, vs[v.k - 1]);
        SkipFilled(need, ds, dec, vs[v.k - 1], v.held);
      }
  }

  // ------------------------------------------------------------------ more fuel changes nothing

  lemma MoreRun(ms: seq<Method>, dec: Decoded, b: Stmt, v: Val, f: nat, g: nat)
    requires f <= g && Run(ms, dec, b, v, f).Some?
    ensures Run(ms, dec, b, v, g) == Run(ms, dec, b, v, f)
    decreases f, 1, b, 0
  {
    match b
    case Skip =>
    case Call(d) => if d < |ms| && v.Of? { MoreMethod(ms, dec, ms[d], v.d, f - 1, g - 1); }
    case ForItems(body) => if v.Array? { MoreItems(ms, dec, body, v.items, f, g); }
    case ForEntries(body) => if v.Dict? { MoreEntries(ms, dec, body, v.entries, f, g); }
    case IfSet(body) => if v.Present? { MoreRun(ms, dec, body, v.v, f, g); }
  }

  lemma MoreItems(ms: seq<Method>, dec: Decoded, b: Stmt, items: seq<Val>, f: nat, g: nat)
    requires f <= g && RunItems(ms, dec, b, items, f).Some?
    ensures RunItems(ms, dec, b, items, g) == RunItems(ms, dec, b, items, f)
    decreases f, 1, b, 1 + |items|
  {
    if |items| > 0 { MoreRun(ms, dec, b, items[0], f, g); MoreItems(ms, dec, b, items[1..], f, g); }
  }

  lemma MoreEntries(ms: seq<Method>, dec: Decoded, b: Stmt, es: seq<(string, Val)>, f: nat, g: nat)
    requires f <= g && RunEntries(ms, dec, b, es, f).Some?
    ensures RunEntries(ms, dec, b, es, g) == RunEntries(ms, dec, b, es, f)
    decreases f, 1, b, 1 + |es|
  {
    if |es| > 0 { MoreRun(ms, dec, b, es[0].1, f, g); MoreEntries(ms, dec, b, es[1..], f, g); }
  }

  lemma MoreField(ms: seq<Method>, dec: Decoded, s: FieldStmt, x: Val, f: nat, g: nat)
    requires f <= g && RunField(ms, dec, s, x, f).Some?
    ensures RunField(ms, dec, s, x, g) == RunField(ms, dec, s, x, f)
    decreases f, 2, s, 0
  {
    var y := if x.Absent? && s.default.Some? then V.Present(dec(s.default.value)) else x;
    if !s.guarded { MoreRun(ms, dec, s.body, y, f, g); } else if y.Present? { MoreRun(ms, dec, s.body, y.v, f, g); }
  }

  lemma MoreFields(ms: seq<Method>, dec: Decoded, fs: seq<FieldStmt>, xs: seq<Val>, f: nat, g: nat)
    requires f <= g && RunFields(ms, dec, fs, xs, f).Some?
    ensures RunFields(ms, dec, fs, xs, g) == RunFields(ms, dec, fs, xs, f)
    decreases f, 2, fs, 1
  {
    if |fs| > 0 && |xs| > 0 { MoreField(ms, dec, fs[0], xs[0], f, g); MoreFields(ms, dec, fs[1..], xs[1..], f, g); }
  }

  lemma MoreMethod(ms: seq<Method>, dec: Decoded, m: Method, v: Val, f: nat, g: nat)
    requires f <= g && RunMethod(ms, dec, m, v, f).Some?
    ensures RunMethod(ms, dec, m, v, g) == RunMethod(ms, dec, m, v, f)
    decreases f, 3
  {
    match m
    case MAlias(b) => MoreRun(ms, dec, b, v, f, g);
    case MObject(fs, extra) => if v.Struct? { MoreFields(ms, dec, fs, v.fields, f, g); MoreEntries(ms, dec, extra, v.extra, f, g); }
    case MUnion(bodies) => if v.Case? && 0 < v.k <= |bodies| { MoreRun(ms, dec, bodies[v.k - 1], v.held, f, g); }
  }

  // ------------------------------------------------------------------ the generated code ends

  lemma PatternBelow(ds: seq<Body>, ranks: seq<nat>, s: Shape, v: Val, p: Pattern, limit: nat)
    requires Matches(v, p) && AllBelow(ds, ranks, s, p, limit)
    ensures Below(ds, ranks, s, v, limit)
    decreases v, 1, s
  {
    match s
    case Plain =>
    case Named(d) => if d < |ds| && v.Of? { PatternBelowDecl(ds, ranks, ds[d], v.d, p.p, limit); }
    case Items(e) =>
      if v.Array? {
        forall i | 0 <= i < |v.items| ensures Below(ds, ranks, e, v.items[i], limit) { PatternBelow(ds, ranks, e, v.items[i], p.items[i], limit); }
      }
    case Entries(e) => if v.Dict? { PatternBelowEntries(ds, ranks, e, v.entries, p.entries, limit); }
    case OrNull(i) => if v.Present? { PatternBelow(ds, ranks, i, v.v, p.p, limit); }
  }

  lemma PatternBelowEntries(ds: seq<Body>, ranks: seq<nat>, e: Shape, es: seq<(string, Val)>, ps: seq<Pattern>, limit: nat)
    requires |ps| == |es| && forall i | 0 <= i < |es| :: Matches(es[i].1, ps[i]) && AllBelow(ds, ranks, e, ps[i], limit)
    ensures BelowEntries(ds, ranks, e, es, limit)
    decreases es, 0
  {
    forall i | 0 <= i < |es| ensures Below(ds, ranks, e, es[i].1, limit) {
      assert es[i].1 < es[i];
      PatternBelow(ds, ranks, e, es[i].1, ps[i], limit);
    }
  }

  lemma PatternBelowDecl(ds: seq<Body>, ranks: seq<nat>, b: Body, v: Val, p: Pattern, limit: nat)
    requires Matches(v, p) && AllBelowDecl(ds, ranks, b, p, limit)
    ensures BelowDecl(ds, ranks, b, v, limit)
    decreases v, 2
  {
    match b
    case Alias(s) => PatternBelow(ds, ranks, s, v, p, limit);
    case Object(fs, additional) =>
      if v.Struct? {
        forall i | 0 <= i < |v.fields| && i < |fs| ensures BelowField(ds, ranks, fs[i], v.fields[i], limit) {
          var x, q := v.fields[i], p.fields[i];
          assert Matches(x, q) && AllBelowField(ds, ranks, fs[i], q, limit);
          if !fs[i].optional { PatternBelow(ds, ranks, fs[i].shape, x, q, limit); }
          else if x.Present? { PatternBelow(ds, ranks, fs[i].shape, x.v, q.p, limit); }
        }
        if additional.Some? { PatternBelowEntries(ds, ranks, additional.value, v.extra, p.extra, limit); }
      }
    case Union(vs) =>
      if v.Case? && 0 < v.k <= |vs| {
        var i :| 0 <= i < |p.options| && p.options[i].0 == v.k && Matches(v.held, p.options[i].1);
        PatternBelow(ds, ranks, vs[v.k - 1], v.held, p.options[i].1, limit);
      }
  }

  function Max(a: nat, b: nat): nat { if a < b then b else a }

  // What the proofs assume of a program: the checks of the generator, and that a default decodes
  // to one of the values that were checked.
  ghost predicate Sound(need: seq<bool>, ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, dec: Decoded) {
    Closed(need, ds) && Ranked(ds, defaults, ranks) && forall n: nat | n < |defaults| :: Matches(dec(n), defaults[n])
  }

  lemma RunDone(need: seq<bool>, ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, dec: Decoded, s: Shape, v: Val, limit: nat)
    returns (fuel: nat, r: Val)
    requires Sound(need, ds, defaults, ranks, dec) && Below(ds, ranks, s, v, limit)
    ensures Run(GenMethods(need, ds), dec, Gen(need, s), v, fuel) == Spec.Some(r) && Filled(ds, dec, s, v, r)
    decreases limit, v, 1, s
  {
    var ms := GenMethods(need, ds);
    if Gen(need, s) == Skip {
      SkipFilled(need, ds, dec, s, v);
      return 0, v;
    }
    match s
    case Plain => return 0, v;
    case Named(d) =>
      if !v.Of? { return 0, v; }
      var f, x := MethodDone(need, ds, defaults, ranks, dec, d, v.d, limit);
      assert ms[d] == GenMethod(need, ds[d]);
      return f + 1, V.Of(x);
    case Items(e) =>
      if !v.Array? { return 0, v; }
      var f, xs := ItemsDone(need, ds, defaults, ranks, dec, e, v.items, limit);
      return f, V.Array(xs);
    case Entries(e) =>
      if !v.Dict? { return 0, v; }
      var f, xs := EntriesDone(need, ds, defaults, ranks, dec, e, v.entries, limit);
      return f, V.Dict(xs);
    case OrNull(i) =>
      if !v.Present? { return 0, v; }
      var f, x := RunDone(need, ds, defaults, ranks, dec, i, v.v, limit);
      return f, V.Present(x);
  }

  lemma ItemsDone(need: seq<bool>, ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, dec: Decoded, e: Shape, items: seq<Val>, limit: nat)
    returns (fuel: nat, r: seq<Val>)
    requires Sound(need, ds, defaults, ranks, dec) && forall i | 0 <= i < |items| :: Below(ds, ranks, e, items[i], limit)
    ensures RunItems(GenMethods(need, ds), dec, Gen(need, e), items, fuel) == Spec.Some(r)
    ensures |r| == |items| && forall i | 0 <= i < |r| :: Filled(ds, dec, e, items[i], r[i])
    decreases limit, items, 2, e
  {
    if |items| == 0 { return 0, []; }
    var ms, b := GenMethods(need, ds), Gen(need, e);
    var f, x := RunDone(need, ds, defaults, ranks, dec, e, items[0], limit);
    var g, rest := ItemsDone(need, ds, defaults, ranks, dec, e, items[1..], limit);
    MoreRun(ms, dec, b, items[0], f, Max(f, g));
    MoreItems(ms, dec, b, items[1..], g, Max(f, g));
    return Max(f, g), [x] + rest;
  }

  lemma EntriesDone(need: seq<bool>, ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, dec: Decoded, e: Shape, es: seq<(string, Val)>, limit: nat)
    returns (fuel: nat, r: seq<(string, Val)>)
    requires Sound(need, ds, defaults, ranks, dec) && BelowEntries(ds, ranks, e, es, limit)
    ensures RunEntries(GenMethods(need, ds), dec, Gen(need, e), es, fuel) == Spec.Some(r) && FilledEntries(ds, dec, e, es, r)
    decreases limit, es, 2, e
  {
    if |es| == 0 { return 0, []; }
    var ms, b := GenMethods(need, ds), Gen(need, e);
    assert es[0].1 < es[0];
    var f, x := RunDone(need, ds, defaults, ranks, dec, e, es[0].1, limit);
    assert BelowEntries(ds, ranks, e, es[1..], limit) by {
      forall i | 0 <= i < |es[1..]| ensures Below(ds, ranks, e, es[1..][i].1, limit) { assert es[1..][i] == es[i + 1]; }
    }
    var g, rest := EntriesDone(need, ds, defaults, ranks, dec, e, es[1..], limit);
    MoreRun(ms, dec, b, es[0].1, f, Max(f, g));
    MoreEntries(ms, dec, b, es[1..], g, Max(f, g));
    return Max(f, g), [(es[0].0, x)] + rest;
  }

  lemma FieldDone(need: seq<bool>, ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, dec: Decoded, f: Field, x: Val, limit: nat)
    returns (fuel: nat, r: Val)
    requires Sound(need, ds, defaults, ranks, dec) && RankedField(ds, defaults, ranks, f) && BelowField(ds, ranks, f, x, limit)
    ensures RunField(GenMethods(need, ds), dec, GenField(need, f), x, fuel) == Spec.Some(r) && FilledField(ds, dec, f, x, r)
    decreases limit, x, 3
  {
    if !f.optional {
      fuel, r := RunDone(need, ds, defaults, ranks, dec, f.shape, x, limit);
    } else if x.Present? {
      var g, y := RunDone(need, ds, defaults, ranks, dec, f.shape, x.v, limit);
      return g, V.Present(y);
    } else if x.Absent? && f.default.Some? {
      var n := f.default.value;
      assert Matches(dec(n), defaults[n]);
      PatternBelow(ds, ranks, f.shape, dec(n), defaults[n], ranks[n]);
      var g, y := RunDone(need, ds, defaults, ranks, dec, f.shape, dec(n), ranks[n]);
      return g, V.Present(y);
    } else {
      return 0, x;
    }
  }

  lemma FieldsDone(need: seq<bool>, ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, dec: Decoded, fs: seq<Field>, xs: seq<Val>, limit: nat)
    returns (fuel: nat, r: seq<Val>)
    requires Sound(need, ds, defaults, ranks, dec)
    requires forall i | 0 <= i < |fs| :: RankedField(ds, defaults, ranks, fs[i])
    requires forall i | 0 <= i < |xs| && i < |fs| :: BelowField(ds, ranks, fs[i], xs[i], limit)
    ensures RunFields(GenMethods(need, ds), dec, seq(|fs|, i requires 0 <= i < |fs| => GenField(need, fs[i])), xs, fuel) == Spec.Some(r)
    ensures |r| == |xs| && forall i | 0 <= i < |r| :: if i < |fs| then FilledField(ds, dec, fs[i], xs[i], r[i]) else r[i] == xs[i]
    decreases limit, xs, 4
  {
    var ms := GenMethods(need, ds);
    var gs := seq(|fs|, i requires 0 <= i < |fs| => GenField(need, fs[i]));
    if |fs| == 0 || |xs| == 0 { return 0, xs; }
    var f, x := FieldDone(need, ds, defaults, ranks, dec, fs[0], xs[0], limit);
    var g, rest := FieldsDone(need, ds, defaults, ranks, dec, fs[1..], xs[1..], limit);
    assert gs[1..] == seq(|fs[1..]|, i requires 0 <= i < |fs[1..]| => GenField(need, fs[1..][i]));
    MoreField(ms, dec, gs[0], xs[0], f, Max(f, g));
    MoreFields(ms, dec, gs[1..], xs[1..], g, Max(f, g));
    return Max(f, g), [x] + rest;
  }

  lemma MethodDone(need: seq<bool>, ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, dec: Decoded, d: nat, v: Val, limit: nat)
    returns (fuel: nat, r: Val)
    requires d < |ds| && Sound(need, ds, defaults, ranks, dec) && BelowDecl(ds, ranks, ds[d], v, limit)
    ensures RunMethod(GenMethods(need, ds), dec, GenMethod(need, ds[d]), v, fuel) == Spec.Some(r) && FilledDecl(ds, dec, ds[d], v, r)
    decreases limit, v, 5
  {
    var ms := GenMethods(need, ds);
    match ds[d]
    case Alias(s) => fuel, r := RunDone(need, ds, defaults, ranks, dec, s, v, limit);
    case Object(fs, additional) =>
      if !v.Struct? { return 0, v; }
      var f, xs := FieldsDone(need, ds, defaults, ranks, dec, fs, v.fields, limit);
      var g, es := 0, v.extra;
      var extra := if additional.Some? then Gen(need, additional.value) else Skip;
      if additional.Some? { g, es := EntriesDone(need, ds, defaults, ranks, dec, additional.value, v.extra, limit); }
      else { SkipAll(ms, dec, v.extra, 0); }
      MoreFields(ms, dec, GenMethod(need, ds[d]).fields, v.fields, f, Max(f, g));
      MoreEntries(ms, dec, extra, v.extra, g, Max(f, g));
      return Max(f, g), V.Struct(xs, es);
    case Union(vs) =>
      if !v.Case? || v.k == 0 || v.k > |vs| { return 0, v; }
      var f, x := RunDone(need, ds, defaults, ranks, dec, vs[v.k - 1], v.held, limit);
      return f, V.Case(v.k, x);
  }

  lemma SkipAll(ms: seq<Method>, dec: Decoded, es: seq<(string, Val)>, fuel: nat)
    ensures RunEntries(ms, dec, Skip, es, fuel) == Spec.Some(es)
    decreases |es|
  {
    if |es| > 0 { SkipAll(ms, dec, es[1..], fuel); assert es == [(es[0].0, es[0].1)] + es[1..]; }
  }

  // ------------------------------------------------------------------ theorems

  function Top(ranks: seq<nat>): (m: nat)
    ensures forall i | 0 <= i < |ranks| :: ranks[i] < m
  {
    if |ranks| == 0 then 0
    else
      var m := Top(ranks[1..]);
      assert forall i | 1 <= i < |ranks| :: ranks[i] == ranks[1..][i - 1];
      Max(m, ranks[0] + 1)
  }

  // Every value is below the top rank.
  lemma AnyBelow(ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, s: Shape, v: Val)
    requires Ranked(ds, defaults, ranks)
    ensures Below(ds, ranks, s, v, Top(ranks))
    decreases v, 1, s
  {
    match s
    case Plain =>
    case Named(d) => if d < |ds| && v.Of? { AnyBelowDecl(ds, defaults, ranks, d, v.d); }
    case Items(e) => if v.Array? { forall i | 0 <= i < |v.items| ensures Below(ds, ranks, e, v.items[i], Top(ranks)) { AnyBelow(ds, defaults, ranks, e, v.items[i]); } }
    case Entries(e) => if v.Dict? { AnyBelowEntries(ds, defaults, ranks, e, v.entries); }
    case OrNull(i) => if v.Present? { AnyBelow(ds, defaults, ranks, i, v.v); }
  }

  lemma AnyBelowEntries(ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, e: Shape, es: seq<(string, Val)>)
    requires Ranked(ds, defaults, ranks)
    ensures BelowEntries(ds, ranks, e, es, Top(ranks))
    decreases es, 0
  {
    forall i | 0 <= i < |es| ensures Below(ds, ranks, e, es[i].1, Top(ranks)) {
      assert es[i].1 < es[i];
      AnyBelow(ds, defaults, ranks, e, es[i].1);
    }
  }

  lemma AnyBelowField(ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, f: Field, x: Val)
    requires Ranked(ds, defaults, ranks) && RankedField(ds, defaults, ranks, f)
    ensures BelowField(ds, ranks, f, x, Top(ranks))
    decreases x, 3
  {
    if !f.optional { AnyBelow(ds, defaults, ranks, f.shape, x); } else if x.Present? { AnyBelow(ds, defaults, ranks, f.shape, x.v); }
  }

  lemma AnyBelowDecl(ds: seq<Body>, defaults: seq<Pattern>, ranks: seq<nat>, d: nat, v: Val)
    requires d < |ds| && Ranked(ds, defaults, ranks)
    ensures BelowDecl(ds, ranks, ds[d], v, Top(ranks))
    decreases v, 2
  {
    match ds[d]
    case Alias(s) => AnyBelow(ds, defaults, ranks, s, v);
    case Object(fs, additional) =>
      if v.Struct? {
        forall i | 0 <= i < |v.fields| && i < |fs| ensures BelowField(ds, ranks, fs[i], v.fields[i], Top(ranks)) {
          AnyBelowField(ds, defaults, ranks, fs[i], v.fields[i]);
        }
        if additional.Some? { AnyBelowEntries(ds, defaults, ranks, additional.value, v.extra); }
      }
    case Union(vs) => if v.Case? && 0 < v.k <= |vs| { AnyBelow(ds, defaults, ranks, vs[v.k - 1], v.held); }
  }

  // For every declared type and every value of it, ApplyDefaults ends, and sets exactly the
  // absent properties that have a default, at every depth.
  lemma DefaultsCorrect(ds: seq<Body>, defaults: seq<Pattern>, shapes: seq<Shape>, dec: Decoded, d: nat, v: Val) returns (fuel: nat, r: Val)
    requires d < |ds| && |defaults| == |shapes| && Rank(ds, defaults, shapes).Some?
    requires forall n: nat | n < |defaults| :: Matches(dec(n), defaults[n])
    ensures var ms := GenMethods(Needed(ds), ds); RunMethod(ms, dec, ms[d], v, fuel) == Spec.Some(r)
    ensures FilledDecl(ds, dec, ds[d], v, r)
  {
    var ranks := Rank(ds, defaults, shapes).value;
    AnyBelowDecl(ds, defaults, ranks, d, v);
    fuel, r := MethodDone(Needed(ds), ds, defaults, ranks, dec, d, v, Top(ranks));
  }

  // The same for a property outside a declaration: a parameter, or the body of a request.
  lemma MemberCorrect(ds: seq<Body>, defaults: seq<Pattern>, shapes: seq<Shape>, dec: Decoded, f: Field, x: Val) returns (fuel: nat, r: Val)
    requires |defaults| == |shapes| && Rank(ds, defaults, shapes).Some?
    requires forall n: nat | n < |defaults| :: Matches(dec(n), defaults[n])
    ensures RunField(GenMethods(Needed(ds), ds), dec, GenField(Needed(ds), f), x, fuel) == Spec.Some(r)
    ensures FilledField(ds, dec, f, x, r)
  {
    var ranks, need := Rank(ds, defaults, shapes).value, Needed(ds);
    var y := if !f.optional then x else if x.Present? then x.v else if x.Absent? && f.default.Some? then dec(f.default.value) else x;
    if f.optional && !x.Present? && !(x.Absent? && f.default.Some?) { return 0, x; }
    AnyBelow(ds, defaults, ranks, f.shape, y);
    var g, z := RunDone(need, ds, defaults, ranks, dec, f.shape, y, Top(ranks));
    return g, if f.optional then V.Present(z) else z;
  }

  // Null is a value: a property set to null keeps it, whatever its default.
  lemma NullStays(ds: seq<Body>, dec: Decoded, f: Field, r: Val)
    requires f.optional && f.shape.OrNull? && FilledField(ds, dec, f, V.Present(V.Absent), r)
    ensures r == V.Present(V.Absent)
  {}
}
