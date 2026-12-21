// The decisions behind generated unions, and their proofs:
//  - which JSON kinds each variant is tried for (Kinds): KindsSound, SkipIsSafe;
//  - that choosing a variant ends (Layered): LayeredDescends;
//  - which variant is chosen: ChooseCorrect, ChooseOneCorrect;
//  - how the discriminator of each variant is written and read (PlanOf): RoundTrip, ReadsTagged,
//    WritesEveryValue, FallbackDeclares, RoundTripFallback.
module Unions {
  import Spec
  import opened UnionSpec

  // ------------------------------------------------------------------ kinds

  type KindSets = seq<set<Kind>>

  function KindsOf(ks: KindSets, r: Reader): set<Kind> {
    match r
    case Codec(_, kinds) => kinds
    case Nullable(i) => {KNull} + KindsOf(ks, i)
    case Named(d) => if d < |ks| then ks[d] else {}
  }

  function KindsOfAny(ks: KindSets, rs: seq<Reader>): (s: set<Kind>)
    ensures forall i | 0 <= i < |rs| :: KindsOf(ks, rs[i]) <= s
  {
    if |rs| == 0 then {} else
      var rest := KindsOfAny(ks, rs[1..]);
      assert forall i | 1 <= i < |rs| :: rs[i] == rs[1..][i - 1];
      KindsOf(ks, rs[0]) + rest
  }

  function KindsOfDecl(ks: KindSets, d: ReaderDecl): set<Kind> {
    match d
    case Single(r) => KindsOf(ks, r)
    case AnyOf(vs) => KindsOfAny(ks, vs)
  }

  ghost predicate KindsClosed(ks: KindSets, ds: seq<ReaderDecl>) {
    |ks| == |ds| && forall d | 0 <= d < |ds| :: KindsOfDecl(ks, ds[d]) <= ks[d]
  }

  const AllKinds: set<Kind> := {KObject, KArray, KString, KNumber, KBool, KNull}

  function Missing(ks: KindSets): nat {
    if |ks| == 0 then 0 else |AllKinds - ks[0]| + Missing(ks[1..])
  }

  function Grow(ks: KindSets, ds: seq<ReaderDecl>): (next: KindSets)
    requires |ks| == |ds|
    ensures |next| == |ds| && forall d | 0 <= d < |ds| :: next[d] == ks[d] + KindsOfDecl(ks, ds[d])
  {
    seq(|ds|, d requires 0 <= d < |ds| => ks[d] + KindsOfDecl(ks, ds[d]))
  }

  lemma GrowDecreases(a: KindSets, b: KindSets)
    requires |a| == |b| && forall i | 0 <= i < |a| :: a[i] <= b[i]
    ensures Missing(b) <= Missing(a)
    ensures a != b ==> Missing(b) < Missing(a)
  {
    if |a| > 0 {
      GrowDecreases(a[1..], b[1..]);
      var x, y := AllKinds - a[0], AllKinds - b[0];
      assert y <= x;
      SubsetSize(y, x);
      if a != b && a[0] == b[0] { assert a == [a[0]] + a[1..] && b == [b[0]] + b[1..]; }
      if a[0] != b[0] {
        var k :| k in b[0] && k !in a[0];
        InAll(k);
        assert k in x && k !in y;
      }
    }
  }

  lemma InAll(k: Kind)
    ensures k in AllKinds
  {}

  lemma SubsetSize(a: set<Kind>, b: set<Kind>)
    requires a <= b
    ensures |a| <= |b| && (a != b ==> |a| < |b|)
  {
    assert b == a + (b - a);
    if a != b { var k :| k in b && k !in a; assert k in b - a; }
  }

  function Settle(ks: KindSets, ds: seq<ReaderDecl>): (r: KindSets)
    requires |ks| == |ds|
    ensures KindsClosed(r, ds)
    decreases Missing(ks)
  {
    var next := Grow(ks, ds);
    if next == ks then ks
    else
      GrowDecreases(ks, next);
      Settle(next, ds)
  }

  // The kinds each declaration can decode.
  function Kinds(ds: seq<ReaderDecl>): (ks: KindSets)
    ensures KindsClosed(ks, ds)
  {
    Settle(seq(|ds|, d => {}), ds)
  }

  ghost predicate AllKindsHold(ds: seq<ReaderDecl>, codecs: Reads) {
    forall d | 0 <= d < |ds| ::
      match ds[d]
      case Single(r) => KindsHold(codecs, r)
      case AnyOf(vs) => forall i | 0 <= i < |vs| :: KindsHold(codecs, vs[i])
  }

  // A type decodes only values of its kinds.
  lemma KindsSound(ds: seq<ReaderDecl>, codecs: Reads, r: Reader, j: Json, depth: nat)
    requires AllKindsHold(ds, codecs) && KindsHold(codecs, r)
    requires Decodes(ds, codecs, r, j, depth)
    ensures KindOf(j) in KindsOf(Kinds(ds), r)
    decreases depth, r
  {
    var ks := Kinds(ds);
    match r
    case Codec(id, kinds) => assert codecs(id, j);
    case Nullable(i) => if !j.JNull? { KindsSound(ds, codecs, i, j, depth); }
    case Named(d) =>
      assert KindsOfDecl(ks, ds[d]) <= ks[d];
      match ds[d]
      case Single(s) => KindsSound(ds, codecs, s, j, depth - 1);
      case AnyOf(vs) =>
        var i: nat :| i < |vs| && Decodes(ds, codecs, vs[i], j, depth - 1);
        KindsSound(ds, codecs, vs[i], j, depth - 1);
        assert KindsOf(ks, vs[i]) <= KindsOfAny(ks, vs);
  }

  // ------------------------------------------------------------------ recursion

  // The named types read for the same JSON value.
  function Target(r: Reader): Option<nat> {
    match r
    case Codec(_, _) => Spec.None
    case Nullable(i) => Target(i)
    case Named(d) => Spec.Some(d)
  }

  predicate Below(done: seq<nat>, r: Reader, bound: nat) {
    Target(r).Some? ==> Target(r).value < |done| && done[Target(r).value] < bound
  }

  predicate DeclBelow(done: seq<nat>, d: ReaderDecl, bound: nat) {
    match d
    case Single(r) => Below(done, r, bound)
    case AnyOf(vs) => forall i | 0 <= i < |vs| :: Below(done, vs[i], bound)
  }

  // Every type reads the same value only with types of a lower layer, so decoding ends.
  ghost predicate Descends(ls: seq<nat>, ds: seq<ReaderDecl>) {
    |ls| == |ds| && forall d | 0 <= d < |ds| :: DeclBelow(ls, ds[d], ls[d])
  }

  // ls[d] > limit: not placed yet.
  function Place(ds: seq<ReaderDecl>, ls: seq<nat>, layer: nat, limit: nat): (next: seq<nat>)
    requires |ls| == |ds|
    ensures |next| == |ds|
  {
    seq(|ds|, d requires 0 <= d < |ds| => if ls[d] > limit && DeclBelow(ls, ds[d], layer) then layer else ls[d])
  }

  function Layer(ds: seq<ReaderDecl>, ls: seq<nat>, layer: nat, limit: nat): (r: seq<nat>)
    requires |ls| == |ds|
    ensures |r| == |ds|
    decreases limit - layer
  {
    if layer >= limit then ls else Layer(ds, Place(ds, ls, layer, limit), layer + 1, limit)
  }

  // Checked on the result, so the search itself needs no proof.
  function Layered(ds: seq<ReaderDecl>): (r: Option<seq<nat>>)
    ensures r.Some? ==> Descends(r.value, ds)
  {
    var limit := |ds| + 1;
    var ls := Layer(ds, seq(|ds|, d => limit + 1), 0, limit);
    if forall d | 0 <= d < |ds| :: DeclBelow(ls, ds[d], ls[d]) then Spec.Some(ls) else Spec.None
  }

  // The declarations that no layer holds: those on, or leading to, a cycle.
  function Cyclic(ds: seq<ReaderDecl>): seq<bool> {
    var limit := |ds| + 1;
    var ls := Layer(ds, seq(|ds|, d => limit + 1), 0, limit);
    seq(|ds|, d requires 0 <= d < |ds| => !DeclBelow(ls, ds[d], ls[d]))
  }

  lemma LayeredDescends(ds: seq<ReaderDecl>, d: nat, i: nat)
    requires Layered(ds).Some? && d < |ds| && ds[d].AnyOf? && i < |ds[d].variants| && Target(ds[d].variants[i]).Some?
    ensures var ls := Layered(ds).value; var t := Target(ds[d].variants[i]).value; t < |ls| && ls[t] < ls[d]
  {
    assert Below(Layered(ds).value, ds[d].variants[i], Layered(ds).value[d]);
  }

  // ------------------------------------------------------------------ choosing a variant

  // Variants skipped because of the kind of the value would have failed.
  ghost predicate SkipIsSafe(os: seq<Outcome>, skip: seq<bool>) {
    |skip| == |os| && forall i | 0 <= i < |os| :: skip[i] ==> os[i].Fails?
  }

  lemma SkippedFails(ds: seq<ReaderDecl>, codecs: Reads, r: Reader, j: Json, depth: nat)
    requires AllKindsHold(ds, codecs) && KindsHold(codecs, r)
    requires KindOf(j) !in KindsOf(Kinds(ds), r)
    ensures !Decodes(ds, codecs, r, j, depth)
  {
    if Decodes(ds, codecs, r, j, depth) { KindsSound(ds, codecs, r, j, depth); }
  }

  ghost predicate FirstBefore(os: seq<Outcome>, i: nat, o: Outcome, r: Option<nat>) {
    i <= |os|
    && if r.Some? then r.value < i && First(os, r.value, o) else forall k | 0 <= k < i :: os[k] != o
  }

  lemma LoopCorrect(os: seq<Outcome>, skip: seq<bool>, i: nat, valid: Option<nat>, invalid: Option<nat>)
    requires SkipIsSafe(os, skip) && FirstBefore(os, i, Valid, valid) && FirstBefore(os, i, Invalid, invalid)
    requires forall k | 0 <= k < i :: os[k] != Exact
    ensures MustChoose(os, DecodeUnion(os, skip, i, valid, invalid))
    decreases |os| - i
  {
    if i < |os| {
      if skip[i] || os[i].Fails? { LoopCorrect(os, skip, i + 1, valid, invalid); }
      else if os[i].Invalid? { LoopCorrect(os, skip, i + 1, valid, if invalid.None? then Spec.Some(i) else invalid); }
      else if os[i].Valid? { LoopCorrect(os, skip, i + 1, if valid.None? then Spec.Some(i) else valid, invalid); }
      else { assert First(os, i, Exact); }
    }
  }

  // tsgo.DecodeUnion chooses the variant that must be chosen.
  lemma ChooseCorrect(os: seq<Outcome>, skip: seq<bool>)
    requires SkipIsSafe(os, skip)
    ensures MustChoose(os, DecodeUnion(os, skip, 0, Spec.None, Spec.None))
  {
    LoopCorrect(os, skip, 0, Spec.None, Spec.None);
  }

  ghost predicate Counted(os: seq<Outcome>, i: nat, accepted: nat, valid: Option<nat>) {
    i <= |os|
    && (accepted == 0 ==> valid.None? && forall k | 0 <= k < i :: !IsValid(os[k]))
    && (accepted > 0 ==> valid.Some? && valid.value < i && IsValid(os[valid.value]))
    && (accepted == 1 ==> forall k | 0 <= k < i && k != valid.value :: !IsValid(os[k]))
    && (accepted > 1 ==> exists a, b | 0 <= a < b < i :: IsValid(os[a]) && IsValid(os[b]))
  }

  lemma OneLoopCorrect(os: seq<Outcome>, skip: seq<bool>, i: nat, accepted: nat, valid: Option<nat>, invalid: Option<nat>)
    requires SkipIsSafe(os, skip) && Counted(os, i, accepted, valid) && FirstBefore(os, i, Invalid, invalid)
    ensures MustChooseOne(os, DecodeOneOf(os, skip, i, accepted, valid, invalid))
    decreases |os| - i
  {
    if i < |os| {
      if skip[i] || os[i].Fails? { OneLoopCorrect(os, skip, i + 1, accepted, valid, invalid); }
      else if os[i].Invalid? { OneLoopCorrect(os, skip, i + 1, accepted, valid, if invalid.None? then Spec.Some(i) else invalid); }
      else {
        if accepted == 1 { assert IsValid(os[valid.value]) && IsValid(os[i]); }
        OneLoopCorrect(os, skip, i + 1, accepted + 1, if valid.None? then Spec.Some(i) else valid, invalid);
      }
    }
  }

  // tsgo.DecodeOneOfUnion accepts a value only when exactly one variant is valid for it.
  lemma ChooseOneCorrect(os: seq<Outcome>, skip: seq<bool>)
    requires SkipIsSafe(os, skip)
    ensures MustChooseOne(os, DecodeOneOf(os, skip, 0, 0, Spec.None, Spec.None))
  {
    OneLoopCorrect(os, skip, 0, 0, Spec.None, Spec.None);
  }

  // The variants that generated code skips for the JSON value j: those whose kinds (Kinds) do
  // not include the kind of j.
  function Skips(ks: KindSets, vs: seq<Reader>, j: Json): seq<bool> {
    seq(|vs|, i requires 0 <= i < |vs| => KindOf(j) !in KindsOf(ks, vs[i]))
  }

  // The choice of a variant for the skips that generated code computes. os: the outcome of
  // trying each variant of union d on j, where a variant that does not decode j fails.
  lemma UnionChoice(ds: seq<ReaderDecl>, codecs: Reads, d: nat, j: Json, depth: nat, os: seq<Outcome>)
    requires AllKindsHold(ds, codecs) && d < |ds| && ds[d].AnyOf?
    requires |os| == |ds[d].variants|
    requires forall i | 0 <= i < |os| :: !Decodes(ds, codecs, ds[d].variants[i], j, depth) ==> os[i].Fails?
    ensures MustChoose(os, DecodeUnion(os, Skips(Kinds(ds), ds[d].variants, j), 0, Spec.None, Spec.None))
    ensures MustChooseOne(os, DecodeOneOf(os, Skips(Kinds(ds), ds[d].variants, j), 0, 0, Spec.None, Spec.None))
  {
    var vs := ds[d].variants;
    var skip := Skips(Kinds(ds), vs, j);
    forall i | 0 <= i < |os| && skip[i] ensures os[i].Fails? {
      SkippedFails(ds, codecs, vs[i], j, depth);
    }
    ChooseCorrect(os, skip);
    ChooseOneCorrect(os, skip);
  }

  // ------------------------------------------------------------------ discriminators

  // What is known about the discriminator in every object of a type.
  datatype Use = IsConstant(value: string) | IsVariable | IsAbsent(open: bool) | Differs | IsNoObject

  function Join(a: Use, b: Use): Use {
    if a == b then a
    else if a.IsNoObject? || b.IsNoObject? then IsNoObject
    else if a.Differs? || b.Differs? || a.IsAbsent? != b.IsAbsent? then Differs
    else if a.IsAbsent? then IsAbsent(true)
    else IsVariable
  }

  function UseOf(l: Layout): Use
    decreases l, 0
  {
    match l
    case Constant(v) => IsConstant(v)
    case Variable => IsVariable
    case Undeclared(open) => IsAbsent(open)
    case Choice(of) => UseOfAll(of)
    case NoObject => IsNoObject
  }

  function UseOfAll(ls: seq<Layout>): Use
    decreases ls, 1
  {
    if |ls| == 0 then IsNoObject
    else if |ls| == 1 then UseOf(ls[0])
    else Join(UseOf(ls[0]), UseOfAll(ls[1..]))
  }

  // What a use says of one object.
  ghost predicate Says(u: Use, prop: string, o: Object) {
    match u
    case IsConstant(v) => Get(o, prop) == Spec.Some(JString(v))
    case IsAbsent(open) => open || !Has(o, prop)
    case _ => true
  }

  lemma UseSound(l: Layout, prop: string, o: Object)
    requires Encoding(l, prop, o)
    ensures Says(UseOf(l), prop, o)
    decreases l, 0
  {
    if l.Choice? {
      var i :| 0 <= i < |l.of| && Encoding(l.of[i], prop, o);
      UseOfAllSound(l.of, i, prop, o);
    }
  }

  lemma UseOfAllSound(ls: seq<Layout>, i: nat, prop: string, o: Object)
    requires i < |ls| && Encoding(ls[i], prop, o)
    ensures Says(UseOfAll(ls), prop, o)
    decreases ls, 1
  {
    if i == 0 { UseSound(ls[0], prop, o); } else { UseOfAllSound(ls[1..], i - 1, prop, o); }
  }

  // The decoder of a type with a constant or variable discriminator declares it; that of a type
  // without one does not.
  lemma UseDeclares(l: Layout)
    ensures UseOf(l).IsConstant? || UseOf(l).IsVariable? ==> DeclaresIn(l)
    ensures UseOf(l).IsAbsent? ==> LacksIt(l)
    decreases l, 0
  {
    if l.Choice? && |l.of| > 0 { UseOfAllDeclares(l.of); }
  }

  lemma UseOfAllDeclares(ls: seq<Layout>)
    requires |ls| > 0
    ensures UseOfAll(ls).IsConstant? || UseOfAll(ls).IsVariable? ==> forall i | 0 <= i < |ls| :: DeclaresIn(ls[i])
    ensures UseOfAll(ls).IsAbsent? ==> forall i | 0 <= i < |ls| :: LacksIt(ls[i])
    decreases ls, 1
  {
    UseDeclares(ls[0]);
    if |ls| > 1 {
      UseOfAllDeclares(ls[1..]);
      assert forall i | 1 <= i < |ls| :: ls[i] == ls[1..][i - 1];
    }
  }

  // Why a union cannot be generated. variant is an index (the fallback: the number of tags).
  datatype Problem =
    | SameNames                     // the discriminator and the envelope property are the same
    | DuplicateTag(variant: nat)
    | WrongConstant(variant: nat)   // the variant's own literal is not its tag
    | SomeDeclare(variant: nat)     // only some types of the variant declare the discriminator
    | NotAnObject(variant: nat)
    | TagLost(variant: nat)         // a fallback that cannot hold the tag it was read with

  datatype Planned = Planned(union: Union) | Rejected(problem: Problem)

  datatype WriteResult = Writes(w: Write) | Bad(problem: Problem)

  function WriteOf(tag: string, l: Layout, k: nat): WriteResult {
    match UseOf(l)
    case IsConstant(v) => if v == tag then Writes(AsIs) else Bad(WrongConstant(k))
    case IsVariable => Writes(Checked)
    case IsAbsent(open) => Writes(Added(open))
    case Differs => Bad(SomeDeclare(k))
    case IsNoObject => Bad(NotAnObject(k))
  }

  datatype WritesResult = AllWrites(ws: seq<Write>) | AnyBad(problem: Problem)

  function WritesOf(tags: seq<string>, ls: seq<Layout>, k: nat): (r: WritesResult)
    requires k <= |tags| == |ls|
    ensures r.AllWrites? ==> |r.ws| == |tags| - k && forall i | k <= i < |tags| :: WriteOf(tags[i], ls[i], i) == Writes(r.ws[i - k])
    decreases |tags| - k
  {
    if k == |tags| then AllWrites([])
    else
      match WriteOf(tags[k], ls[k], k)
      case Bad(p) => AnyBad(p)
      case Writes(w) =>
        var rest := WritesOf(tags, ls, k + 1);
        if rest.AnyBad? then rest else AllWrites([w] + rest.ws)
  }

  // The first tag that also comes earlier.
  function Duplicate(tags: seq<string>, k: nat): (r: Option<nat>)
    requires k <= |tags|
    ensures r.None? ==> forall i, j | 0 <= i < j < |tags| && k <= j :: tags[i] != tags[j]
    decreases |tags| - k
  {
    if k == |tags| then Spec.None else if tags[k] in tags[..k] then Spec.Some(k)
    else
      assert forall i | 0 <= i < k :: tags[i] == tags[..k][i];
      Duplicate(tags, k + 1)
  }

  // Envelopes hold any JSON, so the layouts matter only without one. A fallback needs a
  // variable discriminator: the tag it was read with is written back.
  function PlanOf(prop: string, envelope: Option<string>, tags: seq<string>, ls: seq<Layout>, fallback: Option<Layout>): (r: Planned)
    requires |ls| == |tags|
    ensures r.Planned? ==> |r.union.writes| == |tags|
  {
    var dup := Duplicate(tags, 0);
    if dup.Some? then Rejected(DuplicateTag(dup.value))
    else if envelope.Some? then
      if envelope.value == prop then Rejected(SameNames)
      else if fallback.Some? then Rejected(TagLost(|tags|))
      else Planned(Union(prop, envelope, tags, seq(|tags|, i => AsIs), false))
    else
      var ws := WritesOf(tags, ls, 0);
      if ws.AnyBad? then Rejected(ws.problem)
      else if fallback.Some? && !UseOf(fallback.value).IsVariable? then Rejected(TagLost(|tags|))
      else Planned(Union(prop, envelope, tags, ws.ws, fallback.Some?))
  }

  // MarshalJSON can fail for variant k (an invalid discriminator); Validate then reports it.
  predicate MayFail(u: Union, k: nat) {
    u.envelope.None? && (k >= |u.writes| || u.writes[k].Checked? || (u.writes[k].Added? && u.writes[k].mayHave))
  }

  // ------------------------------------------------------------------ facts about objects

  lemma GetHas(o: Object, name: string)
    ensures Get(o, name).Some? <==> Has(o, name)
  {
    if |o| > 0 {
      GetHas(o[1..], name);
      if Has(o[1..], name) { var i :| 0 <= i < |o[1..]| && o[1..][i].0 == name; assert o[i + 1].0 == name; }
      if Has(o, name) && o[0].0 != name { var i :| 0 <= i < |o| && o[i].0 == name; assert o[1..][i - 1].0 == name; }
    }
  }

  lemma WithoutAbsent(o: Object, name: string)
    requires !Has(o, name)
    ensures Without(o, name) == o
  {
    if |o| > 0 {
      assert o[0].0 != name;
      if Has(o[1..], name) { var i :| 0 <= i < |o[1..]| && o[1..][i].0 == name; assert o[i + 1].0 == name; assert false; }
      WithoutAbsent(o[1..], name);
      assert o == [o[0]] + o[1..];
    }
  }

  // Removing a member keeps the others.
  lemma WithoutKeeps(o: Object, name: string, other: string)
    ensures Get(Without(o, name), other) == if other == name then Spec.None else Get(o, other)
  {
    if |o| > 0 {
      WithoutKeeps(o[1..], name, other);
      if o[0].0 != name { assert Without(o, name)[1..] == Without(o[1..], name); }
      else { assert Without(o, name) == Without(o[1..], name); }
    }
  }

  lemma AddedMember(o: Object, name: string, v: Json)
    requires UniqueKeys(o) && !Has(o, name)
    ensures var w := [(name, v)] + o; UniqueKeys(w) && Get(w, name) == Spec.Some(v) && Without(w, name) == o
  {
    var w := [(name, v)] + o;
    assert w[1..] == o;
    WithoutAbsent(o, name);
    forall i, j | 0 <= i < j < |w| ensures w[i].0 != w[j].0 {
      if i == 0 { assert w[j] == o[j - 1]; } else { assert w[i] == o[i - 1] && w[j] == o[j - 1]; }
    }
  }

  lemma IndexOf(tags: seq<string>, k: nat)
    requires k < |tags| && Duplicate(tags, 0).None?
    ensures Index(tags, tags[k]) == k
  {}

  // ------------------------------------------------------------------ theorems

  // What MarshalJSON writes for a variant is an object with unique names, and UnmarshalJSON reads
  // it as the same variant, from the same JSON.
  lemma RoundTrip(prop: string, envelope: Option<string>, tags: seq<string>, ls: seq<Layout>, fallback: Option<Layout>, k: nat, b: Json)
    requires |ls| == |tags| && k < |tags| && PlanOf(prop, envelope, tags, ls, fallback).Planned?
    requires envelope.None? ==> b.JObject? && Encoding(ls[k], prop, b.members)
    ensures var u := PlanOf(prop, envelope, tags, ls, fallback).union;
      Marshal(u, k, b).Ok? ==> Marshal(u, k, b).value.JObject? && UniqueKeys(Marshal(u, k, b).value.members)
                               && Unmarshal(u, Marshal(u, k, b).value) == Ok((k, b))
  {
    var u := PlanOf(prop, envelope, tags, ls, fallback).union;
    IndexOf(tags, k);
    if envelope.Some? {
      var w := [(prop, JString(tags[k])), (envelope.value, b)];
      assert Get(w, prop) == Spec.Some(JString(tags[k]));
      assert w[1..][0] == (envelope.value, b);
      assert Get(w, envelope.value) == Spec.Some(b);
    } else {
      UseSound(ls[k], prop, b.members);
      assert WriteOf(tags[k], ls[k], k) == Writes(u.writes[k]);
      if u.writes[k].Added? && !Has(b.members, prop) { AddedMember(b.members, prop, JString(tags[k])); }
    }
  }

  // MarshalJSON writes every value of a variant, unless MayFail.
  lemma WritesEveryValue(prop: string, envelope: Option<string>, tags: seq<string>, ls: seq<Layout>, fallback: Option<Layout>, k: nat, b: Json)
    requires |ls| == |tags| && k < |tags| && PlanOf(prop, envelope, tags, ls, fallback).Planned?
    requires envelope.None? ==> b.JObject? && Encoding(ls[k], prop, b.members)
    requires !MayFail(PlanOf(prop, envelope, tags, ls, fallback).union, k)
    ensures Marshal(PlanOf(prop, envelope, tags, ls, fallback).union, k, b).Ok?
  {}

  // Every object with the tag of a variant is read as that variant. Without an envelope its codec
  // gets every member, and the discriminator exactly when the variant declares it.
  lemma ReadsTagged(prop: string, tags: seq<string>, ls: seq<Layout>, fallback: Option<Layout>, k: nat, o: Object, name: string)
    requires |ls| == |tags| && k < |tags| && PlanOf(prop, Spec.None, tags, ls, fallback).Planned?
    requires UniqueKeys(o) && Get(o, prop) == Spec.Some(JString(tags[k]))
    ensures var r := Unmarshal(PlanOf(prop, Spec.None, tags, ls, fallback).union, JObject(o));
      && r.Ok? && r.value.0 == k && r.value.1.JObject?
      && (name != prop ==> Get(r.value.1.members, name) == Get(o, name))
      && (DeclaresIn(ls[k]) || LacksIt(ls[k]))
      && (LacksIt(ls[k]) && !DeclaresIn(ls[k]) ==> !Has(r.value.1.members, prop))
      && (DeclaresIn(ls[k]) && !LacksIt(ls[k]) ==> r.value.1.members == o)
  {
    var u := PlanOf(prop, Spec.None, tags, ls, fallback).union;
    IndexOf(tags, k);
    UseDeclares(ls[k]);
    assert WriteOf(tags[k], ls[k], k) == Writes(u.writes[k]);
    WithoutKeeps(o, prop, name);
    WithoutKeeps(o, prop, prop);
    GetHas(Without(o, prop), prop);
  }

  // A fallback declares the discriminator, so its decoder gets the tag it must write back.
  lemma FallbackDeclares(prop: string, envelope: Option<string>, tags: seq<string>, ls: seq<Layout>, fallback: Layout)
    requires |ls| == |tags| && PlanOf(prop, envelope, tags, ls, Spec.Some(fallback)).Planned?
    ensures DeclaresIn(fallback)
  {
    UseDeclares(fallback);
  }

  // Other tags are errors, or read as the fallback and written back as they are.
  lemma RoundTripFallback(prop: string, envelope: Option<string>, tags: seq<string>, ls: seq<Layout>, fallback: Option<Layout>, o: Object, tag: string)
    requires |ls| == |tags| && PlanOf(prop, envelope, tags, ls, fallback).Planned?
    requires UniqueKeys(o) && Get(o, prop) == Spec.Some(JString(tag)) && tag !in tags
    ensures var u := PlanOf(prop, envelope, tags, ls, fallback).union;
      if fallback.None? then Unmarshal(u, JObject(o)).Err?
      else Unmarshal(u, JObject(o)) == Ok((|tags|, JObject(o))) && Marshal(u, |tags|, JObject(o)) == Ok(JObject(o))
  {}
}
