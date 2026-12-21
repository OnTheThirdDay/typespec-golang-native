// What unions mean: which variant a JSON value is read as, and what a union value is written as.
// Also the models of the runtime functions generated unions call.
//
// Trusted: this is the specification of Unions.dfy.
module UnionSpec {
  import Spec

  type Option<T> = Spec.Option<T>

  // ------------------------------------------------------------------ JSON

  datatype Json =
    | JNull
    | JBool(b: bool)
    | JNumber(r: real)
    | JString(s: string)
    | JArray(items: seq<Json>)
    | JObject(members: Object)

  // The members of an object, in order.
  type Object = seq<(string, Json)>

  datatype Kind = KObject | KArray | KString | KNumber | KBool | KNull

  function KindOf(j: Json): Kind {
    match j
    case JNull => KNull
    case JBool(_) => KBool
    case JNumber(_) => KNumber
    case JString(_) => KString
    case JArray(_) => KArray
    case JObject(_) => KObject
  }

  predicate Has(o: Object, name: string) { exists i | 0 <= i < |o| :: o[i].0 == name }

  predicate UniqueKeys(o: Object) { forall i, j | 0 <= i < j < |o| :: o[i].0 != o[j].0 }

  // The value of a member.
  function Get(o: Object, name: string): Option<Json> {
    if |o| == 0 then Spec.None else if o[0].0 == name then Spec.Some(o[0].1) else Get(o[1..], name)
  }

  // o without a member (tsgo.StripProperty).
  function Without(o: Object, name: string): Object {
    if |o| == 0 then [] else (if o[0].0 == name then [] else [o[0]]) + Without(o[1..], name)
  }

  // ------------------------------------------------------------------ which kinds a type reads

  // What decoding a type does, as far as kinds matter.
  datatype Reader =
    | Codec(id: nat, kinds: set<Kind>) // a codec; it reads only values of these kinds
    | Nullable(inner: Reader)
    | Named(decl: nat)

  datatype ReaderDecl = Single(r: Reader) | AnyOf(variants: seq<Reader>)

  // Which values the codecs read. It is open, except for the kinds they are declared with.
  type Reads = (nat, Json) -> bool

  ghost predicate KindsHold(codecs: Reads, r: Reader)
    decreases r
  {
    match r
    case Codec(id, kinds) => forall j :: codecs(id, j) ==> KindOf(j) in kinds
    case Nullable(i) => KindsHold(codecs, i)
    case Named(_) => true
  }

  // r decodes j, through at most depth named types.
  ghost predicate Decodes(ds: seq<ReaderDecl>, codecs: Reads, r: Reader, j: Json, depth: nat)
    decreases depth, r
  {
    match r
    case Codec(id, _) => codecs(id, j)
    case Nullable(i) => j.JNull? || Decodes(ds, codecs, i, j, depth)
    case Named(d) =>
      depth > 0 && d < |ds|
      && match ds[d]
         case Single(s) => Decodes(ds, codecs, s, j, depth - 1)
         case AnyOf(vs) => exists i: nat | i < |vs| :: Decodes(ds, codecs, vs[i], j, depth - 1)
  }

  // ------------------------------------------------------------------ choosing a variant

  // What happens when a variant is tried: it does not decode; it decodes and violates a
  // constraint; it is valid; it is valid and writes back the same JSON.
  datatype Outcome = Fails | Invalid | Valid | Exact

  predicate First(os: seq<Outcome>, i: nat, o: Outcome) {
    i < |os| && os[i] == o && forall k | 0 <= k < i :: os[k] != o
  }

  // The variant that must be chosen: the first exact one, else the first valid one, else the
  // first that decodes (Validate then reports its violations).
  predicate MustChoose(os: seq<Outcome>, r: Option<nat>) {
    if Exact in os then r.Some? && First(os, r.value, Exact)
    else if Valid in os then r.Some? && First(os, r.value, Valid)
    else if Invalid in os then r.Some? && First(os, r.value, Invalid)
    else r.None?
  }

  predicate IsValid(o: Outcome) { o.Valid? || o.Exact? }

  // With @oneOf: the only valid variant. Several are an error; with none, as above.
  predicate MustChooseOne(os: seq<Outcome>, r: Option<nat>) {
    if exists i, k | 0 <= i < k < |os| :: IsValid(os[i]) && IsValid(os[k]) then r.None?
    else if exists i | 0 <= i < |os| :: IsValid(os[i]) then r.Some? && r.value < |os| && IsValid(os[r.value])
    else if Invalid in os then r.Some? && First(os, r.value, Invalid)
    else r.None?
  }

  // tsgo.DecodeUnion: the loop over the variants from i, with the first valid and the first
  // invalid variant so far. skip: the variant does not read the kind of the value.
  function DecodeUnion(os: seq<Outcome>, skip: seq<bool>, i: nat, valid: Option<nat>, invalid: Option<nat>): Option<nat>
    requires |skip| == |os| && i <= |os|
    decreases |os| - i
  {
    if i == |os| then (if valid.Some? then valid else invalid)
    else if skip[i] then DecodeUnion(os, skip, i + 1, valid, invalid)
    else
      match os[i]
      case Fails => DecodeUnion(os, skip, i + 1, valid, invalid)
      case Invalid => DecodeUnion(os, skip, i + 1, valid, if invalid.None? then Spec.Some(i) else invalid)
      case Exact => Spec.Some(i)
      case Valid => DecodeUnion(os, skip, i + 1, if valid.None? then Spec.Some(i) else valid, invalid)
  }

  // tsgo.DecodeOneOfUnion: accepted counts the valid variants.
  function DecodeOneOf(os: seq<Outcome>, skip: seq<bool>, i: nat, accepted: nat, valid: Option<nat>, invalid: Option<nat>): Option<nat>
    requires |skip| == |os| && i <= |os|
    decreases |os| - i
  {
    if i == |os| then (if accepted > 1 then Spec.None else if valid.Some? then valid else invalid)
    else if skip[i] then DecodeOneOf(os, skip, i + 1, accepted, valid, invalid)
    else
      match os[i]
      case Fails => DecodeOneOf(os, skip, i + 1, accepted, valid, invalid)
      case Invalid => DecodeOneOf(os, skip, i + 1, accepted, valid, if invalid.None? then Spec.Some(i) else invalid)
      case _ => DecodeOneOf(os, skip, i + 1, accepted + 1, if valid.None? then Spec.Some(i) else valid, invalid)
  }

  // ------------------------------------------------------------------ discriminated unions

  // How the JSON objects of a type use the discriminator property.
  datatype Layout =
    | Constant(value: string)    // a required property with this literal value
    | Variable                   // a declared property of any value, or an optional one
    | Undeclared(open: bool)     // no such property; open: additional properties can have its name
    | Choice(of: seq<Layout>)    // one of several types (a nested hierarchy)
    | NoObject                   // not an object

  // o is an encoding of a value of the type.
  ghost predicate Encoding(l: Layout, prop: string, o: Object) {
    UniqueKeys(o)
    && match l
       case Constant(v) => Get(o, prop) == Spec.Some(JString(v))
       case Variable => true
       case Undeclared(open) => open || !Has(o, prop)
       case Choice(of) => exists i | 0 <= i < |of| :: Encoding(of[i], prop, o)
       case NoObject => false
  }

  // The type declares the property (its decoder needs it), or not (its decoder would report or
  // keep it as an additional property).
  ghost predicate DeclaresIn(l: Layout) {
    match l
    case Constant(_) => true
    case Variable => true
    case Undeclared(_) => false
    case Choice(of) => forall i | 0 <= i < |of| :: DeclaresIn(of[i])
    case NoObject => false
  }

  ghost predicate LacksIt(l: Layout) {
    match l
    case Undeclared(_) => true
    case Choice(of) => forall i | 0 <= i < |of| :: LacksIt(of[i])
    case _ => false
  }

  // How a variant's object is written.
  datatype Write =
    | AsIs                  // it has the right discriminator
    | Checked               // it must have the right discriminator: an error if not
    | Added(mayHave: bool)  // the discriminator is put in front, and removed when reading;
                            // mayHave: an error if an additional property has its name

  // Named variants have distinct tags. A fallback variant takes the other tags.
  datatype Union = Union(prop: string, envelope: Option<string>, tags: seq<string>, writes: seq<Write>, fallback: bool)

  datatype Result<T> = Ok(value: T) | Err

  // The generated MarshalJSON, given the JSON of the held variant k (|tags| is the fallback).
  function Marshal(u: Union, k: nat, b: Json): Result<Json>
    requires |u.writes| == |u.tags|
  {
    if k < |u.tags| then
      if u.envelope.Some? then Ok(JObject([(u.prop, JString(u.tags[k])), (u.envelope.value, b)]))
      else if !b.JObject? then Err
      else
        match u.writes[k]
        case AsIs => Ok(b)
        case Checked => if Get(b.members, u.prop) == Spec.Some(JString(u.tags[k])) then Ok(b) else Err
        case Added(mayHave) => if mayHave && Has(b.members, u.prop) then Err else Ok(JObject([(u.prop, JString(u.tags[k]))] + b.members))
    else if k == |u.tags| && u.fallback && b.JObject? then
      var tag := Get(b.members, u.prop);
      if tag.Some? && tag.value.JString? && tag.value.s !in u.tags then Ok(b) else Err
    else Err
  }

  function Index(tags: seq<string>, tag: string): (i: nat)
    ensures i <= |tags| && (i < |tags| ==> tags[i] == tag) && (i == |tags| ==> tag !in tags)
  {
    if |tags| == 0 then 0 else if tags[0] == tag then 0 else 1 + Index(tags[1..], tag)
  }

  // The generated UnmarshalJSON: the variant, and the JSON its codec decodes.
  function Unmarshal(u: Union, j: Json): Result<(nat, Json)>
    requires |u.writes| == |u.tags|
  {
    if !j.JObject? || !UniqueKeys(j.members) then Err
    else
      var tag := Get(j.members, u.prop);
      if tag.None? || !tag.value.JString? then Err
      else
        var k := Index(u.tags, tag.value.s);
        if u.envelope.Some? then
          var payload := Get(j.members, u.envelope.value);
          if k == |u.tags| || payload.None? then Err else Ok((k, payload.value))
        else if k == |u.tags| then (if u.fallback then Ok((k, j)) else Err)
        else if u.writes[k].Added? then Ok((k, JObject(Without(j.members, u.prop))))
        else Ok((k, j))
  }
}
