// Model of the Go side: the Go types constraints apply to, the checks the emitter writes into
// ValidateWith methods, what those checks report when they run, and how Go values and JSON
// values correspond.
//
// Trusted. Each Check corresponds to one runtime helper call (runtime/validate.go) that the
// emitter prints (GoModelGenerator.emitConstraintChecks, src/model.ts); Reports states what that
// helper records, and must agree with the helper's Go source (pinned by
// runtime/gomodel_test.go). Encodes and Decodes state what encoding/json and the tsgo codecs do.
module GoModel {
  import opened Spec

  type byte = b: int | 0 <= b < 256

  datatype IntKind = Int8 | Int16 | Int32 | Int64 | Uint8 | Uint16 | Uint32 | Uint64

  function Lo(k: IntKind): int {
    match k
    case Int8 => -0x80
    case Int16 => -0x8000
    case Int32 => -0x8000_0000
    case Int64 => -0x8000_0000_0000_0000
    case _ => 0
  }

  function Hi(k: IntKind): int {
    match k
    case Int8 => 0x7F
    case Int16 => 0x7FFF
    case Int32 => 0x7FFF_FFFF
    case Int64 => 0x7FFF_FFFF_FFFF_FFFF
    case Uint8 => 0xFF
    case Uint16 => 0xFFFF
    case Uint32 => 0xFFFF_FFFF
    case Uint64 => 0xFFFF_FFFF_FFFF_FFFF
  }

  predicate IsSigned(k: IntKind) { Lo(k) < 0 }

  // Arbitrary-precision numbers: tsgo.Integer and tsgo.Decimal.
  datatype BigKind = Integer | Decimal

  // The Go type a constraint is checked on (for a named scalar, its base type).
  datatype GoType =
    | GoString               // string (and named string types)
    | GoSlice                // []T
    | GoInt(k: IntKind)      // int8 … uint64
    | GoFloat(f32: bool)     // float32 (f32) or float64
    | GoBig(b: BigKind)      // tsgo.Integer, tsgo.Decimal
    | GoOther                // any other type: no constraint applies

  // The precision numbers of the type are compared at (Spec.Precision).
  function PrecisionOf(t: GoType): Precision {
    match t
    case GoFloat(f32) => if f32 then Binary32 else Binary64
    case _ => Exact
  }

  // Largest Go int on every platform: length and item limits are printed as Go int constants,
  // and int has 32 bits on 32-bit platforms (the generated code is tested with GOARCH=386).
  const MaxGoInt: int := 0x7FFF_FFFF

  // How a value is converted for an exact comparison (*big.Rat).
  datatype ExactConv =
    | FromInteger   // tsgo.IntegerRat(x)
    | FromDecimal   // tsgo.DecimalRat(x)
    | FromInt64     // new(big.Rat).SetInt64(int64(x))
    | FromUint64    // new(big.Rat).SetUint64(uint64(x))
    | FromFloat64   // new(big.Rat).SetFloat64(float64(x))

  // A generated check: one runtime helper call. slot is the declared constraint it checks.
  datatype Check =
    | CMinLength(n: nat)            // tsgo.MinLength(v, s, n)
    | CMaxLength(n: nat)            // tsgo.MaxLength(v, s, n)
    | CPattern(p: string)           // tsgo.Pattern(v, s, <regexp compiled for pattern p>)
    | CMinItems(n: nat)             // tsgo.MinItems(v, xs, n)
    | CMaxItems(n: nat)             // tsgo.MaxItems(v, xs, n)
    // tsgo.Minimum(v, x, K(bound), exclusive) / tsgo.Maximum(...), K the integer type
    | CIntBound(k: IntKind, isMax: bool, exclusive: bool, bound: int, slot: Slot)
    // tsgo.Minimum(v, x, F(text), exclusive) / tsgo.Maximum(...), F float32 or float64: the Go
    // constant F(text) is text rounded to F (it compiles only when that is finite)
    | CFloatBound(f32: bool, isMax: bool, exclusive: bool, text: string, slot: Slot)
    // tsgo.MinimumRat(v, <conv of x>, tsgo.RatBound(text), exclusive) / tsgo.MaximumRat(...)
    | CExactBound(conv: ExactConv, isMax: bool, exclusive: bool, text: string, slot: Slot)

  function SlotOf(chk: Check): Slot {
    match chk
    case CMinLength(_) => MinLength
    case CMaxLength(_) => MaxLength
    case CPattern(p) => Pattern(p)
    case CMinItems(_) => MinItems
    case CMaxItems(_) => MaxItems
    case CIntBound(_, _, _, _, s) => s
    case CFloatBound(_, _, _, _, s) => s
    case CExactBound(_, _, _, _, s) => s
  }

  // A Go value, as far as the checks see it.
  datatype GoValue =
    | GString(bytes: seq<byte>) // a Go string: any bytes
    | GSlice(len: nat)          // a slice (nil included): its length
    | GInt(x: int)
    | GBig(r: real)             // the exact value of a tsgo.Integer or tsgo.Decimal
    | GFloat(f: real)           // the value of a finite float32 or float64

  // ------------------------------------------------------------------ UTF-8

  function EncodeRune(c: CodePoint): seq<byte> {
    if c < 0x80 then [c]
    else if c < 0x800 then [0xC0 + c / 64, 0x80 + c % 64]
    else if c < 0x10000 then [0xE0 + c / 4096, 0x80 + (c / 64) % 64, 0x80 + c % 64]
    else [0xF0 + c / 262144, 0x80 + (c / 4096) % 64, 0x80 + (c / 64) % 64, 0x80 + c % 64]
  }

  // UTF-8 encoding: what decoding a JSON string into a Go string yields.
  function Utf8Encode(cps: seq<CodePoint>): seq<byte> {
    if |cps| == 0 then [] else EncodeRune(cps[0]) + Utf8Encode(cps[1..])
  }

  // utf8.DecodeRune: the first rune of s and its width. An invalid or truncated encoding
  // (overlong, surrogate, beyond U+10FFFF) decodes as U+FFFD of width 1.
  function DecodeRune(s: seq<byte>): (r: (CodePoint, nat))
    requires |s| > 0
    ensures 1 <= r.1 <= |s|
  {
    var b0: int := s[0];
    if b0 < 0x80 then (b0, 1)
    else if b0 < 0xC2 || b0 > 0xF4 then (0xFFFD, 1)
    else
      var n := if b0 < 0xE0 then 2 else if b0 < 0xF0 then 3 else 4;
      var lo := if b0 == 0xE0 then 0xA0 else if b0 == 0xF0 then 0x90 else 0x80;
      var hi := if b0 == 0xED then 0x9F else if b0 == 0xF4 then 0x8F else 0xBF;
      if |s| < n || s[1] < lo || s[1] > hi then (0xFFFD, 1)
      else if n == 2 then ((b0 - 0xC0) * 64 + (s[1] as int - 0x80), 2)
      else if s[2] < 0x80 || s[2] > 0xBF then (0xFFFD, 1)
      else if n == 3 then ((b0 - 0xE0) * 4096 + (s[1] as int - 0x80) * 64 + (s[2] as int - 0x80), 3)
      else if s[3] < 0x80 || s[3] > 0xBF then (0xFFFD, 1)
      else ((b0 - 0xF0) * 262144 + (s[1] as int - 0x80) * 4096 + (s[2] as int - 0x80) * 64 + (s[3] as int - 0x80), 4)
  }

  // The runes of a Go string, as utf8.DecodeRuneInString steps through it. This is what
  // utf8.RuneCountInString counts, what encoding/json writes for the string (invalid bytes as
  // U+FFFD), and what package regexp matches against.
  function Utf8Decode(s: seq<byte>): seq<CodePoint>
    decreases |s|
  {
    if |s| == 0 then [] else var (c, w) := DecodeRune(s); [c] + Utf8Decode(s[w..])
  }

  function RuneCount(s: seq<byte>): nat { |Utf8Decode(s)| }

  // ------------------------------------------------------------------ the runtime helpers

  // How the regular expression the emitter compiles for a declared pattern matches Go strings.
  type GoMatcher = (string, seq<byte>) -> bool

  // The keyword tsgo.Minimum/Maximum(Rat) record, by their exclusive flag.
  function BoundName(isMax: bool, exclusive: bool): string {
    if isMax then (if exclusive then "exclusiveMaximum" else "maximum")
    else (if exclusive then "exclusiveMinimum" else "minimum")
  }

  // The comparison tsgo.Minimum/Maximum(Rat) record a violation for.
  predicate BoundFails(isMax: bool, exclusive: bool, x: real, bound: real) {
    if isMax then (if exclusive then !(x < bound) else x > bound)
    else (if exclusive then !(x > bound) else x < bound)
  }

  // The value a conversion for an exact comparison yields, when it applies to g.
  function ExactValue(conv: ExactConv, g: GoValue): Option<real> {
    match conv
    case FromInteger => if g.GBig? then Some(g.r) else None
    case FromDecimal => if g.GBig? then Some(g.r) else None
    case FromInt64 => if g.GInt? then Some(g.x as real) else None
    case FromUint64 => if g.GInt? then Some(g.x as real) else None
    case FromFloat64 => if g.GFloat? then Some(g.f) else None
  }

  // What the helper call chk records when run on g: nothing, or one violation (keyword and
  // limit). Ill-typed calls (which would not compile) record nothing.
  ghost function Reports(chk: Check, g: GoValue, re: GoMatcher): seq<Report> {
    match chk
    // if l := utf8.RuneCountInString(s); l < n { v.addValue("minLength", n, ...) }
    case CMinLength(n) =>
      if g.GString? && RuneCount(g.bytes) < n then [Report("minLength", LNum(n as real))] else []
    // if l := utf8.RuneCountInString(s); l > n { v.addValue("maxLength", n, ...) }
    case CMaxLength(n) =>
      if g.GString? && RuneCount(g.bytes) > n then [Report("maxLength", LNum(n as real))] else []
    // if !re.MatchString(s) { v.addValue("pattern", <declared pattern>, ...) }
    case CPattern(p) =>
      if g.GString? && !re(p, g.bytes) then [Report("pattern", LPattern(p))] else []
    // if len(xs) < n { v.addValue("minItems", n, ...) }
    case CMinItems(n) =>
      if g.GSlice? && g.len < n then [Report("minItems", LNum(n as real))] else []
    // if len(xs) > n { v.addValue("maxItems", n, ...) }
    case CMaxItems(n) =>
      if g.GSlice? && g.len > n then [Report("maxItems", LNum(n as real))] else []
    // compares x with bound in the integer type; records the bound
    case CIntBound(_, isMax, exclusive, bound, _) =>
      if g.GInt? && BoundFails(isMax, exclusive, g.x as real, bound as real)
      then [Report(BoundName(isMax, exclusive), LNum(bound as real))] else []
    // compares x with the constant F(text), text rounded to F; records that constant
    case CFloatBound(f32, isMax, exclusive, text, _) =>
      var rb := RoundBinary(f32, if ParseDecimal(text).Some? then ParseDecimal(text).value else 0.0);
      if ParseDecimal(text).Some? && rb.Fin? && g.GFloat? && BoundFails(isMax, exclusive, g.f, rb.x)
      then [Report(BoundName(isMax, exclusive), LNum(rb.x))] else []
    // c := x.Cmp(bound), exact; records bound.RatString(), which denotes the bound.
    // tsgo.RatBound(text) is big.Rat.SetString(text): the number ParseDecimal gives.
    case CExactBound(conv, isMax, exclusive, text, _) =>
      var x := ExactValue(conv, g);
      if x.Some? && ParseDecimal(text).Some? && BoundFails(isMax, exclusive, x.value, ParseDecimal(text).value)
      then [Report(BoundName(isMax, exclusive), LNum(ParseDecimal(text).value))] else []
  }

  // What a sequence of checks records, in order.
  ghost function ReportsAll(checks: seq<Check>, g: GoValue, re: GoMatcher): seq<Report> {
    if |checks| == 0 then [] else Reports(checks[0], g, re) + ReportsAll(checks[1..], g, re)
  }

  // ------------------------------------------------------------------ values and JSON

  // g is a value of Go type t (every value of the type, not only decoded ones: applications
  // build values too, such as responses).
  ghost predicate WellTyped(t: GoType, g: GoValue) {
    match t
    case GoString => g.GString?
    case GoSlice => g.GSlice?
    case GoInt(k) => g.GInt? && Lo(k) <= g.x <= Hi(k)
    case GoFloat(f32) => g.GFloat? && RoundBinary(f32, g.f) == Fin(g.f)
    case GoBig(_) => g.GBig?
    case GoOther => false
  }

  // Encoding g (of Go type t) writes the JSON value v. A string's invalid bytes become U+FFFD; a
  // nil slice encodes as [] (tsgo.ArrayCodec); a float encodes as a decimal that reads back as
  // the same float (strconv's shortest formatting; NaN and infinities do not encode).
  ghost predicate Encodes(t: GoType, g: GoValue, v: Value) {
    match t
    case GoString => g.GString? && v == VString(Utf8Decode(g.bytes))
    case GoSlice => g.GSlice? && v == VArray(g.len)
    case GoInt(_) => g.GInt? && v == VNumber(g.x as real)
    case GoFloat(f32) => g.GFloat? && v.VNumber? && RoundBinary(f32, v.r) == Fin(g.f)
    case GoBig(_) => g.GBig? && v == VNumber(g.r)
    case GoOther => false
  }

  // Decoding the JSON value v into Go type t yields g (values it rejects are never validated).
  // Strings decode to their UTF-8 encoding; integer types accept only integers in their range;
  // floats round to the nearest float (strconv.ParseFloat), and numbers that overflow are
  // rejected; tsgo.Integer and tsgo.Decimal keep the exact value.
  ghost predicate Decodes(t: GoType, v: Value, g: GoValue) {
    match t
    case GoString => v.VString? && g == GString(Utf8Encode(v.cps))
    case GoSlice => v.VArray? && g == GSlice(v.len)
    case GoInt(k) => v.VNumber? && g.GInt? && v.r == g.x as real && Lo(k) <= g.x <= Hi(k)
    case GoFloat(f32) => v.VNumber? && g.GFloat? && RoundBinary(f32, v.r) == Fin(g.f)
    case GoBig(_) => v.VNumber? && g == GBig(v.r)
    case GoOther => false
  }

  // The regular expression compiled for a pattern matches a Go string exactly when the declared
  // pattern matches the string's runes. Regex.PatternsAreFaithful proves it for the translation
  // the emitter uses.
  ghost predicate RegexFaithful(re: GoMatcher, m: Matcher) {
    forall p: string, s: seq<byte> :: re(p, s) == m(p, Utf8Decode(s))
  }

  // ------------------------------------------------------------------ facts about the model

  lemma DecodeEncodeRune(c: CodePoint, rest: seq<byte>)
    ensures |EncodeRune(c)| > 0
    ensures DecodeRune(EncodeRune(c) + rest) == (c, |EncodeRune(c)|)
  {
    var e := EncodeRune(c);
    var s := e + rest;
    assert forall j | 0 <= j < |e| :: s[j] == e[j];
    if c < 0x80 {
    } else if c < 0x800 {
      assert c == (c / 64) * 64 + c % 64;
    } else if c < 0x10000 {
      assert c / 64 == (c / 4096) * 64 + (c / 64) % 64;
      assert c == (c / 64) * 64 + c % 64;
      if c < 0x1000 { assert c / 4096 == 0; assert (c / 64) % 64 >= 32; }
      if 0xD000 <= c < 0xE000 { assert c / 4096 == 13; assert c < 0xD800; assert (c / 64) % 64 < 32; }
    } else {
      assert c / 4096 == (c / 262144) * 64 + (c / 4096) % 64;
      assert c / 64 == (c / 4096) * 64 + (c / 64) % 64;
      assert c == (c / 64) * 64 + c % 64;
      if c < 0x40000 { assert c / 262144 == 0; assert (c / 4096) % 64 >= 16; }
      if c >= 0x100000 { assert c / 262144 == 4; assert (c / 4096) % 64 < 16; }
    }
  }

  // Decoding a UTF-8 encoding gives back the code points.
  lemma DecodeEncode(cps: seq<CodePoint>)
    ensures Utf8Decode(Utf8Encode(cps)) == cps
  {
    if |cps| > 0 {
      var e := EncodeRune(cps[0]);
      var rest := Utf8Encode(cps[1..]);
      DecodeEncodeRune(cps[0], rest);
      assert (e + rest)[|e|..] == rest;
      DecodeEncode(cps[1..]);
    }
  }

  // The JSON value json.Marshal writes for g: a string's invalid bytes as U+FFFD, a float as the
  // decimal that reads back as the same float.
  function JsonOf(g: GoValue): Value {
    match g
    case GString(b) => VString(Utf8Decode(b))
    case GSlice(n) => VArray(n)
    case GInt(x) => VNumber(x as real)
    case GBig(r) => VNumber(r)
    case GFloat(f) => VNumber(f)
  }

  // Every value of a Go type has JSON, which encodes it.
  lemma JsonOfEncodes(t: GoType, g: GoValue)
    requires WellTyped(t, g)
    ensures Encodes(t, g, JsonOf(g))
  {
  }

  // A decoded value is a value of its type, and the value it was decoded from is an encoding
  // of it: so what holds for every encoding of every value holds for decoded values.
  lemma DecodedIsEncoded(t: GoType, v: Value, g: GoValue)
    requires Decodes(t, v, g)
    ensures WellTyped(t, g) && Encodes(t, g, v)
  {
    match t
    case GoString => DecodeEncode(v.cps);
    case GoFloat(f32) => RoundIdempotent(f32, v.r);
    case _ =>
  }
}
