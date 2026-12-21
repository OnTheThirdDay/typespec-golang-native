// What the JSON of a generated type means, and what the generated MarshalJSON and UnmarshalJSON
// methods do.
//
// Trusted: this is the specification of Objects.dfy, and a model of runtime/object.go, of the
// composite codecs in runtime/codec.go, and of the statements src/declgen.ts prints.
module ObjectSpec {
  import Spec
  import U = UnionSpec

  type Option<T> = Spec.Option<T>
  type Json = U.Json
  type Object = U.Object

  // ------------------------------------------------------------------ types

  datatype Type =
    | Leaf(codec: nat)     // one codec: a scalar, an enum, a union, unknown
    | Named(decl: nat)
    | Items(elem: Type)    // T[]
    | Entries(elem: Type)  // Record<T>
    | OrNull(inner: Type)  // T | null

  datatype Content =
    | Holds(t: Type)
    | Constant(codec: nat, value: Val)  // a required literal: it has no Go field
    | Never                             // must be absent: it has no Go field

  // respondNull: in responses, null is written while the property is unset.
  datatype Prop = Prop(name: string, optional: bool, respondNull: bool, content: Content)

  // Properties the type does not declare.
  datatype Extra =
    | Dropped           // read and forgotten
    | Refused           // an error
    | Kept(elem: Type)  // AdditionalProperties

  // ignored: names that are known but not part of the type here (excluded by visibility). They
  // are read and forgotten.
  datatype Decl =
    | List(elem: Type)
    | Object(props: seq<Prop>, extra: Extra, ignored: seq<string>)

  // ------------------------------------------------------------------ Go values

  datatype Val =
    | Atom(id: int)
    | Nil                                 // a nil pointer (an unset property); no Go field
    | Set(v: Val)                         // a pointer to a value
    | Null                                // tsgo.Null()
    | Value(v: Val)                       // tsgo.Value(v)
    | Array(items: seq<Val>)
    | Dict(entries: Entries)
    | Struct(fields: seq<Val>, extra: Entries)
    | Of(d: Val)                          // a value of a declared type

  // A Go map, in the order it is written.
  type Entries = seq<(string, Val)>

  // dec, enc: the codecs of leaves. order: how a map is written (sorted by key, or as inserted).
  datatype Env = Env(dec: (nat, Json) -> Option<Val>, enc: (nat, Val) -> Option<Json>, order: Entries -> Entries)

  predicate UniqueNames(es: Entries) { forall i, j | 0 <= i < j < |es| :: es[i].0 != es[j].0 }

  predicate SameNames(a: Entries, b: Entries) { |a| == |b| && forall i | 0 <= i < |a| :: a[i].0 == b[i].0 }

  // What the proofs take as given about the codecs of leaves and about writing maps.
  ghost predicate Lawful(env: Env) {
    // a leaf that was read can be written, reads the same again, and is null only if it was
    (forall n: nat, j: Json :: env.dec(n, j).Some? ==>
      var v := env.dec(n, j).value;
      env.enc(n, v).Some? && env.dec(n, env.enc(n, v).value) == env.dec(n, j)
      && (env.enc(n, v).value.JNull? <==> j.JNull?))
    // a map is written once per entry, in an order that only depends on the names
    && (forall es: Entries :: multiset(env.order(es)) == multiset(es))
    && (forall es: Entries :: UniqueNames(es) ==> UniqueNames(env.order(es)))
    && (forall es: Entries :: env.order(env.order(es)) == env.order(es))
    && (forall a: Entries, b: Entries :: SameNames(a, b) && env.order(a) == a ==> env.order(b) == b)
  }

  // ------------------------------------------------------------------ the specification

  // The names a type gives a meaning to.
  function Known(d: Decl): set<string>
    requires d.Object?
  {
    (set i | 0 <= i < |d.props| :: d.props[i].name) + (set i | 0 <= i < |d.ignored| :: d.ignored[i])
  }

  predicate Declared(ms: Object, known: set<string>) { forall i | 0 <= i < |ms| :: ms[i].0 in known }

  // The value that j means at type t. None: t does not allow j.
  function Meaning(ds: seq<Decl>, env: Env, t: Type, j: Json): Option<Val>
    decreases j, 1, t
  {
    match t
    case Leaf(n) => env.dec(n, j)
    case Named(d) =>
      if d >= |ds| then Spec.None
      else var v := DeclMeaning(ds, env, ds[d], j); if v.Some? then Spec.Some(Of(v.value)) else Spec.None
    case Items(e) =>
      if !j.JArray? then Spec.None
      else var vs := ItemsMeaning(ds, env, e, j.items); if vs.Some? then Spec.Some(Array(vs.value)) else Spec.None
    case Entries(e) =>
      if !j.JObject? || !U.UniqueKeys(j.members) then Spec.None
      else var es := EntriesMeaning(ds, env, e, j.members, {}); if es.Some? then Spec.Some(Dict(env.order(es.value))) else Spec.None
    case OrNull(i) =>
      if j.JNull? then Spec.Some(Null)
      else var v := Meaning(ds, env, i, j); if v.Some? then Spec.Some(Value(v.value)) else Spec.None
  }

  function ItemsMeaning(ds: seq<Decl>, env: Env, e: Type, js: seq<Json>): Option<seq<Val>>
    decreases js, 0
  {
    if |js| == 0 then Spec.Some([])
    else
      var v := Meaning(ds, env, e, js[0]);
      var rest := ItemsMeaning(ds, env, e, js[1..]);
      if v.Some? && rest.Some? then Spec.Some([v.value] + rest.value) else Spec.None
  }

  // Of the members not in skip.
  function EntriesMeaning(ds: seq<Decl>, env: Env, e: Type, ms: Object, skip: set<string>): Option<Entries>
    decreases ms, 0
  {
    if |ms| == 0 then Spec.Some([])
    else
      assert ms[0].1 < ms[0];
      var rest := EntriesMeaning(ds, env, e, ms[1..], skip);
      if ms[0].0 in skip then rest
      else
      var v := Meaning(ds, env, e, ms[0].1);
      if v.Some? && rest.Some? then Spec.Some([(ms[0].0, v.value)] + rest.value) else Spec.None
  }

  function DeclMeaning(ds: seq<Decl>, env: Env, d: Decl, j: Json): Option<Val>
    decreases j, 0
  {
    match d
    case List(e) =>
      if !j.JArray? then Spec.None
      else var vs := ItemsMeaning(ds, env, e, j.items); if vs.Some? then Spec.Some(Array(vs.value)) else Spec.None
    case Object(props, extra, _) =>
      if !j.JObject? || !U.UniqueKeys(j.members) then Spec.None
      else
        var fields := PropsMeaning(ds, env, props, j.members);
        var es :=
          match extra
          case Kept(e) => EntriesMeaning(ds, env, e, j.members, Known(d))
          case Refused => if Declared(j.members, Known(d)) then Spec.Some([]) else Spec.None
          case Dropped => Spec.Some([]);
        if fields.Some? && es.Some? then Spec.Some(Struct(fields.value, env.order(es.value))) else Spec.None
  }

  function PropsMeaning(ds: seq<Decl>, env: Env, ps: seq<Prop>, ms: Object): Option<seq<Val>>
    decreases ms, 3, ps
  {
    if |ps| == 0 then Spec.Some([])
    else
      var v := PropMeaning(ds, env, ps[0], ms);
      var rest := PropsMeaning(ds, env, ps[1..], ms);
      if v.Some? && rest.Some? then Spec.Some([v.value] + rest.value) else Spec.None
  }

  // Absent, null and a value stay apart.
  function PropMeaning(ds: seq<Decl>, env: Env, p: Prop, ms: Object): Option<Val>
    decreases ms, 2
  {
    GetSmaller(ms, p.name);
    var j := U.Get(ms, p.name);
    match p.content
    case Never => if j.None? then Spec.Some(Nil) else Spec.None
    case Constant(n, want) => if j.Some? && env.dec(n, j.value) == Spec.Some(want) then Spec.Some(Nil) else Spec.None
    case Holds(t) =>
      if j.None? then (if p.optional then Spec.Some(Nil) else Spec.None)
      else
        var v := Meaning(ds, env, t, j.value);
        if v.None? then Spec.None else Spec.Some(if p.optional then Set(v.value) else v.value)
  }

  lemma GetSmaller(ms: Object, name: string)
    ensures U.Get(ms, name).Some? ==> exists i | 0 <= i < |ms| :: ms[i].0 == name && ms[i].1 == U.Get(ms, name).value && ms[i].1 < ms[i]
  {
    if |ms| > 0 && ms[0].0 != name {
      GetSmaller(ms[1..], name);
      if U.Get(ms, name).Some? {
        var i :| 0 <= i < |ms[1..]| && ms[1..][i].0 == name && ms[1..][i].1 == U.Get(ms, name).value;
        assert ms[i + 1] == ms[1..][i] && ms[i + 1].1 < ms[i + 1];
      }
    } else if |ms| > 0 { assert ms[0].1 < ms[0]; }
  }

  // ------------------------------------------------------------------ values that have JSON

  // The JSON of x is not null: tsgo.Value(x) would be read back as tsgo.Null().
  ghost predicate NotNull(env: Env, t: Type, x: Val)
    decreases t
  {
    match t
    case Leaf(n) => env.enc(n, x) != Spec.Some(U.JNull)
    case OrNull(i) => x.Value? && NotNull(env, i, x.v)
    case _ => true
  }

  // v is a value of type t that has JSON: every value that was read, and every value an
  // application builds whose leaves can be written and whose additional properties have names
  // of their own.
  ghost predicate Proper(ds: seq<Decl>, env: Env, t: Type, v: Val)
    decreases v, 5, t
  {
    match t
    case Leaf(n) => env.enc(n, v).Some? && env.dec(n, env.enc(n, v).value) == Spec.Some(v)
    case Named(d) => d < |ds| && v.Of? && ProperDecl(ds, env, ds[d], v.d)
    case Items(e) => v.Array? && forall i | 0 <= i < |v.items| :: Proper(ds, env, e, v.items[i])
    case Entries(e) => v.Dict? && ProperEntries(ds, env, e, v.entries)
    case OrNull(i) => v.Null? || (v.Value? && Proper(ds, env, i, v.v) && NotNull(env, i, v.v))
  }

  ghost predicate ProperEntries(ds: seq<Decl>, env: Env, e: Type, es: Entries)
    decreases es, 0
  {
    UniqueNames(es) && env.order(es) == es && forall i | 0 <= i < |es| :: assert es[i].1 < es[i]; Proper(ds, env, e, es[i].1)
  }

  ghost predicate ProperDecl(ds: seq<Decl>, env: Env, d: Decl, v: Val)
    decreases v, 4
  {
    match d
    case List(e) => v.Array? && forall i | 0 <= i < |v.items| :: Proper(ds, env, e, v.items[i])
    case Object(ps, extra, _) =>
      v.Struct? && |v.fields| == |ps|
      && (forall i | 0 <= i < |ps| :: ProperField(ds, env, ps[i], v.fields[i]))
      && (if extra.Kept? then ProperEntries(ds, env, extra.elem, v.extra) && forall i | 0 <= i < |v.extra| :: v.extra[i].0 !in Known(d)
          else v.extra == [])
  }

  ghost predicate ProperField(ds: seq<Decl>, env: Env, p: Prop, x: Val)
    decreases x, 6
  {
    match p.content
    case Never => x.Nil?
    case Constant(n, want) => x.Nil? && env.enc(n, want).Some? && env.dec(n, env.enc(n, want).value) == Spec.Some(want)
    case Holds(t) => if p.optional then x.Nil? || (x.Set? && Proper(ds, env, t, x.v)) else Proper(ds, env, t, x)
  }

  // What the reader of an encoded value gets. The encoding of responses writes null for an unset
  // property with respondNull, so it is read as null; everything else stays.
  function Sent(ds: seq<Decl>, response: bool, t: Type, v: Val): Val
    decreases v, 5, t
  {
    match t
    case Leaf(_) => v
    case Named(d) => if d < |ds| && v.Of? then Of(SentDecl(ds, response, ds[d], v.d)) else v
    case Items(e) => if v.Array? then Array(SentItems(ds, response, e, v.items)) else v
    case Entries(e) => if v.Dict? then Dict(SentEntries(ds, response, e, v.entries)) else v
    case OrNull(i) => if v.Value? then Value(Sent(ds, response, i, v.v)) else v
  }

  function SentItems(ds: seq<Decl>, response: bool, e: Type, vs: seq<Val>): (r: seq<Val>)
    ensures |r| == |vs|
    decreases vs, 0
  {
    if |vs| == 0 then [] else [Sent(ds, response, e, vs[0])] + SentItems(ds, response, e, vs[1..])
  }

  function SentEntries(ds: seq<Decl>, response: bool, e: Type, es: Entries): (r: Entries)
    ensures SameNames(es, r)
    decreases es, 0
  {
    if |es| == 0 then [] else (assert es[0].1 < es[0]; [(es[0].0, Sent(ds, response, e, es[0].1))] + SentEntries(ds, response, e, es[1..]))
  }

  function SentDecl(ds: seq<Decl>, response: bool, d: Decl, v: Val): Val
    decreases v, 4
  {
    match d
    case List(e) => if v.Array? then Array(SentItems(ds, response, e, v.items)) else v
    case Object(ps, extra, _) =>
      if !v.Struct? then v
      else
        Struct(
          seq(|v.fields|, i requires 0 <= i < |v.fields| => if i < |ps| then SentField(ds, response, ps[i], v.fields[i]) else v.fields[i]),
          if extra.Kept? then SentEntries(ds, response, extra.elem, v.extra) else v.extra)
  }

  function SentField(ds: seq<Decl>, response: bool, p: Prop, x: Val): Val
    decreases x, 6
  {
    if !p.content.Holds? then x
    else if !p.optional then Sent(ds, response, p.content.t, x)
    else if x.Set? then Set(Sent(ds, response, p.content.t, x.v))
    else if x.Nil? && response && p.respondNull then Set(Null)
    else x
  }

  // ------------------------------------------------------------------ JSON Merge Patch (RFC 7396)

  // The RFC's MergePatch(Target, Patch). None: no target.
  function Patched(target: Option<Json>, patch: Json): Json
    decreases patch, 1
  {
    if !patch.JObject? then patch
    else U.JObject(PatchedMembers(if target.Some? && target.value.JObject? then target.value.members else [], patch.members))
  }

  function PatchedMembers(target: Object, patch: Object): Object
    decreases patch, 0
  {
    if |patch| == 0 then target
    else
      assert patch[0].1 < patch[0];
      var (name, x) := patch[0];
      var next := if x.JNull? then U.Without(target, name) else Put(target, name, Patched(U.Get(target, name), x));
      PatchedMembers(next, patch[1..])
  }

  function Put(o: Object, name: string, x: Json): Object {
    if |o| == 0 then [(name, x)]
    else if o[0].0 == name then [(name, x)] + o[1..]
    else [o[0]] + Put(o[1..], name, x)
  }

  // ------------------------------------------------------------------ generated code

  // field: the index of the Go field.
  datatype Read =
    | ReadRequired(name: string, field: nat, t: Type)
    | ReadOptional(name: string, field: nat, t: Type)
    | ReadLiteral(name: string, codec: nat, value: Val)
    | ReadNever(name: string)
    | Ignore(names: seq<string>)
    | ReadAdditional(t: Type)
    | Finish(reject: bool)

  datatype Write =
    | WriteField(name: string, field: nat, t: Type)
    | WriteOptionalField(name: string, field: nat, t: Type)
    | WriteOptionalOrNull(name: string, field: nat, t: Type)
    | WriteLiteral(name: string, codec: nat, value: Val)
    | WriteAdditional(t: Type, declared: seq<string>)

  // fields: how many the struct has.
  datatype Method =
    | ListMethod(elem: Type)
    | ObjectMethod(fields: nat, decoding: seq<Read>, encoding: seq<Write>)

  // tsgo.ObjectReader and the variable `out`. failed: an error was recorded.
  datatype Reader = Reader(ms: Object, consumed: set<string>, fields: seq<Val>, extra: Entries, failed: bool)

  // codec.Decode, where a declared type runs its UnmarshalJSON.
  function Decode(gen: seq<Method>, env: Env, t: Type, j: Json): Option<Val>
    decreases j, 1, t
  {
    match t
    case Leaf(n) => env.dec(n, j)
    case Named(d) =>
      if d >= |gen| then Spec.None
      else var v := Unmarshal(gen, env, gen[d], j); if v.Some? then Spec.Some(Of(v.value)) else Spec.None
    case Items(e) =>
      if !j.JArray? then Spec.None
      else var vs := DecodeItems(gen, env, e, j.items); if vs.Some? then Spec.Some(Array(vs.value)) else Spec.None
    case Entries(e) =>
      if !j.JObject? || !U.UniqueKeys(j.members) then Spec.None
      else var es := DecodeEntries(gen, env, e, j.members, {}); if es.Some? then Spec.Some(Dict(env.order(es.value))) else Spec.None
    case OrNull(i) =>
      if j.JNull? then Spec.Some(Null)
      else var v := Decode(gen, env, i, j); if v.Some? then Spec.Some(Value(v.value)) else Spec.None
  }

  function DecodeItems(gen: seq<Method>, env: Env, e: Type, js: seq<Json>): Option<seq<Val>>
    decreases js, 0
  {
    if |js| == 0 then Spec.Some([])
    else
      var v := Decode(gen, env, e, js[0]);
      var rest := DecodeItems(gen, env, e, js[1..]);
      if v.Some? && rest.Some? then Spec.Some([v.value] + rest.value) else Spec.None
  }

  // The loops of MapCodec and ReadAdditional, which skips the consumed members.
  function DecodeEntries(gen: seq<Method>, env: Env, e: Type, ms: Object, skip: set<string>): Option<Entries>
    decreases ms, 0
  {
    if |ms| == 0 then Spec.Some([])
    else
      assert ms[0].1 < ms[0];
      var rest := DecodeEntries(gen, env, e, ms[1..], skip);
      if ms[0].0 in skip then rest
      else
      var v := Decode(gen, env, e, ms[0].1);
      if v.Some? && rest.Some? then Spec.Some([(ms[0].0, v.value)] + rest.value) else Spec.None
  }

  // NewObjectReader fails for a repeated name; then the statements run.
  function Unmarshal(gen: seq<Method>, env: Env, m: Method, j: Json): Option<Val>
    decreases j, 0
  {
    match m
    case ListMethod(e) =>
      if !j.JArray? then Spec.None
      else var vs := DecodeItems(gen, env, e, j.items); if vs.Some? then Spec.Some(Array(vs.value)) else Spec.None
    case ObjectMethod(n, decoding, _) =>
      if !j.JObject? || !U.UniqueKeys(j.members) then Spec.None
      else
        var r := RunReads(gen, env, decoding, Reader(j.members, {}, seq(n, i => Nil), [], false));
        if r.failed then Spec.None else Spec.Some(Struct(r.fields, env.order(r.extra)))
  }

  function RunReads(gen: seq<Method>, env: Env, rs: seq<Read>, r: Reader): (r': Reader)
    ensures r'.ms == r.ms
    decreases r.ms, 3, rs
  {
    if |rs| == 0 then r else RunReads(gen, env, rs[1..], RunRead(gen, env, rs[0], r))
  }

  function Fail(r: Reader): Reader { r.(failed := true) }

  // out.F = v
  function Assign(r: Reader, field: nat, v: Val): Reader {
    if field < |r.fields| then r.(fields := r.fields[field := v]) else Fail(r)
  }

  function RunRead(gen: seq<Method>, env: Env, s: Read, r: Reader): (r': Reader)
    ensures r'.ms == r.ms
    decreases r.ms, 2
  {
    match s
    case ReadRequired(name, field, t) =>
      GetSmaller(r.ms, name);
      var raw := U.Get(r.ms, name);
      if raw.None? then Fail(r)
      else
        var v := Decode(gen, env, t, raw.value);
        var r1 := r.(consumed := r.consumed + {name});
        if v.None? then Fail(r1) else Assign(r1, field, v.value)
    case ReadOptional(name, field, t) =>
      GetSmaller(r.ms, name);
      var raw := U.Get(r.ms, name);
      if raw.None? then Assign(r, field, Nil)
      else
        var v := Decode(gen, env, t, raw.value);
        var r1 := r.(consumed := r.consumed + {name});
        if v.None? then Fail(r1) else Assign(r1, field, Set(v.value))
    case ReadLiteral(name, codec, value) =>
      var raw := U.Get(r.ms, name);
      if raw.None? || env.dec(codec, raw.value) != Spec.Some(value) then Fail(r) else r.(consumed := r.consumed + {name})
    case ReadNever(name) => if U.Has(r.ms, name) then Fail(r) else r
    case Ignore(names) => r.(consumed := r.consumed + set i | 0 <= i < |names| && U.Has(r.ms, names[i]) :: names[i])
    case ReadAdditional(t) =>
      var es := DecodeEntries(gen, env, t, r.ms, r.consumed);
      var r1 := r.(consumed := r.consumed + set i | 0 <= i < |r.ms| :: r.ms[i].0);
      if es.None? then Fail(r1) else r1.(extra := es.value)
    case Finish(reject) => if reject && !Declared(r.ms, r.consumed) then Fail(r) else r
  }

  // codec.Encode, where a declared type runs its MarshalJSON.
  function Encode(gen: seq<Method>, env: Env, t: Type, v: Val): Option<Json>
    decreases v, 5, t
  {
    match t
    case Leaf(n) => env.enc(n, v)
    case Named(d) => if d >= |gen| || !v.Of? then Spec.None else Marshal(gen, env, gen[d], v.d)
    case Items(e) =>
      if !v.Array? then Spec.None
      else var js := EncodeItems(gen, env, e, v.items); if js.Some? then Spec.Some(U.JArray(js.value)) else Spec.None
    case Entries(e) =>
      if !v.Dict? then Spec.None
      else var ms := EncodeEntries(gen, env, e, v.entries); if ms.Some? then Spec.Some(U.JObject(ms.value)) else Spec.None
    case OrNull(i) => if v.Null? then Spec.Some(U.JNull) else if v.Value? then Encode(gen, env, i, v.v) else Spec.None
  }

  function EncodeItems(gen: seq<Method>, env: Env, e: Type, vs: seq<Val>): Option<seq<Json>>
    decreases vs, 0
  {
    if |vs| == 0 then Spec.Some([])
    else
      var j := Encode(gen, env, e, vs[0]);
      var rest := EncodeItems(gen, env, e, vs[1..]);
      if j.Some? && rest.Some? then Spec.Some([j.value] + rest.value) else Spec.None
  }

  function EncodeEntries(gen: seq<Method>, env: Env, e: Type, es: Entries): Option<Object>
    decreases es, 0
  {
    if |es| == 0 then Spec.Some([])
    else
      assert es[0].1 < es[0];
      var j := Encode(gen, env, e, es[0].1);
      var rest := EncodeEntries(gen, env, e, es[1..]);
      if j.Some? && rest.Some? then Spec.Some([(es[0].0, j.value)] + rest.value) else Spec.None
  }

  function Marshal(gen: seq<Method>, env: Env, m: Method, v: Val): Option<Json>
    decreases v, 4
  {
    match m
    case ListMethod(e) =>
      if !v.Array? then Spec.None
      else var js := EncodeItems(gen, env, e, v.items); if js.Some? then Spec.Some(U.JArray(js.value)) else Spec.None
    case ObjectMethod(_, _, encoding) =>
      if !v.Struct? then Spec.None
      else var ms := RunWrites(gen, env, encoding, v); if ms.Some? then Spec.Some(U.JObject(ms.value)) else Spec.None
  }

  // The members that the statements write, in order.
  function RunWrites(gen: seq<Method>, env: Env, ws: seq<Write>, v: Val): Option<Object>
    requires v.Struct?
    decreases v, 3, ws
  {
    if |ws| == 0 then Spec.Some([])
    else
      var ms := RunWrite(gen, env, ws[0], v);
      var rest := RunWrites(gen, env, ws[1..], v);
      if ms.Some? && rest.Some? then Spec.Some(ms.value + rest.value) else Spec.None
  }

  function RunWrite(gen: seq<Method>, env: Env, w: Write, v: Val): Option<Object>
    requires v.Struct?
    decreases v, 2
  {
    var (fields, extra) := (v.fields, v.extra);
    match w
    case WriteField(name, f, t) => if f < |fields| then Member(name, Encode(gen, env, t, fields[f])) else Spec.None
    case WriteOptionalField(name, f, t) =>
      if f < |fields| && fields[f].Nil? then Spec.Some([])
      else if f < |fields| && fields[f].Set? then Member(name, Encode(gen, env, t, fields[f].v))
      else Spec.None
    case WriteOptionalOrNull(name, f, t) =>
      if f < |fields| && fields[f].Nil? then Spec.Some([(name, U.JNull)])
      else if f < |fields| && fields[f].Set? then Member(name, Encode(gen, env, t, fields[f].v))
      else Spec.None
    case WriteLiteral(name, codec, value) => Member(name, env.enc(codec, value))
    case WriteAdditional(t, declared) =>
      if exists i | 0 <= i < |extra| :: extra[i].0 in declared then Spec.None else EncodeEntries(gen, env, t, extra)
  }

  function Member(name: string, j: Option<Json>): Option<Object> {
    if j.Some? then Spec.Some([(name, j.value)]) else Spec.None
  }
}
