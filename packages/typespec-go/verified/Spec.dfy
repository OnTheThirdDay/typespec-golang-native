// Reference semantics of the TypeSpec value constraints, on JSON values.
//
// This module is the specification: it says, without reference to Go, which JSON values satisfy
// which declared constraints, and which violations a validator reports, in which order. It is
// trusted, so it is kept small and close to JSON Schema 2020-12, whose keywords the TypeSpec
// decorators map to:
//
//   @minLength/@maxLength          minLength/maxLength   (length in Unicode code points)
//   @pattern                       pattern               (abstract here: see Matcher)
//   @minItems/@maxItems            minItems/maxItems
//   @minValue/@maxValue            minimum/maximum
//   @minValueExclusive/...         exclusiveMinimum/exclusiveMaximum
//
// As in JSON Schema, a keyword holds for a value of another kind (minLength on a number).
//
// Numbers are compared exactly, except on the binary floating-point types (float32, float64):
// there, value and bound are each first rounded to the type, as IEEE 754 does when a JSON
// number is read into it, and the roundings are compared. (So @maxValue(0.1) on a float32
// accepts 0.1, which is stored as 0.100000001490116…, and every JSON number that rounds to it.)
module Spec {

  datatype Option<T> = None | Some(value: T)

  // ------------------------------------------------------------------ decimal texts

  // The text of a numeric bound, as the emitter receives it from TypeSpec (Numeric.toString):
  //
  //   -?D+(.D+)?([eE][+-]?D+)?      D a decimal digit
  //
  // denotes sign * (integer part . fraction) * 10^exponent. Other texts denote nothing.

  function Pow10(n: nat): (r: nat)
    ensures r > 0
  {
    if n == 0 then 1 else 10 * Pow10(n - 1)
  }

  predicate IsDigit(ch: char) { '0' <= ch <= '9' }

  predicate AllDigits(s: string) { forall i | 0 <= i < |s| :: IsDigit(s[i]) }

  function DigitsValue(s: string): nat
    requires AllDigits(s)
  {
    if |s| == 0 then 0 else 10 * DigitsValue(s[..|s| - 1]) + (s[|s| - 1] as int - '0' as int)
  }

  // Length of the longest prefix of s made of digits.
  function DigitRun(s: string): (n: nat)
    ensures n <= |s| && AllDigits(s[..n])
    ensures n < |s| ==> !IsDigit(s[n])
  {
    if |s| == 0 || !IsDigit(s[0]) then 0
    else
      var n := 1 + DigitRun(s[1..]);
      assert s[..n] == [s[0]] + s[1..][..n - 1];
      n
  }

  // [eE][+-]?D+ (the whole of s), as a signed exponent.
  function ParseExponent(s: string): Option<int> {
    if |s| < 2 || (s[0] != 'e' && s[0] != 'E') then None
    else
      var neg := s[1] == '-';
      var digits := if s[1] == '-' || s[1] == '+' then s[2..] else s[1..];
      if |digits| == 0 || !AllDigits(digits) then None
      else
        var d: int := DigitsValue(digits);
        Some(if neg then -d else d)
  }

  function ParseDecimal(s: string): Option<real> {
    var neg := |s| > 0 && s[0] == '-';
    var a := if neg then s[1..] else s;
    var n1 := DigitRun(a);
    if n1 == 0 then None
    else
      var intPart := a[..n1];
      var rest := a[n1..];
      var hasFrac := |rest| > 0 && rest[0] == '.';
      var n2 := if hasFrac then DigitRun(rest[1..]) else 0;
      if hasFrac && n2 == 0 then None
      else
        var frac := if hasFrac then rest[1..][..n2] else "";
        var tail := if hasFrac then rest[1..][n2..] else rest;
        var exp := if |tail| == 0 then Some(0) else ParseExponent(tail);
        if exp.None? then None
        else
          var digits: int := DigitsValue(intPart) * Pow10(|frac|) + DigitsValue(frac);
          var signed := if neg then -digits else digits;
          var e := exp.value - |frac|;
          if e >= 0 then Some((signed * Pow10(e)) as real) else Some(signed as real / Pow10(-e) as real)
  }

  // ------------------------------------------------------------------ binary floating point

  // The precision a number is compared at: exactly, or after rounding to an IEEE 754 binary
  // format (the TypeSpec scalars float32, and float64 and float).
  datatype Precision = Exact | Binary32 | Binary64

  // A rounded number: finite, or an infinity (when the number overflows the format).
  datatype Ext = NegInf | Fin(x: real) | PosInf

  predicate ExtLe(a: Ext, b: Ext) {
    a.NegInf? || b.PosInf? || (a.Fin? && b.Fin? && a.x <= b.x)
  }

  predicate ExtLt(a: Ext, b: Ext) {
    (a.NegInf? && !b.NegInf?) || (!a.PosInf? && b.PosInf?) || (a.Fin? && b.Fin? && a.x < b.x)
  }

  // IEEE 754 round-to-nearest, ties-to-even, of r into a binary format. Left abstract: the
  // proofs use only the IEEE facts stated below (and they hold for float32 and float64).
  ghost function {:axiom} RoundBinary(binary32: bool, r: real): Ext

  ghost function Round(p: Precision, r: real): Ext {
    match p
    case Exact => Fin(r)
    case Binary32 => RoundBinary(true, r)
    case Binary64 => RoundBinary(false, r)
  }

  function Pow2(n: nat): (r: nat)
    ensures r > 0
  {
    if n == 0 then 1 else 2 * Pow2(n - 1)
  }

  // The magnitude from which a number rounds to an infinity: the largest finite number plus
  // half a unit in its last place (a tie there rounds to even, which is the infinity).
  //   float32: (2 - 2^-24) * 2^127 = (2^25 - 1) * 2^103
  //   float64: (2 - 2^-53) * 2^1023 = (2^54 - 1) * 2^970
  opaque function Overflow(binary32: bool): (t: real)
    ensures t > 0.0
  {
    if binary32 then ((Pow2(25) - 1) * Pow2(103)) as real else ((Pow2(54) - 1) * Pow2(970)) as real
  }

  // IEEE fact: rounding preserves order.
  lemma {:axiom} RoundMonotone(binary32: bool, a: real, b: real)
    requires a <= b
    ensures ExtLe(RoundBinary(binary32, a), RoundBinary(binary32, b))

  // IEEE fact: a number rounds to an infinity exactly when its magnitude reaches Overflow.
  lemma {:axiom} RoundOverflow(binary32: bool, r: real)
    ensures RoundBinary(binary32, r).PosInf? <==> r >= Overflow(binary32)
    ensures RoundBinary(binary32, r).NegInf? <==> r <= -Overflow(binary32)

  // IEEE fact: an integer of magnitude at most 2^24 (float32) or 2^53 (float64) is a number of
  // the format.
  lemma {:axiom} RoundInteger(binary32: bool, i: int)
    requires -(Pow2(if binary32 then 24 else 53) as int) <= i <= Pow2(if binary32 then 24 else 53)
    ensures RoundBinary(binary32, i as real) == Fin(i as real)

  // IEEE fact: a finite rounding is a number of the format, which rounds to itself.
  lemma {:axiom} RoundIdempotent(binary32: bool, r: real)
    requires RoundBinary(binary32, r).Fin?
    ensures RoundBinary(binary32, RoundBinary(binary32, r).x) == RoundBinary(binary32, r)

  // ------------------------------------------------------------------ constraints and values

  // The constraints declared on one value (a property, a scalar, an array model). patterns are
  // the declared patterns (their text); their meaning is the Matcher.
  datatype Constraints = Constraints(
    minLength: Option<nat>,
    maxLength: Option<nat>,
    patterns: seq<string>,
    minItems: Option<nat>,
    maxItems: Option<nat>,
    min: Option<string>,
    minExclusive: Option<string>,
    max: Option<string>,
    maxExclusive: Option<string>)

  predicate BoundOk(b: Option<string>) { b.Some? ==> ParseDecimal(b.value).Some? }

  predicate WellFormed(c: Constraints) {
    BoundOk(c.min) && BoundOk(c.minExclusive) && BoundOk(c.max) && BoundOk(c.maxExclusive)
  }

  // A Unicode scalar value: what a JSON string holds once decoded.
  type CodePoint = c: int | 0 <= c <= 0x10FFFF && !(0xD800 <= c <= 0xDFFF)

  // The JSON values the constraints talk about (objects are not constrained here).
  datatype Value =
    | VString(cps: seq<CodePoint>)
    | VArray(len: nat)
    | VNumber(r: real)

  // Meaning of a declared pattern: does it match the string? (ECMAScript regular expression,
  // unanchored search, as in JSON Schema.) Left abstract: the theorems hold for any.
  type Matcher = (string, seq<CodePoint>) -> bool

  // One declared constraint.
  datatype Slot =
    | MinLength
    | MaxLength
    | Pattern(p: string)
    | MinItems
    | MaxItems
    | Minimum
    | ExclusiveMinimum
    | Maximum
    | ExclusiveMaximum

  // The JSON Schema keyword of a slot.
  function SlotName(s: Slot): string {
    match s
    case MinLength => "minLength"
    case MaxLength => "maxLength"
    case Pattern(_) => "pattern"
    case MinItems => "minItems"
    case MaxItems => "maxItems"
    case Minimum => "minimum"
    case ExclusiveMinimum => "exclusiveMinimum"
    case Maximum => "maximum"
    case ExclusiveMaximum => "exclusiveMaximum"
  }

  function PatternSlots(ps: seq<string>): set<Slot> {
    set p | p in ps :: Pattern(p)
  }

  function DeclaredSlots(c: Constraints): set<Slot> {
    (if c.minLength.Some? then {MinLength} else {})
    + (if c.maxLength.Some? then {MaxLength} else {})
    + PatternSlots(c.patterns)
    + (if c.minItems.Some? then {MinItems} else {})
    + (if c.maxItems.Some? then {MaxItems} else {})
    + (if c.min.Some? then {Minimum} else {})
    + (if c.minExclusive.Some? then {ExclusiveMinimum} else {})
    + (if c.max.Some? then {Maximum} else {})
    + (if c.maxExclusive.Some? then {ExclusiveMaximum} else {})
  }

  // The numeric bound a slot declares.
  function BoundOf(c: Constraints, s: Slot): Option<string> {
    match s
    case Minimum => c.min
    case ExclusiveMinimum => c.minExclusive
    case Maximum => c.max
    case ExclusiveMaximum => c.maxExclusive
    case _ => None
  }

  predicate IsBoundSlot(s: Slot) {
    s.Minimum? || s.ExclusiveMinimum? || s.Maximum? || s.ExclusiveMaximum?
  }

  // x satisfies the bound b declared by slot s, at precision p.
  ghost predicate SatisfiesBound(s: Slot, p: Precision, b: real, x: real)
    requires IsBoundSlot(s)
  {
    var rb := Round(p, b);
    var rx := Round(p, x);
    match s
    case Minimum => ExtLe(rb, rx)
    case ExclusiveMinimum => ExtLt(rb, rx)
    case Maximum => ExtLe(rx, rb)
    case ExclusiveMaximum => ExtLt(rx, rb)
  }

  // The declared constraint s holds for v, at precision p.
  ghost predicate Holds(p: Precision, c: Constraints, s: Slot, v: Value, m: Matcher)
    requires WellFormed(c)
  {
    match s
    case MinLength => c.minLength.None? || !v.VString? || |v.cps| >= c.minLength.value
    case MaxLength => c.maxLength.None? || !v.VString? || |v.cps| <= c.maxLength.value
    case Pattern(pt) => pt !in c.patterns || !v.VString? || m(pt, v.cps)
    case MinItems => c.minItems.None? || !v.VArray? || v.len >= c.minItems.value
    case MaxItems => c.maxItems.None? || !v.VArray? || v.len <= c.maxItems.value
    case _ =>
      BoundOf(c, s).None? || !v.VNumber? || SatisfiesBound(s, p, ParseDecimal(BoundOf(c, s).value).value, v.r)
  }

  // The declared constraints v violates. v satisfies c exactly when this is empty.
  ghost function Violations(p: Precision, c: Constraints, v: Value, m: Matcher): set<Slot>
    requires WellFormed(c)
  {
    set s | s in DeclaredSlots(c) && !Holds(p, c, s, v, m)
  }

  // ------------------------------------------------------------------ reported violations

  // The parameter a violation reports: a number, or the declared pattern.
  datatype Limit = LNum(x: real) | LPattern(p: string)

  // A reported violation: the constraint's keyword and its parameter.
  datatype Report = Report(constraint: string, limit: Limit)

  // The parameter reported for a violated slot: the declared length or count, the declared
  // pattern, or the bound as the comparison uses it (rounded to the binary format, when finite
  // there).
  ghost function LimitOf(p: Precision, c: Constraints, s: Slot): Limit
    requires WellFormed(c) && s in DeclaredSlots(c)
  {
    match s
    case MinLength => LNum(c.minLength.value as real)
    case MaxLength => LNum(c.maxLength.value as real)
    case Pattern(pt) => LPattern(pt)
    case MinItems => LNum(c.minItems.value as real)
    case MaxItems => LNum(c.maxItems.value as real)
    case _ =>
      var b := ParseDecimal(BoundOf(c, s).value).value;
      var rb := Round(p, b);
      if rb.Fin? then LNum(rb.x) else LNum(b)
  }

  ghost function ReportIf(p: Precision, c: Constraints, s: Slot, v: Value, m: Matcher): seq<Report>
    requires WellFormed(c)
  {
    if s in DeclaredSlots(c) && !Holds(p, c, s, v, m) then [Report(SlotName(s), LimitOf(p, c, s))] else []
  }

  ghost function PatternReports(p: Precision, c: Constraints, ps: seq<string>, v: Value, m: Matcher): seq<Report>
    requires WellFormed(c) && forall q | q in ps :: q in c.patterns
  {
    if |ps| == 0 then [] else ReportIf(p, c, Pattern(ps[0]), v, m) + PatternReports(p, c, ps[1..], v, m)
  }

  // The violations a validator reports for v: one per declared constraint v violates, with its
  // keyword and parameter, in this order: minLength, maxLength, the patterns in declaration
  // order, minItems, maxItems, minimum, exclusiveMinimum, maximum, exclusiveMaximum.
  ghost function SpecReports(p: Precision, c: Constraints, v: Value, m: Matcher): seq<Report>
    requires WellFormed(c)
  {
    ReportIf(p, c, MinLength, v, m)
    + ReportIf(p, c, MaxLength, v, m)
    + PatternReports(p, c, c.patterns, v, m)
    + ReportIf(p, c, MinItems, v, m)
    + ReportIf(p, c, MaxItems, v, m)
    + ReportIf(p, c, Minimum, v, m)
    + ReportIf(p, c, ExclusiveMinimum, v, m)
    + ReportIf(p, c, Maximum, v, m)
    + ReportIf(p, c, ExclusiveMaximum, v, m)
  }
}
