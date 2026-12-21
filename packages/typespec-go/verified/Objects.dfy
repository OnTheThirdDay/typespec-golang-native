// The proven generator of MarshalJSON and UnmarshalJSON bodies (Gen), and the proofs: reading
// gives exactly the specified value (DecodeCorrect), and writing keeps every value (RoundTrip).
module Objects {
  import Spec
  import U = UnionSpec
  import opened ObjectSpec

  // ------------------------------------------------------------------ the generator

  function ReadProp(p: Prop, field: nat): Read {
    match p.content
    case Never => ReadNever(p.name)
    case Constant(n, want) => ReadLiteral(p.name, n, want)
    case Holds(t) => if p.optional then ReadOptional(p.name, field, t) else ReadRequired(p.name, field, t)
  }

  function ReadProps(ps: seq<Prop>, from: nat): seq<Read>
    requires from <= |ps|
    decreases |ps| - from
  {
    if from == |ps| then [] else [ReadProp(ps[from], from)] + ReadProps(ps, from + 1)
  }

  function ReadRest(extra: Extra, ignored: seq<string>): seq<Read> {
    (if ignored == [] then [] else [Ignore(ignored)])
    + (if extra.Kept? then [ReadAdditional(extra.elem)] else [])
    + [Finish(extra.Refused?)]
  }

  function WriteProp(p: Prop, field: nat, response: bool): seq<Write> {
    match p.content
    case Never => []
    case Constant(n, want) => [WriteLiteral(p.name, n, want)]
    case Holds(t) =>
      if !p.optional then [WriteField(p.name, field, t)]
      else if response && p.respondNull then [WriteOptionalOrNull(p.name, field, t)]
      else [WriteOptionalField(p.name, field, t)]
  }

  function WriteProps(ps: seq<Prop>, from: nat, response: bool): seq<Write>
    requires from <= |ps|
    decreases |ps| - from
  {
    if from == |ps| then [] else WriteProp(ps[from], from, response) + WriteProps(ps, from + 1, response)
  }

  // response: the encoding of responses, which writes some unset properties as null.
  function GenDecl(d: Decl, response: bool): Method {
    match d
    case List(e) => ListMethod(e)
    case Object(ps, extra, ignored) =>
      ObjectMethod(|ps|,
        ReadProps(ps, 0) + ReadRest(extra, ignored),
        WriteProps(ps, 0, response)
        + (if extra.Kept? then [WriteAdditional(extra.elem, seq(|ps|, i requires 0 <= i < |ps| => ps[i].name) + ignored)] else []))
  }

  function Gen(ds: seq<Decl>, response: bool): seq<Method> {
    seq(|ds|, d requires 0 <= d < |ds| => GenDecl(ds[d], response))
  }

  // Two properties with the same JSON name: one value would be read into both, and both be
  // written. None: there are none.
  function SameName(ps: seq<Prop>): (r: Option<(nat, nat)>)
    ensures r.None? <==> DistinctProps(ps)
    ensures r.Some? ==> r.value.0 < r.value.1 < |ps| && ps[r.value.0].name == ps[r.value.1].name
  {
    SameNameFrom(ps, 0)
  }

  function SameNameFrom(ps: seq<Prop>, i: nat): (r: Option<(nat, nat)>)
    requires i <= |ps|
    ensures r.None? <==> forall a, b | i <= a < b < |ps| :: ps[a].name != ps[b].name
    ensures r.Some? ==> r.value.0 < r.value.1 < |ps| && ps[r.value.0].name == ps[r.value.1].name
    decreases |ps| - i
  {
    if i == |ps| then Spec.None
    else
      var k := NameAt(ps, ps[i].name, i + 1);
      if k < |ps| then Spec.Some((i, k)) else SameNameFrom(ps, i + 1)
  }

  // The first property with the name from k on, or |ps|.
  function NameAt(ps: seq<Prop>, name: string, k: nat): (r: nat)
    requires k <= |ps|
    ensures k <= r <= |ps| && (r < |ps| ==> ps[r].name == name) && forall i | k <= i < r :: ps[i].name != name
    decreases |ps| - k
  {
    if k == |ps| || ps[k].name == name then k else NameAt(ps, name, k + 1)
  }

  predicate DistinctProps(ps: seq<Prop>) { forall i, j | 0 <= i < j < |ps| :: ps[i].name != ps[j].name }

  // What the proofs of writing need of a declaration. The emitter reports the others.
  predicate Writable(d: Decl) {
    d.Object? ==>
      (DistinctProps(d.props)
       && forall i | 0 <= i < |d.props| :: d.props[i].respondNull ==> d.props[i].optional && d.props[i].content.Holds? && d.props[i].content.t.OrNull?)
  }

  predicate AllWritable(ds: seq<Decl>) { forall d | 0 <= d < |ds| :: Writable(ds[d]) }

  // The type of a property in a merge patch: null removes an optional property.
  function PatchType(optional: bool, t: Type): Type {
    if optional && !t.OrNull? then OrNull(t) else t
  }

  // ------------------------------------------------------------------ reading

  // Decoding with the generated methods gives the specified value, or fails exactly where there
  // is none.
  lemma DecodeCorrect(ds: seq<Decl>, response: bool, env: Env, t: Type, j: Json)
    ensures Decode(Gen(ds, response), env, t, j) == Meaning(ds, env, t, j)
    decreases j, 1, t
  {
    match t
    case Leaf(_) =>
    case Named(d) => if d < |ds| { UnmarshalCorrect(ds, response, env, ds[d], j); }
    case Items(e) => if j.JArray? { ItemsCorrect(ds, response, env, e, j.items); }
    case Entries(e) => if j.JObject? { EntriesCorrect(ds, response, env, e, j.members, {}); }
    case OrNull(i) => DecodeCorrect(ds, response, env, i, j);
  }

  lemma ItemsCorrect(ds: seq<Decl>, response: bool, env: Env, e: Type, js: seq<Json>)
    ensures DecodeItems(Gen(ds, response), env, e, js) == ItemsMeaning(ds, env, e, js)
    decreases js, 0
  {
    if |js| > 0 {
      DecodeCorrect(ds, response, env, e, js[0]);
      ItemsCorrect(ds, response, env, e, js[1..]);
    }
  }

  lemma EntriesCorrect(ds: seq<Decl>, response: bool, env: Env, e: Type, ms: Object, skip: set<string>)
    ensures DecodeEntries(Gen(ds, response), env, e, ms, skip) == EntriesMeaning(ds, env, e, ms, skip)
    decreases ms, 0
  {
    if |ms| > 0 {
      assert ms[0].1 < ms[0];
      DecodeCorrect(ds, response, env, e, ms[0].1);
      EntriesCorrect(ds, response, env, e, ms[1..], skip);
    }
  }

  // The skipped names only matter where they occur.
  lemma SkipSame(ds: seq<Decl>, env: Env, e: Type, ms: Object, a: set<string>, b: set<string>)
    requires forall i | 0 <= i < |ms| :: ms[i].0 in a <==> ms[i].0 in b
    ensures EntriesMeaning(ds, env, e, ms, a) == EntriesMeaning(ds, env, e, ms, b)
  {
    if |ms| > 0 {
      forall i | 0 <= i < |ms[1..]| ensures ms[1..][i].0 in a <==> ms[1..][i].0 in b { assert ms[1..][i] == ms[i + 1]; }
      SkipSame(ds, env, e, ms[1..], a, b);
    }
  }

  lemma RunAppend(gen: seq<Method>, env: Env, a: seq<Read>, b: seq<Read>, r: Reader)
    ensures RunReads(gen, env, a + b, r) == RunReads(gen, env, b, RunReads(gen, env, a, r))
    decreases |a|
  {
    if |a| == 0 { assert a + b == b; }
    else {
      assert (a + b)[0] == a[0] && (a + b)[1..] == a[1..] + b;
      RunAppend(gen, env, a[1..], b, RunRead(gen, env, a[0], r));
    }
  }

  lemma FailedStays(gen: seq<Method>, env: Env, rs: seq<Read>, r: Reader)
    requires r.failed
    ensures RunReads(gen, env, rs, r).failed
    decreases |rs|
  {
    if |rs| > 0 { FailedStays(gen, env, rs[1..], RunRead(gen, env, rs[0], r)); }
  }

  // The consumed members are those with the names.
  predicate Consumed(r: Reader, names: set<string>) {
    forall i | 0 <= i < |r.ms| :: r.ms[i].0 in r.consumed <==> r.ms[i].0 in names
  }

  function NamesUpTo(ps: seq<Prop>, n: nat): set<string>
    requires n <= |ps|
  {
    set i | 0 <= i < n :: ps[i].name
  }

  lemma GetHas(ms: Object, name: string)
    ensures U.Get(ms, name).Some? <==> U.Has(ms, name)
  {
    if |ms| > 0 && ms[0].0 != name {
      GetHas(ms[1..], name);
      if U.Has(ms, name) {
        var i :| 0 <= i < |ms| && ms[i].0 == name;
        assert ms[1..][i - 1].0 == name;
      }
      if U.Has(ms[1..], name) {
        var i :| 0 <= i < |ms[1..]| && ms[1..][i].0 == name;
        assert ms[i + 1].0 == name;
      }
    }
  }

  lemma ReadPropCorrect(ds: seq<Decl>, response: bool, env: Env, ps: seq<Prop>, k: nat, r: Reader)
    requires k < |ps| == |r.fields| && !r.failed && Consumed(r, NamesUpTo(ps, k)) && r.fields[k] == Nil
    ensures var r1 := RunRead(Gen(ds, response), env, ReadProp(ps[k], k), r);
      var v := PropMeaning(ds, env, ps[k], r.ms);
      (r1.failed <==> v.None?)
      && (v.Some? ==> r1.fields == r.fields[k := v.value] && r1.extra == r.extra && Consumed(r1, NamesUpTo(ps, k + 1)))
    decreases r.ms, 2
  {
    var p := ps[k];
    GetHas(r.ms, p.name);
    GetSmaller(r.ms, p.name);
    assert NamesUpTo(ps, k + 1) == NamesUpTo(ps, k) + {p.name};
    var raw := U.Get(r.ms, p.name);
    if p.content.Holds? && raw.Some? { DecodeCorrect(ds, response, env, p.content.t, raw.value); }
    if raw.None? { assert forall i | 0 <= i < |r.ms| :: r.ms[i].0 != p.name; }
    assert r.fields[k := Nil] == r.fields;
  }

  lemma ReadPropsCorrect(ds: seq<Decl>, response: bool, env: Env, ps: seq<Prop>, k: nat, r: Reader)
    requires k <= |ps| == |r.fields| && !r.failed && Consumed(r, NamesUpTo(ps, k)) && forall i | k <= i < |ps| :: r.fields[i] == Nil
    ensures var r1 := RunReads(Gen(ds, response), env, ReadProps(ps, k), r);
      var vs := PropsMeaning(ds, env, ps[k..], r.ms);
      (r1.failed <==> vs.None?)
      && (vs.Some? ==> r1.fields == r.fields[..k] + vs.value && r1.extra == r.extra && Consumed(r1, NamesUpTo(ps, |ps|)))
    decreases r.ms, 3, |ps| - k
  {
    if k < |ps| {
      var gen := Gen(ds, response);
      ReadPropCorrect(ds, response, env, ps, k, r);
      var r1 := RunRead(gen, env, ReadProp(ps[k], k), r);
      assert ps[k..][0] == ps[k] && ps[k..][1..] == ps[k + 1..];
      assert ReadProps(ps, k)[1..] == ReadProps(ps, k + 1);
      if r1.failed { FailedStays(gen, env, ReadProps(ps, k + 1), r1); }
      else {
        ReadPropsCorrect(ds, response, env, ps, k + 1, r1);
        assert r1.fields[..k + 1] == r.fields[..k] + [PropMeaning(ds, env, ps[k], r.ms).value];
      }
    }
  }

  // After the properties: the ignored and the additional ones.
  lemma ReadRestCorrect(ds: seq<Decl>, response: bool, env: Env, d: Decl, r: Reader)
    requires d.Object? && !r.failed && r.extra == [] && Consumed(r, NamesUpTo(d.props, |d.props|))
    ensures var r1 := RunReads(Gen(ds, response), env, ReadRest(d.extra, d.ignored), r);
      var es := match d.extra
        case Kept(e) => EntriesMeaning(ds, env, e, r.ms, Known(d))
        case Refused => if Declared(r.ms, Known(d)) then Spec.Some([]) else Spec.None
        case Dropped => Spec.Some([]);
      (r1.failed <==> es.None?) && (es.Some? ==> r1.fields == r.fields && r1.extra == es.value)
    decreases r.ms, 2
  {
    var gen := Gen(ds, response);
    var a: seq<Read> := if d.ignored == [] then [] else [Ignore(d.ignored)];
    var b: seq<Read> := if d.extra.Kept? then [ReadAdditional(d.extra.elem)] else [];
    var c: seq<Read> := [Finish(d.extra.Refused?)];
    assert ReadRest(d.extra, d.ignored) == (a + b) + c;
    RunAppend(gen, env, a + b, c, r);
    RunAppend(gen, env, a, b, r);
    var r1 := RunReads(gen, env, a, r);
    IgnoreCorrect(gen, env, d, r);
    if d.extra.Kept? {
      var r2 := RunRead(gen, env, b[0], r1);
      assert b[1..] == [] && RunReads(gen, env, b, r1) == r2;
      EntriesCorrect(ds, response, env, d.extra.elem, r.ms, r1.consumed);
      SkipSame(ds, env, d.extra.elem, r.ms, r1.consumed, Known(d));
      assert RunReads(gen, env, c, r2) == RunRead(gen, env, c[0], r2);
    } else {
      assert RunReads(gen, env, b, r1) == r1;
      assert RunReads(gen, env, c, r1) == RunRead(gen, env, c[0], r1);
    }
  }

  lemma IgnoreCorrect(gen: seq<Method>, env: Env, d: Decl, r: Reader)
    requires d.Object? && !r.failed && Consumed(r, NamesUpTo(d.props, |d.props|))
    ensures var a: seq<Read> := if d.ignored == [] then [] else [Ignore(d.ignored)];
      var r1 := RunReads(gen, env, a, r);
      !r1.failed && r1.fields == r.fields && r1.extra == r.extra && Consumed(r1, Known(d))
  {
    if d.ignored != [] {
      var a := [Ignore(d.ignored)];
      var r1 := RunRead(gen, env, a[0], r);
      assert a[1..] == [] && RunReads(gen, env, a, r) == r1;
      forall i | 0 <= i < |r.ms| ensures r.ms[i].0 in r1.consumed <==> r.ms[i].0 in Known(d) {
        if r.ms[i].0 in d.ignored {
          var k :| 0 <= k < |d.ignored| && d.ignored[k] == r.ms[i].0;
          assert U.Has(r.ms, d.ignored[k]);
        }
      }
    }
  }

  lemma UnmarshalCorrect(ds: seq<Decl>, response: bool, env: Env, d: Decl, j: Json)
    ensures Unmarshal(Gen(ds, response), env, GenDecl(d, response), j) == DeclMeaning(ds, env, d, j)
    decreases j, 0
  {
    match d
    case List(e) => if j.JArray? { ItemsCorrect(ds, response, env, e, j.items); }
    case Object(ps, extra, ignored) =>
      if j.JObject? && U.UniqueKeys(j.members) {
        var gen := Gen(ds, response);
        var r0 := Reader(j.members, {}, seq(|ps|, i => Nil), [], false);
        RunAppend(gen, env, ReadProps(ps, 0), ReadRest(extra, ignored), r0);
        ReadPropsCorrect(ds, response, env, ps, 0, r0);
        assert ps[0..] == ps;
        var r1 := RunReads(gen, env, ReadProps(ps, 0), r0);
        if r1.failed { FailedStays(gen, env, ReadRest(extra, ignored), r1); }
        else {
          assert r0.fields[..0] == [];
          assert r1.fields == PropsMeaning(ds, env, ps, j.members).value;
          assert r1.extra == [] && r1.ms == j.members;
          ReadRestCorrect(ds, response, env, d, r1);
          var r2 := RunReads(gen, env, ReadRest(extra, ignored), r1);
          assert r2 == RunReads(gen, env, ReadProps(ps, 0) + ReadRest(extra, ignored), r0);
        }
      }
  }

  // ------------------------------------------------------------------ writing

  // The member that is written for a property (None: nothing), as the specification of WriteProp.
  function Written(gen: seq<Method>, env: Env, p: Prop, x: Val, response: bool): Option<Json> {
    match p.content
    case Never => Spec.None
    case Constant(n, want) => env.enc(n, want)
    case Holds(t) =>
      if !p.optional then Encode(gen, env, t, x)
      else if x.Set? then Encode(gen, env, t, x.v)
      else if response && p.respondNull then Spec.Some(U.JNull)
      else Spec.None
  }

  predicate AllNames(ms: Object, names: set<string>) { forall i | 0 <= i < |ms| :: ms[i].0 in names }

  lemma GetAppend(a: Object, b: Object, name: string)
    ensures U.Get(a + b, name) == if U.Has(a, name) then U.Get(a, name) else U.Get(b, name)
  {
    if |a| == 0 { assert a + b == b; }
    else {
      assert (a + b)[1..] == a[1..] + b;
      GetAppend(a[1..], b, name);
      GetHas(a, name);
      GetHas(a[1..], name);
    }
  }

  // Every proper value can be written, and what is written means the value that was sent.
  lemma EncodeCorrect(ds: seq<Decl>, response: bool, env: Env, t: Type, v: Val)
    requires Lawful(env) && AllWritable(ds) && Proper(ds, env, t, v)
    ensures var j := Encode(Gen(ds, response), env, t, v);
      j.Some? && Meaning(ds, env, t, j.value) == Spec.Some(Sent(ds, response, t, v)) && (NotNull(env, t, v) ==> !j.value.JNull?)
    decreases v, 5, t
  {
    match t
    case Leaf(_) =>
    case Named(d) => MarshalCorrect(ds, response, env, ds[d], v.d);
    case Items(e) => EncodeItemsCorrect(ds, response, env, e, v.items);
    case Entries(e) =>
      EncodeEntriesCorrect(ds, response, env, e, v.entries);
      assert env.order(SentEntries(ds, response, e, v.entries)) == SentEntries(ds, response, e, v.entries);
    case OrNull(i) => if v.Value? { EncodeCorrect(ds, response, env, i, v.v); }
  }

  lemma EncodeItemsCorrect(ds: seq<Decl>, response: bool, env: Env, e: Type, vs: seq<Val>)
    requires Lawful(env) && AllWritable(ds) && forall i | 0 <= i < |vs| :: Proper(ds, env, e, vs[i])
    ensures var js := EncodeItems(Gen(ds, response), env, e, vs);
      js.Some? && ItemsMeaning(ds, env, e, js.value) == Spec.Some(SentItems(ds, response, e, vs))
    decreases vs, 0
  {
    if |vs| > 0 {
      EncodeCorrect(ds, response, env, e, vs[0]);
      EncodeItemsCorrect(ds, response, env, e, vs[1..]);
    }
  }

  lemma EncodeEntriesCorrect(ds: seq<Decl>, response: bool, env: Env, e: Type, es: Entries)
    requires Lawful(env) && AllWritable(ds) && UniqueNames(es) && forall i | 0 <= i < |es| :: Proper(ds, env, e, es[i].1)
    ensures var ms := EncodeEntries(Gen(ds, response), env, e, es);
      ms.Some? && |ms.value| == |es| && (forall i | 0 <= i < |es| :: ms.value[i].0 == es[i].0) && U.UniqueKeys(ms.value)
      && EntriesMeaning(ds, env, e, ms.value, {}) == Spec.Some(SentEntries(ds, response, e, es))
    decreases es, 0
  {
    if |es| > 0 {
      assert es[0].1 < es[0];
      EncodeCorrect(ds, response, env, e, es[0].1);
      EncodeEntriesCorrect(ds, response, env, e, es[1..]);
    }
  }

  lemma MarshalCorrect(ds: seq<Decl>, response: bool, env: Env, d: Decl, v: Val)
    requires Lawful(env) && AllWritable(ds) && Writable(d) && ProperDecl(ds, env, d, v)
    ensures var j := Marshal(Gen(ds, response), env, GenDecl(d, response), v);
      j.Some? && !j.value.JNull? && DeclMeaning(ds, env, d, j.value) == Spec.Some(SentDecl(ds, response, d, v))
    decreases v, 4
  {
    match d
    case List(e) => EncodeItemsCorrect(ds, response, env, e, v.items);
    case Object(ps, extra, ignored) =>
      var gen := Gen(ds, response);
      var declared := seq(|ps|, i requires 0 <= i < |ps| => ps[i].name) + ignored;
      var rest: seq<Write> := if extra.Kept? then [WriteAdditional(extra.elem, declared)] else [];
      WritesAppend(gen, env, WriteProps(ps, 0, response), rest, v);
      WritePropsCorrect(ds, response, env, ps, 0, v);
      var a := RunWrites(gen, env, WriteProps(ps, 0, response), v).value;
      var b := WriteRestCorrect(ds, response, env, d, v);
      ObjectMeans(ds, response, env, d, v, a, b);
  }

  // The additional properties.
  lemma WriteRestCorrect(ds: seq<Decl>, response: bool, env: Env, d: Decl, v: Val) returns (b: Object)
    requires Lawful(env) && AllWritable(ds) && d.Object? && ProperDecl(ds, env, d, v)
    ensures var rest: seq<Write> := if d.extra.Kept? then [WriteAdditional(d.extra.elem, seq(|d.props|, i requires 0 <= i < |d.props| => d.props[i].name) + d.ignored)] else [];
      RunWrites(Gen(ds, response), env, rest, v) == Spec.Some(b)
    ensures U.UniqueKeys(b) && (forall i | 0 <= i < |b| :: b[i].0 !in Known(d)) && (!d.extra.Kept? ==> b == [])
    ensures d.extra.Kept? ==> EntriesMeaning(ds, env, d.extra.elem, b, {}) == Spec.Some(SentEntries(ds, response, d.extra.elem, v.extra))
    decreases v, 3
  {
    var gen := Gen(ds, response);
    if d.extra.Kept? {
      var declared := seq(|d.props|, i requires 0 <= i < |d.props| => d.props[i].name) + d.ignored;
      var w := WriteAdditional(d.extra.elem, declared);
      forall i | 0 <= i < |v.extra| ensures v.extra[i].0 !in declared {
        assert v.extra[i].0 !in Known(d);
        if v.extra[i].0 in declared {
          var k :| 0 <= k < |declared| && declared[k] == v.extra[i].0;
          if k >= |d.props| { assert d.ignored[k - |d.props|] == v.extra[i].0; }
        }
      }
      EncodeEntriesCorrect(ds, response, env, d.extra.elem, v.extra);
      b := EncodeEntries(gen, env, d.extra.elem, v.extra).value;
      assert RunWrite(gen, env, w, v) == Spec.Some(b);
      assert [w][1..] == [] && RunWrites(gen, env, [w], v) == Spec.Some(b + []);
      assert b + [] == b;
    } else { b := []; }
  }

  lemma WritesAppend(gen: seq<Method>, env: Env, a: seq<Write>, b: seq<Write>, v: Val)
    requires v.Struct?
    ensures var x, y := RunWrites(gen, env, a, v), RunWrites(gen, env, b, v);
      RunWrites(gen, env, a + b, v) == if x.Some? && y.Some? then Spec.Some(x.value + y.value) else Spec.None
    decreases |a|
  {
    var y := RunWrites(gen, env, b, v);
    if |a| == 0 {
      assert a + b == b;
      if y.Some? { assert [] + y.value == y.value; }
    } else {
      assert (a + b)[1..] == a[1..] + b;
      WritesAppend(gen, env, a[1..], b, v);
      var m, x := RunWrite(gen, env, a[0], v), RunWrites(gen, env, a[1..], v);
      if m.Some? && x.Some? && y.Some? { assert m.value + (x.value + y.value) == (m.value + x.value) + y.value; }
    }
  }

  // The statements of property k write its member, if any.
  lemma WritePropCorrect(ds: seq<Decl>, response: bool, env: Env, p: Prop, k: nat, v: Val)
    requires Lawful(env) && AllWritable(ds) && v.Struct? && k < |v.fields| && ProperField(ds, env, p, v.fields[k])
    requires p.respondNull ==> p.optional && p.content.Holds? && p.content.t.OrNull?
    ensures var gen := Gen(ds, response);
      var w := Written(gen, env, p, v.fields[k], response);
      RunWrites(gen, env, WriteProp(p, k, response), v) == Spec.Some(if w.Some? then [(p.name, w.value)] else [])
    ensures forall ms :: U.Get(ms, p.name) == Written(Gen(ds, response), env, p, v.fields[k], response) ==>
      PropMeaning(ds, env, p, ms) == Spec.Some(SentField(ds, response, p, v.fields[k]))
    decreases v, 2
  {
    var gen := Gen(ds, response);
    var x := v.fields[k];
    assert x < v;
    if p.content.Holds? {
      if !p.optional { EncodeCorrect(ds, response, env, p.content.t, x); }
      else if x.Set? { EncodeCorrect(ds, response, env, p.content.t, x.v); }
    }
    var ws := WriteProp(p, k, response);
    if |ws| == 1 {
      assert ws[1..] == [];
      var m := RunWrite(gen, env, ws[0], v);
      assert m.Some? && m.value + [] == m.value;
    }
  }

  lemma WritePropsCorrect(ds: seq<Decl>, response: bool, env: Env, ps: seq<Prop>, k: nat, v: Val)
    requires Lawful(env) && AllWritable(ds) && v.Struct? && k <= |ps| == |v.fields| && DistinctProps(ps)
    requires forall i | 0 <= i < |ps| :: ProperField(ds, env, ps[i], v.fields[i]) && (ps[i].respondNull ==> ps[i].optional && ps[i].content.Holds? && ps[i].content.t.OrNull?)
    ensures var gen := Gen(ds, response);
      var ms := RunWrites(gen, env, WriteProps(ps, k, response), v);
      ms.Some? && U.UniqueKeys(ms.value)
      && (forall m | 0 <= m < |ms.value| :: exists i | k <= i < |ps| :: ms.value[m].0 == ps[i].name)
      && (forall i | k <= i < |ps| :: U.Get(ms.value, ps[i].name) == Written(gen, env, ps[i], v.fields[i], response))
    decreases v, 3, |ps| - k
  {
    if k < |ps| {
      var gen := Gen(ds, response);
      WritePropCorrect(ds, response, env, ps[k], k, v);
      WritePropsCorrect(ds, response, env, ps, k + 1, v);
      WritesAppend(gen, env, WriteProp(ps[k], k, response), WriteProps(ps, k + 1, response), v);
      var a := RunWrites(gen, env, WriteProp(ps[k], k, response), v).value;
      var b := RunWrites(gen, env, WriteProps(ps, k + 1, response), v).value;
      var ms := a + b;
      assert RunWrites(gen, env, WriteProps(ps, k, response), v) == Spec.Some(ms);
      forall m | 0 <= m < |ms| ensures exists i | k <= i < |ps| :: ms[m].0 == ps[i].name {
        if m < |a| { assert ms[m].0 == ps[k].name; } else { assert ms[m] == b[m - |a|]; }
      }
      assert !U.Has(b, ps[k].name);
      GetHas(b, ps[k].name);
      forall i | k <= i < |ps| ensures U.Get(ms, ps[i].name) == Written(gen, env, ps[i], v.fields[i], response) { GetAppend(a, b, ps[i].name); }
    }
  }

  lemma AllPropsMean(ds: seq<Decl>, env: Env, ps: seq<Prop>, ms: Object, vs: seq<Val>)
    requires |vs| == |ps| && forall i | 0 <= i < |ps| :: PropMeaning(ds, env, ps[i], ms) == Spec.Some(vs[i])
    ensures PropsMeaning(ds, env, ps, ms) == Spec.Some(vs)
  {
    if |ps| > 0 {
      AllPropsMean(ds, env, ps[1..], ms, vs[1..]);
      assert vs == [vs[0]] + vs[1..];
    } else { assert vs == []; }
  }

  // Members that are skipped add nothing.
  lemma SkipPrefix(ds: seq<Decl>, env: Env, e: Type, a: Object, b: Object, known: set<string>)
    requires AllNames(a, known) && forall i | 0 <= i < |b| :: b[i].0 !in known
    ensures EntriesMeaning(ds, env, e, a + b, known) == EntriesMeaning(ds, env, e, b, {})
  {
    if |a| == 0 {
      assert a + b == b;
      SkipSame(ds, env, e, b, known, {});
    } else {
      assert (a + b)[1..] == a[1..] + b && (a + b)[0] == a[0];
      forall i | 0 <= i < |a[1..]| ensures a[1..][i].0 in known { assert a[1..][i] == a[i + 1]; }
      SkipPrefix(ds, env, e, a[1..], b, known);
    }
  }

  // a: the members of the properties; b: the additional ones.
  lemma ObjectMeans(ds: seq<Decl>, response: bool, env: Env, d: Decl, v: Val, a: Object, b: Object)
    requires Lawful(env) && AllWritable(ds) && Writable(d) && d.Object? && ProperDecl(ds, env, d, v)
    requires U.UniqueKeys(a) && U.UniqueKeys(b) && (forall i | 0 <= i < |b| :: b[i].0 !in Known(d)) && (!d.extra.Kept? ==> b == [])
    requires forall m | 0 <= m < |a| :: exists i | 0 <= i < |d.props| :: a[m].0 == d.props[i].name
    requires forall i | 0 <= i < |d.props| :: U.Get(a, d.props[i].name) == Written(Gen(ds, response), env, d.props[i], v.fields[i], response)
    requires d.extra.Kept? ==> EntriesMeaning(ds, env, d.extra.elem, b, {}) == Spec.Some(SentEntries(ds, response, d.extra.elem, v.extra))
    ensures DeclMeaning(ds, env, d, U.JObject(a + b)) == Spec.Some(SentDecl(ds, response, d, v))
    decreases v, 3
  {
    var ms := a + b;
    var ps := d.props;
    assert AllNames(a, Known(d));
    assert U.UniqueKeys(ms) by {
      forall i, j | 0 <= i < j < |ms| ensures ms[i].0 != ms[j].0 {
        if j >= |a| { assert ms[j] == b[j - |a|]; if i >= |a| { assert ms[i] == b[i - |a|]; } else { assert ms[i] == a[i]; } }
        else { assert ms[i] == a[i] && ms[j] == a[j]; }
      }
    }
    var vs := SentDecl(ds, response, d, v).fields;
    forall i | 0 <= i < |ps| ensures PropMeaning(ds, env, ps[i], ms) == Spec.Some(vs[i]) {
      GetAppend(a, b, ps[i].name);
      GetHas(a, ps[i].name);
      GetHas(b, ps[i].name);
      assert ps[i].name in Known(d);
      assert !U.Has(b, ps[i].name);
      WritePropCorrect(ds, response, env, ps[i], i, v);
    }
    AllPropsMean(ds, env, ps, ms, vs);
    if d.extra.Kept? {
      SkipPrefix(ds, env, d.extra.elem, a, b, Known(d));
      assert env.order(SentEntries(ds, response, d.extra.elem, v.extra)) == SentEntries(ds, response, d.extra.elem, v.extra);
    } else {
      assert ms == a;
      EmptyOrder(env);
    }
  }

  lemma EmptyOrder(env: Env)
    requires Lawful(env)
    ensures env.order([]) == []
  {
    var none: Entries := [];
    assert multiset(env.order(none)) == multiset(none);
    if |env.order(none)| > 0 { assert env.order(none)[0] in multiset(env.order(none)); }
  }

  // ------------------------------------------------------------------ what was read can be written

  // Every value that decoding gives is proper.
  lemma MeaningProper(ds: seq<Decl>, env: Env, t: Type, j: Json)
    requires Lawful(env) && Meaning(ds, env, t, j).Some?
    ensures Proper(ds, env, t, Meaning(ds, env, t, j).value)
    ensures !j.JNull? ==> NotNull(env, t, Meaning(ds, env, t, j).value)
    decreases j, 1, t
  {
    match t
    case Leaf(_) =>
    case Named(d) => DeclProper(ds, env, ds[d], j);
    case Items(e) => ItemsProper(ds, env, e, j.items);
    case Entries(e) =>
      EntriesProper(ds, env, e, j.members, {});
      OrderProper(ds, env, e, EntriesMeaning(ds, env, e, j.members, {}).value);
    case OrNull(i) => if !j.JNull? { MeaningProper(ds, env, i, j); }
  }

  lemma ItemsProper(ds: seq<Decl>, env: Env, e: Type, js: seq<Json>)
    requires Lawful(env) && ItemsMeaning(ds, env, e, js).Some?
    ensures var vs := ItemsMeaning(ds, env, e, js).value; forall i | 0 <= i < |vs| :: Proper(ds, env, e, vs[i])
    decreases js, 0
  {
    if |js| > 0 {
      MeaningProper(ds, env, e, js[0]);
      ItemsProper(ds, env, e, js[1..]);
    }
  }

  lemma EntriesProper(ds: seq<Decl>, env: Env, e: Type, ms: Object, skip: set<string>)
    requires Lawful(env) && U.UniqueKeys(ms) && EntriesMeaning(ds, env, e, ms, skip).Some?
    ensures var es := EntriesMeaning(ds, env, e, ms, skip).value;
      UniqueNames(es) && (forall i | 0 <= i < |es| :: es[i].0 !in skip && Proper(ds, env, e, es[i].1))
      && (forall i | 0 <= i < |es| :: exists k | 0 <= k < |ms| :: ms[k].0 == es[i].0)
    decreases ms, 0
  {
    if |ms| > 0 {
      assert ms[0].1 < ms[0];
      var rest := EntriesMeaning(ds, env, e, ms[1..], skip).value;
      EntriesProper(ds, env, e, ms[1..], skip);
      var es := EntriesMeaning(ds, env, e, ms, skip).value;
      forall i | 0 <= i < |rest| ensures exists k | 1 <= k < |ms| :: ms[k].0 == rest[i].0 {
        var k :| 0 <= k < |ms[1..]| && ms[1..][k].0 == rest[i].0;
        assert ms[k + 1].0 == rest[i].0;
      }
      if ms[0].0 !in skip {
        MeaningProper(ds, env, e, ms[0].1);
        assert es == [es[0]] + rest;
        forall i | 0 <= i < |es| ensures exists k | 0 <= k < |ms| :: ms[k].0 == es[i].0 {
          if i == 0 { assert ms[0].0 == es[0].0; } else { assert es[i] == rest[i - 1]; }
        }
      }
    }
  }

  lemma OrderProper(ds: seq<Decl>, env: Env, e: Type, es: Entries)
    requires Lawful(env) && UniqueNames(es) && forall i | 0 <= i < |es| :: Proper(ds, env, e, es[i].1)
    ensures ProperEntries(ds, env, e, env.order(es))
    ensures forall i | 0 <= i < |env.order(es)| :: exists k | 0 <= k < |es| :: es[k] == env.order(es)[i]
  {
    var os := env.order(es);
    forall i | 0 <= i < |os| ensures exists k | 0 <= k < |es| :: es[k] == os[i] {
      assert os[i] in multiset(os);
      assert os[i] in multiset(es);
    }
  }

  lemma PropProper(ds: seq<Decl>, env: Env, p: Prop, ms: Object)
    requires Lawful(env) && PropMeaning(ds, env, p, ms).Some?
    ensures ProperField(ds, env, p, PropMeaning(ds, env, p, ms).value)
    decreases ms, 2
  {
    GetSmaller(ms, p.name);
    var j := U.Get(ms, p.name);
    if p.content.Holds? && j.Some? { MeaningProper(ds, env, p.content.t, j.value); }
  }

  lemma PropsProper(ds: seq<Decl>, env: Env, ps: seq<Prop>, ms: Object)
    requires Lawful(env) && PropsMeaning(ds, env, ps, ms).Some?
    ensures var vs := PropsMeaning(ds, env, ps, ms).value; |vs| == |ps| && forall i | 0 <= i < |ps| :: ProperField(ds, env, ps[i], vs[i])
    decreases ms, 3, ps
  {
    if |ps| > 0 {
      PropProper(ds, env, ps[0], ms);
      PropsProper(ds, env, ps[1..], ms);
    }
  }

  lemma DeclProper(ds: seq<Decl>, env: Env, d: Decl, j: Json)
    requires Lawful(env) && DeclMeaning(ds, env, d, j).Some?
    ensures ProperDecl(ds, env, d, DeclMeaning(ds, env, d, j).value)
    decreases j, 0
  {
    match d
    case List(e) => ItemsProper(ds, env, e, j.items);
    case Object(ps, extra, _) =>
      PropsProper(ds, env, ps, j.members);
      EmptyOrder(env);
      if extra.Kept? {
        EntriesProper(ds, env, extra.elem, j.members, Known(d));
        OrderProper(ds, env, extra.elem, EntriesMeaning(ds, env, extra.elem, j.members, Known(d)).value);
      }
  }

  // ------------------------------------------------------------------ the theorems

  // Outside responses, what is sent is the value itself.
  lemma SentSame(ds: seq<Decl>, t: Type, v: Val)
    ensures Sent(ds, false, t, v) == v
    decreases v, 5, t
  {
    match t
    case Leaf(_) =>
    case Named(d) => if d < |ds| && v.Of? { SentDeclSame(ds, ds[d], v.d); }
    case Items(e) => if v.Array? { SentItemsSame(ds, e, v.items); }
    case Entries(e) => if v.Dict? { SentEntriesSame(ds, e, v.entries); }
    case OrNull(i) => if v.Value? { SentSame(ds, i, v.v); }
  }

  lemma SentItemsSame(ds: seq<Decl>, e: Type, vs: seq<Val>)
    ensures SentItems(ds, false, e, vs) == vs
    decreases vs, 0
  {
    if |vs| > 0 { SentSame(ds, e, vs[0]); SentItemsSame(ds, e, vs[1..]); }
  }

  lemma SentEntriesSame(ds: seq<Decl>, e: Type, es: Entries)
    ensures SentEntries(ds, false, e, es) == es
    decreases es, 0
  {
    if |es| > 0 { assert es[0].1 < es[0]; SentSame(ds, e, es[0].1); SentEntriesSame(ds, e, es[1..]); }
  }

  lemma SentDeclSame(ds: seq<Decl>, d: Decl, v: Val)
    ensures SentDecl(ds, false, d, v) == v
    decreases v, 4
  {
    match d
    case List(e) => if v.Array? { SentItemsSame(ds, e, v.items); }
    case Object(ps, extra, _) =>
      if v.Struct? {
        forall i | 0 <= i < |v.fields| && i < |ps| ensures SentField(ds, false, ps[i], v.fields[i]) == v.fields[i] {
          var x := v.fields[i];
          assert x < v;
          if ps[i].content.Holds? {
            if !ps[i].optional { SentSame(ds, ps[i].content.t, x); } else if x.Set? { SentSame(ds, ps[i].content.t, x.v); }
          }
        }
        if extra.Kept? { SentEntriesSame(ds, extra.elem, v.extra); }
        assert SentDecl(ds, false, d, v).fields == v.fields;
      }
  }

  // A proper value survives encoding and decoding: unset, null and set stay what they are.
  lemma RoundTrip(ds: seq<Decl>, env: Env, t: Type, v: Val) returns (j: Json)
    requires Lawful(env) && AllWritable(ds) && Proper(ds, env, t, v)
    ensures Encode(Gen(ds, false), env, t, v) == Spec.Some(j)
    ensures Decode(Gen(ds, false), env, t, j) == Spec.Some(v)
  {
    EncodeCorrect(ds, false, env, t, v);
    SentSame(ds, t, v);
    j := Encode(Gen(ds, false), env, t, v).value;
    DecodeCorrect(ds, false, env, t, j);
  }

  // Whatever was decoded can be encoded, to JSON with the same meaning.
  lemma ReadBack(ds: seq<Decl>, env: Env, t: Type, j: Json, v: Val) returns (j': Json)
    requires Lawful(env) && AllWritable(ds) && Decode(Gen(ds, false), env, t, j) == Spec.Some(v)
    ensures Encode(Gen(ds, false), env, t, v) == Spec.Some(j')
    ensures Meaning(ds, env, t, j') == Meaning(ds, env, t, j) == Spec.Some(v)
  {
    DecodeCorrect(ds, false, env, t, j);
    MeaningProper(ds, env, t, j);
    j' := RoundTrip(ds, env, t, v);
    DecodeCorrect(ds, false, env, t, j');
  }

  // A response is read as the value that was returned, with the unset properties it writes as null.
  lemma ResponseCorrect(ds: seq<Decl>, env: Env, t: Type, v: Val) returns (j: Json)
    requires Lawful(env) && AllWritable(ds) && Proper(ds, env, t, v)
    ensures Encode(Gen(ds, true), env, t, v) == Spec.Some(j)
    ensures Meaning(ds, env, t, j) == Spec.Some(Sent(ds, true, t, v))
  {
    EncodeCorrect(ds, true, env, t, v);
    j := Encode(Gen(ds, true), env, t, v).value;
  }

  // An additional property with a name the type knows is an error, not a lost or repeated member.
  lemma NamesStayApart(ds: seq<Decl>, response: bool, env: Env, d: Decl, v: Val, i: nat)
    requires d.Object? && d.extra.Kept? && v.Struct? && i < |v.extra| && v.extra[i].0 in Known(d)
    ensures Marshal(Gen(ds, response), env, GenDecl(d, response), v) == Spec.None
  {
    var gen := Gen(ds, response);
    var declared := seq(|d.props|, i requires 0 <= i < |d.props| => d.props[i].name) + d.ignored;
    var w := WriteAdditional(d.extra.elem, declared);
    WritesAppend(gen, env, WriteProps(d.props, 0, response), [w], v);
    var name := v.extra[i].0;
    if k :| 0 <= k < |d.props| && d.props[k].name == name { assert declared[k] == name; }
    else { var k :| 0 <= k < |d.ignored| && d.ignored[k] == name; assert declared[|d.props| + k] == name; }
    assert RunWrite(gen, env, w, v) == Spec.None;
    assert RunWrites(gen, env, [w], v) == Spec.None;
  }

  // The laws do not contradict each other: a codec that reads and writes strings and null.
  lemma LawsHold() returns (env: Env)
    ensures Lawful(env)
    ensures env.dec(0, U.JString("a")) == Spec.Some(Array([Atom(97)])) && env.dec(0, U.JNull) == Spec.Some(Null)
  {
    env := Env(
      (n: nat, j: Json) => if j.JNull? then Spec.Some(Null) else if j == U.JString("a") then Spec.Some(Array([Atom(97)])) else Spec.None,
      (n: nat, v: Val) => if v.Null? then Spec.Some(U.JNull) else if v == Array([Atom(97)]) then Spec.Some(U.JString("a")) else Spec.None,
      (es: Entries) => es);
  }

  // ------------------------------------------------------------------ merge patches

  lemma GetWithout(o: Object, gone: string, name: string)
    ensures U.Get(U.Without(o, gone), name) == if name == gone then Spec.None else U.Get(o, name)
  {
    if |o| > 0 {
      var rest := U.Without(o[1..], gone);
      GetWithout(o[1..], gone, name);
      if o[0].0 == gone { assert [] + rest == rest; } else { assert ([o[0]] + rest)[1..] == rest; }
    }
  }

  lemma GetPut(o: Object, put: string, x: Json, name: string)
    ensures U.Get(Put(o, put, x), name) == if name == put then Spec.Some(x) else U.Get(o, name)
  {
    if |o| > 0 && o[0].0 != put { GetPut(o[1..], put, x, name); }
  }

  // What RFC 7396 does to one member of the target.
  lemma PatchedGet(target: Object, patch: Object, name: string)
    requires U.UniqueKeys(patch)
    ensures U.Get(PatchedMembers(target, patch), name) ==
      var x := U.Get(patch, name);
      if x.None? then U.Get(target, name) else if x.value.JNull? then Spec.None else Spec.Some(Patched(U.Get(target, name), x.value))
    decreases |patch|
  {
    if |patch| > 0 {
      var (n, x) := patch[0];
      var next := if x.JNull? then U.Without(target, n) else Put(target, n, Patched(U.Get(target, n), x));
      GetWithout(target, n, name);
      GetPut(target, n, Patched(U.Get(target, n), x), name);
      PatchedGet(next, patch[1..], name);
      if n == name {
        GetHas(patch[1..], name);
        if U.Has(patch[1..], name) { var k :| 0 <= k < |patch[1..]| && patch[1..][k].0 == name; assert patch[k + 1].0 == name; }
      }
    }
  }

  // The Go value of an optional property of a merge patch says what the patch does to the member:
  // nil leaves it, null removes it, and a value replaces it or, for an object, patches it.
  lemma PatchCorrect(ds: seq<Decl>, response: bool, env: Env, d: Decl, patch: Object, target: Object, i: nat, t: Type)
    requires d.Object? && Unmarshal(Gen(ds, response), env, GenDecl(d, response), U.JObject(patch)).Some?
    requires i < |d.props| && d.props[i].optional && d.props[i].content == Holds(PatchType(true, t)) && !t.OrNull?
    ensures var v := Unmarshal(Gen(ds, response), env, GenDecl(d, response), U.JObject(patch)).value;
      v.Struct? && |v.fields| == |d.props|
      && var after := U.Get(PatchedMembers(target, patch), d.props[i].name);
         var before := U.Get(target, d.props[i].name);
         match v.fields[i]
         case Nil => after == before
         case Set(Null) => after == Spec.None
         case Set(Value(x)) => exists part: Json :: !part.JNull? && Meaning(ds, env, t, part) == Spec.Some(x) && after == Spec.Some(Patched(before, part))
         case _ => false
  {
    UnmarshalCorrect(ds, response, env, d, U.JObject(patch));
    var name := d.props[i].name;
    PatchedGet(target, patch, name);
    PropAt(ds, env, d.props, patch, i);
    var part := U.Get(patch, name);
    if part.Some? && !part.value.JNull? { assert Meaning(ds, env, OrNull(t), part.value).Some?; }
  }

  lemma PropAt(ds: seq<Decl>, env: Env, ps: seq<Prop>, ms: Object, i: nat)
    requires i < |ps| && PropsMeaning(ds, env, ps, ms).Some?
    ensures var vs := PropsMeaning(ds, env, ps, ms).value; |vs| == |ps| && PropMeaning(ds, env, ps[i], ms) == Spec.Some(vs[i])
  {
    if |ps| > 1 && i == 0 { PropAt(ds, env, ps[1..], ms, 0); }
    if i > 0 { PropAt(ds, env, ps[1..], ms, i - 1); }
  }
}
