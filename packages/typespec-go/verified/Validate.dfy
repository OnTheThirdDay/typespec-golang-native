// The generator of ValidateWith methods: which parts of a value they visit, and which parts they
// skip because nothing in them can be violated.
//
// Main theorem (ValidationCorrect): for every set of declarations (recursive ones included),
// every declared type and every value of it, the generated method, with the checks Lower.dfy
// generates for the declared constraints, reports exactly ValidateSpec.DeclFindings: every
// violation, at its path, in order, and nothing else.
module Validate {
  import Spec
  import GoModel
  import Lower
  import opened ValidateSpec

  // ------------------------------------------------------------------ the generator

  // Whether code is generated for the sites, and for the declarations: live[n] is false when
  // site n has no check (every value satisfies its constraints), decls[d] when the method of
  // declaration d has no statements.
  datatype Need = Need(live: seq<bool>, decls: seq<bool>)

  predicate IsLive(need: Need, site: nat) { site < |need.live| ==> need.live[site] }

  // Sites whose constraints cannot be lowered stay live: printing them fails.
  function Live(sites: seq<Site>): (live: seq<bool>)
    ensures |live| == |sites|
  {
    seq(|sites|, n requires 0 <= n < |sites| =>
      sites[n].Constraints? ==> var r := Lower.Lower(sites[n].t, sites[n].c); r.Ok? ==> r.value != [])
  }

  function Gen(need: Need, s: Shape): seq<Stmt> {
    match s
    case Unchecked => []
    case Checked(site, rest) => (if IsLive(need, site) then [Check(site)] else []) + Gen(need, rest)
    case Named(d) => if d < |need.decls| && need.decls[d] then [Call(d)] else []
    case Items(e) => var b := Gen(need, e); if b == [] then [] else [ForItems(b)]
    case Entries(e) => var b := Gen(need, e); if b == [] then [] else [ForEntries(b)]
    case OrNull(i) => var b := Gen(need, i); if b == [] then [] else [IfSet(b)]
  }

  function GenFields(need: Need, ms: seq<Member>, from: nat): seq<FieldStmt> {
    if |ms| == 0 then []
    else
      var b := Gen(need, ms[0].shape);
      (if b == [] then [] else [FieldStmt(from, ms[0].step, ms[0].optional, b)]) + GenFields(need, ms[1..], from + 1)
  }

  function GenExtra(need: Need, reserved: seq<string>, additional: Spec.Option<Shape>): Spec.Option<seq<Stmt>> {
    if additional.None? then Spec.None
    else
      var b := Gen(need, additional.value);
      if b == [] && reserved == [] then Spec.None else Spec.Some(b)
  }

  function GenMethod(need: Need, d: Decl): Method {
    match d.body
    case Alias(s) => MAlias(Gen(need, s), d.after)
    case Object(ms, reserved, additional) => MObject(GenFields(need, ms, 0), reserved, GenExtra(need, reserved, additional), d.after)
    case Union(vs, inner) =>
      MUnion(seq(|vs|, i requires 0 <= i < |vs| => Gen(need, vs[i].shape)), seq(|vs|, i requires 0 <= i < |vs| => vs[i].sites), inner, d.after)
  }

  function GenMethods(need: Need, ds: seq<Decl>): (ms: seq<Method>)
    ensures |ms| == |ds| && forall i | 0 <= i < |ds| :: ms[i] == GenMethod(need, ds[i])
  {
    seq(|ds|, i requires 0 <= i < |ds| => GenMethod(need, ds[i]))
  }

  // The method has statements.
  predicate Reports(m: Method) {
    m.after != []
    || match m
       case MAlias(b, _) => b != []
       case MObject(fs, _, extra, _) => fs != [] || extra.Some?
       case MUnion(_, _, _, _) => true
  }

  // ------------------------------------------------------------------ what can be skipped

  // need marks every declaration whose method has statements.
  ghost predicate Closed(need: Need, ds: seq<Decl>) {
    |need.decls| == |ds| && forall i | 0 <= i < |ds| :: Reports(GenMethod(need, ds[i])) ==> need.decls[i]
  }

  function Unmarked(marks: seq<bool>): nat {
    if |marks| == 0 then 0 else (if marks[0] then 0 else 1) + Unmarked(marks[1..])
  }

  function Mark(need: Need, ds: seq<Decl>): (next: Need)
    requires |need.decls| == |ds|
    ensures next.live == need.live && |next.decls| == |ds|
    ensures forall i | 0 <= i < |ds| :: next.decls[i] == (need.decls[i] || Reports(GenMethod(need, ds[i])))
  {
    Need(need.live, seq(|ds|, i requires 0 <= i < |ds| => need.decls[i] || Reports(GenMethod(need, ds[i]))))
  }

  lemma MarkDecreases(a: seq<bool>, b: seq<bool>)
    requires |a| == |b| && forall i | 0 <= i < |a| :: a[i] ==> b[i]
    ensures Unmarked(b) <= Unmarked(a)
    ensures a != b ==> Unmarked(b) < Unmarked(a)
  {
    if |a| > 0 {
      MarkDecreases(a[1..], b[1..]);
      if a != b && a[0] == b[0] { assert a == [a[0]] + a[1..] && b == [b[0]] + b[1..]; }
    }
  }

  function Fix(need: Need, ds: seq<Decl>): (r: Need)
    requires |need.decls| == |ds|
    ensures r.live == need.live && Closed(r, ds)
    decreases Unmarked(need.decls)
  {
    var next := Mark(need, ds);
    if next == need then need
    else
      MarkDecreases(need.decls, next.decls);
      Fix(next, ds)
  } by method {
    r := need;
    while true
      invariant |r.decls| == |ds| && Fix(r, ds) == Fix(need, ds)
      decreases Unmarked(r.decls)
    {
      var next := Mark(r, ds);
      if next == r { return; }
      MarkDecreases(r.decls, next.decls);
      r := next;
    }
  }

  function Needed(sites: seq<Site>, ds: seq<Decl>): (need: Need)
    ensures need.live == Live(sites) && Closed(need, ds)
  {
    Fix(Need(Live(sites), seq(|ds|, i => false)), ds)
  }

  // ------------------------------------------------------------------ proofs

  // chk: what the generated checks report; spec: what they must. They agree, and a site without
  // checks has nothing to report.
  ghost predicate Agree(need: Need, chk: Checks, spec: Checks) {
    forall n: nat, v: Val :: chk(n, v) == spec(n, v) && (!IsLive(need, n) ==> spec(n, v) == [])
  }

  lemma SitesAgree(sites: seq<nat>, need: Need, chk: Checks, spec: Checks, v: Val, path: Path)
    requires Agree(need, chk, spec)
    ensures Sites(sites, chk, v, path) == Sites(sites, spec, v, path)
  {
    if |sites| > 0 { SitesAgree(sites[1..], need, chk, spec, v, path); }
  }

  // Statements generated for a shape report its findings. (Where nothing is generated, there
  // are none.)
  lemma ShapeCorrect(need: Need, ds: seq<Decl>, chk: Checks, spec: Checks, s: Shape, v: Val, path: Path)
    requires Closed(need, ds) && Agree(need, chk, spec)
    ensures Run(GenMethods(need, ds), chk, Gen(need, s), v, path) == Findings(ds, spec, s, v, path)
    decreases v, 1, s
  {
    var ms := GenMethods(need, ds);
    match s
    case Unchecked =>
    case Checked(site, rest) =>
      ShapeCorrect(need, ds, chk, spec, rest, v, path);
      if IsLive(need, site) { assert Gen(need, s)[1..] == Gen(need, rest); }
      else { assert Gen(need, s) == Gen(need, rest); }
    case Named(d) =>
      if d < |ds| && v.Of? {
        DeclCorrect(need, ds, chk, spec, d, v.d, path);
        if !need.decls[d] { Silent(ms, chk, ms[d], v.d, path); }
      }
      Single(ms, chk, Gen(need, s), v, path);
    case Items(e) =>
      var b := Gen(need, e);
      if v.Array? {
        ItemsCorrect(need, ds, chk, spec, e, v.items, 0, path);
        if b == [] { NoItems(ms, chk, v.items, 0, path); }
      }
      Single(ms, chk, Gen(need, s), v, path);
    case Entries(e) =>
      var b := Gen(need, e);
      if v.Dict? {
        EntriesCorrect(need, ds, chk, spec, e, [], v.entries, path);
        if b == [] { NoEntries(ms, chk, v.entries, path); }
      }
      Single(ms, chk, Gen(need, s), v, path);
    case OrNull(i) =>
      if v.Present? { ShapeCorrect(need, ds, chk, spec, i, v.v, path); }
      Single(ms, chk, Gen(need, s), v, path);
  }

  // Running one statement is running the list that holds it.
  lemma Single(ms: seq<Method>, chk: Checks, b: seq<Stmt>, v: Val, path: Path)
    requires |b| <= 1
    ensures |b| == 1 ==> Run(ms, chk, b[1..], v, path) == []
    ensures |b| == 0 ==> Run(ms, chk, b, v, path) == []
  {}

  lemma NoItems(ms: seq<Method>, chk: Checks, items: seq<Val>, from: nat, path: Path)
    ensures RunItems(ms, chk, [], items, from, path) == []
  {
    if |items| > 0 { NoItems(ms, chk, items[1..], from + 1, path); }
  }

  lemma NoEntries(ms: seq<Method>, chk: Checks, entries: seq<(string, Val)>, path: Path)
    ensures RunEntries(ms, chk, [], [], entries, path) == []
  {
    if |entries| > 0 { NoEntries(ms, chk, entries[1..], path); }
  }

  // A method without statements reports nothing.
  lemma Silent(ms: seq<Method>, chk: Checks, m: Method, v: Val, path: Path)
    requires !Reports(m)
    ensures RunMethod(ms, chk, m, v, path) == []
  {}

  lemma ItemsCorrect(need: Need, ds: seq<Decl>, chk: Checks, spec: Checks, e: Shape, items: seq<Val>, from: nat, path: Path)
    requires Closed(need, ds) && Agree(need, chk, spec)
    ensures RunItems(GenMethods(need, ds), chk, Gen(need, e), items, from, path) == ItemFindings(ds, spec, e, items, from, path)
    decreases items, 2, e
  {
    if |items| > 0 {
      ShapeCorrect(need, ds, chk, spec, e, items[0], path + [Index(from)]);
      ItemsCorrect(need, ds, chk, spec, e, items[1..], from + 1, path);
    }
  }

  lemma EntriesCorrect(need: Need, ds: seq<Decl>, chk: Checks, spec: Checks, e: Shape, reserved: seq<string>, entries: seq<(string, Val)>, path: Path)
    requires Closed(need, ds) && Agree(need, chk, spec)
    ensures RunEntries(GenMethods(need, ds), chk, Gen(need, e), reserved, entries, path) == EntryFindings(ds, spec, e, reserved, entries, path)
    decreases entries, 2, e
  {
    if |entries| > 0 {
      var (k, x) := entries[0];
      assert x < entries[0];
      ShapeCorrect(need, ds, chk, spec, e, x, path + [Key(k)]);
      EntriesCorrect(need, ds, chk, spec, e, reserved, entries[1..], path);
    }
  }

  // The statements of the members from position from on, whose values are all[from..].
  lemma FieldsCorrect(need: Need, ds: seq<Decl>, chk: Checks, spec: Checks, ms: seq<Member>, all: seq<Val>, from: nat, path: Path)
    requires Closed(need, ds) && Agree(need, chk, spec) && from <= |all|
    ensures RunFields(GenMethods(need, ds), chk, GenFields(need, ms, from), all, path) == MemberFindings(ds, spec, ms, all[from..], path)
    decreases all, 2, |ms|
  {
    var methods := GenMethods(need, ds);
    if |ms| == 0 {
    } else if from == |all| {
      BeyondFields(need, methods, chk, ms, all, from, path);
    } else {
      var x := all[from];
      var fs := GenFields(need, ms[1..], from + 1);
      var m := ms[0];
      FieldsCorrect(need, ds, chk, spec, ms[1..], all, from + 1, path);
      assert all[from..][1..] == all[from + 1..] && all[from..][0] == x;
      if !m.optional { ShapeCorrect(need, ds, chk, spec, m.shape, x, path + [m.step]); }
      else if x.Present? { assert x.v < x; ShapeCorrect(need, ds, chk, spec, m.shape, x.v, path + [m.step]); }
      if Gen(need, m.shape) != [] { assert GenFields(need, ms, from)[1..] == fs; } else { assert GenFields(need, ms, from) == fs; }
    }
  }

  lemma BeyondFields(need: Need, methods: seq<Method>, chk: Checks, ms: seq<Member>, all: seq<Val>, from: nat, path: Path)
    requires from >= |all|
    ensures RunFields(methods, chk, GenFields(need, ms, from), all, path) == []
    decreases |ms|
  {
    if |ms| > 0 {
      BeyondFields(need, methods, chk, ms[1..], all, from + 1, path);
      if Gen(need, ms[0].shape) != [] { assert GenFields(need, ms, from)[1..] == GenFields(need, ms[1..], from + 1); }
      else { assert GenFields(need, ms, from) == GenFields(need, ms[1..], from + 1); }
    }
  }

  lemma DeclCorrect(need: Need, ds: seq<Decl>, chk: Checks, spec: Checks, d: nat, v: Val, path: Path)
    requires Closed(need, ds) && Agree(need, chk, spec) && d < |ds|
    ensures RunMethod(GenMethods(need, ds), chk, GenMethod(need, ds[d]), v, path) == DeclFindings(ds, spec, ds[d], v, path)
    decreases v, 3
  {
    var ms := GenMethods(need, ds);
    SitesAgree(ds[d].after, need, chk, spec, v, path);
    match ds[d].body
    case Alias(s) => ShapeCorrect(need, ds, chk, spec, s, v, path);
    case Object(members, reserved, additional) =>
      if v.Struct? {
        FieldsCorrect(need, ds, chk, spec, members, v.fields, 0, path);
        assert v.fields[0..] == v.fields;
        if additional.Some? {
          EntriesCorrect(need, ds, chk, spec, additional.value, reserved, v.extra, path);
          if GenExtra(need, reserved, additional).None? { NoEntries(ms, chk, v.extra, path); }
        }
      }
    case Union(vs, inner) =>
      if v.Case? && 0 < v.k <= |vs| { SitesAgree(vs[v.k - 1].sites, need, chk, spec, v, path); ShapeCorrect(need, ds, chk, spec, vs[v.k - 1].shape, v.held, path + inner); }
  }

  // ------------------------------------------------------------------ main theorems

  // What the generated checks of each site report. view gives the Go value checked at a site.
  ghost function Generated(sites: seq<Site>, view: (nat, Val) -> GoModel.GoValue, re: GoModel.GoMatcher, open: Checks): Checks {
    (n: nat, v: Val) =>
      if n < |sites| && sites[n].Constraints? && Lower.Lower(sites[n].t, sites[n].c).Ok?
      then Here(GoModel.ReportsAll(Lower.Lower(sites[n].t, sites[n].c).value, view(n, v), re))
      else open(n, v)
  }

  ghost predicate Lowered(sites: seq<Site>) {
    forall n | 0 <= n < |sites| && sites[n].Constraints? :: Lower.Lower(sites[n].t, sites[n].c).Ok?
  }

  // At every site with constraints, the Go value view encodes the JSON value json. (Types no
  // constraint applies to have no such values; their sites have no constraints.)
  ghost predicate SameValues(sites: seq<Site>, view: (nat, Val) -> GoModel.GoValue, json: (nat, Val) -> Spec.Value) {
    forall n: nat, v: Val | n < |sites| && sites[n].Constraints? && sites[n].t != GoModel.GoOther ::
      GoModel.WellTyped(sites[n].t, view(n, v)) && GoModel.Encodes(sites[n].t, view(n, v), json(n, v))
  }

  lemma NothingDeclared(c: Spec.Constraints, v: Spec.Value, m: Spec.Matcher)
    requires Lower.Lower(GoModel.GoOther, c).Ok?
    ensures Lower.Lower(GoModel.GoOther, c).value == []
    ensures Spec.SpecReports(Spec.Exact, c, v, m) == []
  {
    assert Spec.DeclaredSlots(c) == {};
  }

  lemma ChecksAgree(sites: seq<Site>, need: Need, view: (nat, Val) -> GoModel.GoValue, json: (nat, Val) -> Spec.Value,
                    re: GoModel.GoMatcher, m: Spec.Matcher, open: Checks)
    requires need.live == Live(sites) && Lowered(sites) && SameValues(sites, view, json) && GoModel.RegexFaithful(re, m)
    ensures Agree(need, Generated(sites, view, re, open), Declared(sites, json, m, open))
  {
    forall n: nat, v: Val
      ensures Generated(sites, view, re, open)(n, v) == Declared(sites, json, m, open)(n, v)
      ensures !IsLive(need, n) ==> Declared(sites, json, m, open)(n, v) == []
    {
      if n < |sites| && sites[n].Constraints? {
        if sites[n].t == GoModel.GoOther { NothingDeclared(sites[n].c, json(n, v), m); }
        else { Lower.LowerCorrect(sites[n].t, sites[n].c, view(n, v), json(n, v), re, m); }
      }
    }
  }

  // Every generated ValidateWith method reports exactly the violations of its value.
  lemma ValidationCorrect(sites: seq<Site>, ds: seq<Decl>, view: (nat, Val) -> GoModel.GoValue, json: (nat, Val) -> Spec.Value,
                          re: GoModel.GoMatcher, m: Spec.Matcher, open: Checks, d: nat, v: Val, path: Path)
    requires d < |ds|
    requires Lowered(sites) && SameValues(sites, view, json) && GoModel.RegexFaithful(re, m)
    ensures var ms := GenMethods(Needed(sites, ds), ds);
      RunMethod(ms, Generated(sites, view, re, open), ms[d], v, path)
      == DeclFindings(ds, Declared(sites, json, m, open), ds[d], v, path)
  {
    var need := Needed(sites, ds);
    ChecksAgree(sites, need, view, json, re, m, open);
    DeclCorrect(need, ds, Generated(sites, view, re, open), Declared(sites, json, m, open), d, v, path);
  }

  // The same for members outside a declaration: parameters, bodies, headers, multipart parts.
  // Their sites may be numbered apart from those of the declarations (here: one list of all).
  lemma MembersCorrect(sites: seq<Site>, ds: seq<Decl>, view: (nat, Val) -> GoModel.GoValue, json: (nat, Val) -> Spec.Value,
                       re: GoModel.GoMatcher, m: Spec.Matcher, open: Checks, ms: seq<Member>, fields: seq<Val>, path: Path)
    requires Lowered(sites) && SameValues(sites, view, json) && GoModel.RegexFaithful(re, m)
    ensures var need := Needed(sites, ds);
      RunFields(GenMethods(need, ds), Generated(sites, view, re, open), GenFields(need, ms, 0), fields, path)
      == MemberFindings(ds, Declared(sites, json, m, open), ms, fields, path)
  {
    var need := Needed(sites, ds);
    ChecksAgree(sites, need, view, json, re, m, open);
    FieldsCorrect(need, ds, Generated(sites, view, re, open), Declared(sites, json, m, open), ms, fields, 0, path);
    assert fields[0..] == fields;
  }

  // And for one value of any type: a union variant being selected, a streamed item.
  lemma ValueCorrect(sites: seq<Site>, ds: seq<Decl>, view: (nat, Val) -> GoModel.GoValue, json: (nat, Val) -> Spec.Value,
                     re: GoModel.GoMatcher, m: Spec.Matcher, open: Checks, s: Shape, v: Val, path: Path)
    requires Lowered(sites) && SameValues(sites, view, json) && GoModel.RegexFaithful(re, m)
    ensures var need := Needed(sites, ds);
      Run(GenMethods(need, ds), Generated(sites, view, re, open), Gen(need, s), v, path)
      == Findings(ds, Declared(sites, json, m, open), s, v, path)
  {
    var need := Needed(sites, ds);
    ChecksAgree(sites, need, view, json, re, m, open);
    ShapeCorrect(need, ds, Generated(sites, view, re, open), Declared(sites, json, m, open), s, v, path);
  }

  // What Go's types give: the value at each site with constraints is a value of the site's Go
  // type (an integer in its range, a float that is finite, ...).
  ghost predicate Typed(sites: seq<Site>, view: (nat, Val) -> GoModel.GoValue) {
    forall n: nat, v: Val | n < |sites| && sites[n].Constraints? && sites[n].t != GoModel.GoOther :: GoModel.WellTyped(sites[n].t, view(n, v))
  }

  // So SameValues holds of the JSON that Go writes for the values: it is no assumption beyond Go's
  // types.
  lemma TypedSameValues(sites: seq<Site>, view: (nat, Val) -> GoModel.GoValue)
    requires Typed(sites, view)
    ensures SameValues(sites, view, JsonView(sites, view))
  {
    forall n: nat, v: Val | n < |sites| && sites[n].Constraints? && sites[n].t != GoModel.GoOther
      ensures GoModel.WellTyped(sites[n].t, view(n, v)) && GoModel.Encodes(sites[n].t, view(n, v), JsonView(sites, view)(n, v))
    {
      GoModel.JsonOfEncodes(sites[n].t, view(n, v));
    }
  }

  // The hypothesis SameValues is not empty: every choice of sites has such values.
  lemma SameValuesExist(sites: seq<Site>)
    ensures exists view: (nat, Val) -> GoModel.GoValue, json: (nat, Val) -> Spec.Value :: SameValues(sites, view, json)
  {
    Spec.RoundMonotone(true, 0.0, 0.0);
    forall f32: bool ensures Spec.RoundBinary(f32, 0.0).Fin? { Spec.RoundOverflow(f32, 0.0); }
    var zero: bool -> real := f32 => if Spec.RoundBinary(f32, 0.0).Fin? then Spec.RoundBinary(f32, 0.0).x else 0.0;
    var view: (nat, Val) -> GoModel.GoValue := (n: nat, v: Val) =>
      if n >= |sites| || sites[n].Open? then GoModel.GInt(0)
      else match sites[n].t
        case GoString => GoModel.GString([])
        case GoSlice => GoModel.GSlice(0)
        case GoInt(_) => GoModel.GInt(0)
        case GoFloat(f32) => GoModel.GFloat(zero(f32))
        case _ => GoModel.GBig(0.0);
    var json: (nat, Val) -> Spec.Value := (n: nat, v: Val) =>
      if n >= |sites| || sites[n].Open? then Spec.VNumber(0.0)
      else match sites[n].t
        case GoString => Spec.VString([])
        case GoSlice => Spec.VArray(0)
        case _ => Spec.VNumber(0.0);
    forall n: nat, v: Val | n < |sites| && sites[n].Constraints? && sites[n].t != GoModel.GoOther
      ensures GoModel.WellTyped(sites[n].t, view(n, v)) && GoModel.Encodes(sites[n].t, view(n, v), json(n, v))
    {
      if sites[n].t.GoFloat? { Spec.RoundIdempotent(sites[n].t.f32, 0.0); }
    }
    assert SameValues(sites, view, json);
  }
}
