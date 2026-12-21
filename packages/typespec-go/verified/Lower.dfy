// The verified part of the emitter: lowering declared constraints to the checks of a
// ValidateWith method, and the proof that the checks report exactly the specified violations.
//
// Main theorem (LowerCorrect): for every Go type t and constraints c that Lower accepts, every
// value g of type t, and every JSON value v that g encodes to, the generated checks report
// exactly Spec.SpecReports for v: one violation per declared constraint v violates, with the
// constraint's keyword and parameter, in the specified order, and nothing else. It covers
// values applications build (such as responses) as well as decoded ones (LowerCorrectDecoded).
//
// LowerWellFormed: every check is well-typed for t and every constant it prints is valid in Go
// (integer constants in range, float constants finite, limits within a 32-bit int), so the
// generated code compiles.
module Lower {
  import opened Spec
  import opened GoModel

  datatype Result<T> = Ok(value: T) | Err(msg: string)

  predicate IsMaxSlot(s: Slot) { s.Maximum? || s.ExclusiveMaximum? }

  predicate IsExclusiveSlot(s: Slot) { s.ExclusiveMinimum? || s.ExclusiveMaximum? }

  // ------------------------------------------------------------------ the generator

  // Every value of the integer type satisfies the bound.
  predicate IntVacuous(k: IntKind, s: Slot, b: real) {
    match s
    case Minimum => b <= Lo(k) as real
    case ExclusiveMinimum => b < Lo(k) as real
    case Maximum => b >= Hi(k) as real
    case ExclusiveMaximum => b > Hi(k) as real
    case _ => false
  }

  // A bound on an integer type: nothing when every value satisfies it; a comparison in the
  // type when the bound is one of its values; otherwise an exact comparison.
  function IntBoundChecks(k: IntKind, s: Slot, text: string, b: real): seq<Check>
    requires IsBoundSlot(s)
  {
    if IntVacuous(k, s, b) then []
    else if b == b.Floor as real && Lo(k) <= b.Floor <= Hi(k) then
      [CIntBound(k, IsMaxSlot(s), IsExclusiveSlot(s), b.Floor, s)]
    else
      [CExactBound(if IsSigned(k) then FromInt64 else FromUint64, IsMaxSlot(s), IsExclusiveSlot(s), text, s)]
  }

  // A bound on a float type: a comparison with the bound rounded to the type when that is
  // finite; otherwise every value satisfies it (a maximum at or beyond the largest float, a
  // minimum below the smallest) or none does, which an exact comparison reports.
  function FloatBoundChecks(f32: bool, s: Slot, text: string, b: real): seq<Check>
    requires IsBoundSlot(s)
  {
    var t := Overflow(f32);
    if -t < b < t then [CFloatBound(f32, IsMaxSlot(s), IsExclusiveSlot(s), text, s)]
    else if (b >= t) == IsMaxSlot(s) then []
    else [CExactBound(FromFloat64, IsMaxSlot(s), IsExclusiveSlot(s), text, s)]
  }

  function BoundChecks(t: GoType, c: Constraints, s: Slot): seq<Check>
    requires WellFormed(c) && IsBoundSlot(s)
  {
    match BoundOf(c, s)
    case None => []
    case Some(text) =>
      var b := ParseDecimal(text).value;
      match t
      case GoInt(k) => IntBoundChecks(k, s, text, b)
      case GoFloat(f32) => FloatBoundChecks(f32, s, text, b)
      case GoBig(bk) =>
        [CExactBound(if bk.Integer? then FromInteger else FromDecimal, IsMaxSlot(s), IsExclusiveSlot(s), text, s)]
      case _ => [] // Lower rejects bounds on other types
  }

  function PatternChecks(ps: seq<string>): seq<Check> {
    if |ps| == 0 then [] else [CPattern(ps[0])] + PatternChecks(ps[1..])
  }

  // The checks, in the order Spec.SpecReports lists violations.
  function Checks(t: GoType, c: Constraints): seq<Check>
    requires WellFormed(c)
  {
    (if c.minLength.Some? then [CMinLength(c.minLength.value)] else [])
    + (if c.maxLength.Some? then [CMaxLength(c.maxLength.value)] else [])
    + PatternChecks(c.patterns)
    + (if c.minItems.Some? then [CMinItems(c.minItems.value)] else [])
    + (if c.maxItems.Some? then [CMaxItems(c.maxItems.value)] else [])
    + BoundChecks(t, c, Minimum)
    + BoundChecks(t, c, ExclusiveMinimum)
    + BoundChecks(t, c, Maximum)
    + BoundChecks(t, c, ExclusiveMaximum)
  }

  predicate HasStringConstraints(c: Constraints) { c.minLength.Some? || c.maxLength.Some? || |c.patterns| > 0 }
  predicate HasItemConstraints(c: Constraints) { c.minItems.Some? || c.maxItems.Some? }
  predicate HasBounds(c: Constraints) {
    c.min.Some? || c.minExclusive.Some? || c.max.Some? || c.maxExclusive.Some?
  }
  predicate IsNumberType(t: GoType) { t.GoInt? || t.GoFloat? || t.GoBig? }

  predicate FitsGoInt(n: Option<nat>) { n.Some? ==> n.value <= MaxGoInt }

  // Canonical decimal text, as TypeSpec writes numbers: -?(0|[1-9]D*)(.D*[1-9])?. Such a text
  // is a Go numeric literal denoting the same number (no exponent, no octal leading zero).
  opaque predicate IsCanonicalDecimal(s: string) {
    var a := if |s| > 0 && s[0] == '-' then s[1..] else s;
    var n := DigitRun(a);
    n > 0 && (a[0] != '0' || n == 1)
    && (n == |a| || (a[n] == '.' && n + 1 < |a| && AllDigits(a[n + 1..]) && a[|a| - 1] != '0'))
  }

  predicate CanonicalBound(b: Option<string>) { b.Some? ==> IsCanonicalDecimal(b.value) }

  predicate FloatBoundsPrintable(c: Constraints) {
    CanonicalBound(c.min) && CanonicalBound(c.minExclusive) && CanonicalBound(c.max) && CanonicalBound(c.maxExclusive)
  }

  // The checks for constraints c on a value of Go type t, or why there are none.
  function Lower(t: GoType, c: Constraints): Result<seq<Check>> {
    if !WellFormed(c) then Err("a numeric bound is not a decimal number")
    else if HasStringConstraints(c) && t != GoString then Err("string constraints apply to strings only")
    else if HasItemConstraints(c) && t != GoSlice then Err("item constraints apply to arrays only")
    else if HasBounds(c) && !IsNumberType(t) then Err("value constraints apply to numbers only")
    else if !(FitsGoInt(c.minLength) && FitsGoInt(c.maxLength) && FitsGoInt(c.minItems) && FitsGoInt(c.maxItems))
    then Err("a length or item limit exceeds the Go int range of 32-bit platforms (2147483647)")
    else if t.GoFloat? && !FloatBoundsPrintable(c) then Err("a bound on a float is not a canonical decimal number")
    else Ok(Checks(t, c))
  }

  // ------------------------------------------------------------------ theorems

  lemma LowerCorrect(t: GoType, c: Constraints, g: GoValue, v: Value, re: GoMatcher, m: Matcher)
    requires Lower(t, c).Ok?
    requires WellTyped(t, g) && Encodes(t, g, v)
    requires RegexFaithful(re, m)
    ensures WellFormed(c)
    ensures ReportsAll(Lower(t, c).value, g, re) == SpecReports(PrecisionOf(t), c, v, m)
  {
    var parts := [
      if c.minLength.Some? then [CMinLength(c.minLength.value)] else [],
      if c.maxLength.Some? then [CMaxLength(c.maxLength.value)] else [],
      PatternChecks(c.patterns),
      if c.minItems.Some? then [CMinItems(c.minItems.value)] else [],
      if c.maxItems.Some? then [CMaxItems(c.maxItems.value)] else [],
      BoundChecks(t, c, Minimum),
      BoundChecks(t, c, ExclusiveMinimum),
      BoundChecks(t, c, Maximum),
      BoundChecks(t, c, ExclusiveMaximum)
    ];
    assert Checks(t, c) == parts[0] + parts[1] + parts[2] + parts[3] + parts[4] + parts[5] + parts[6] + parts[7] + parts[8];
    ReportsConcat9(parts, g, re);
    LengthPart(t, c, g, v, re, m);
    PatternPart(t, c, g, v, re, m);
    ItemsPart(t, c, g, v, re, m);
    BoundPart(t, c, Minimum, g, v, re, m);
    BoundPart(t, c, ExclusiveMinimum, g, v, re, m);
    BoundPart(t, c, Maximum, g, v, re, m);
    BoundPart(t, c, ExclusiveMaximum, g, v, re, m);
  }

  // The same for values decoded from JSON: the violations of the JSON value as received.
  lemma LowerCorrectDecoded(t: GoType, c: Constraints, v: Value, g: GoValue, re: GoMatcher, m: Matcher)
    requires Lower(t, c).Ok?
    requires Decodes(t, v, g)
    requires RegexFaithful(re, m)
    ensures WellFormed(c)
    ensures ReportsAll(Lower(t, c).value, g, re) == SpecReports(PrecisionOf(t), c, v, m)
  {
    DecodedIsEncoded(t, v, g);
    LowerCorrect(t, c, g, v, re, m);
  }

  // The conversion of an exact comparison fits the Go type.
  predicate ConvFits(conv: ExactConv, t: GoType) {
    match conv
    case FromInteger => t == GoBig(Integer)
    case FromDecimal => t == GoBig(Decimal)
    case FromInt64 => t.GoInt? && IsSigned(t.k)
    case FromUint64 => t.GoInt? && !IsSigned(t.k)
    case FromFloat64 => t.GoFloat?
  }

  // A check fits t, and every constant it prints is valid Go.
  ghost predicate CheckFits(t: GoType, c: Constraints, chk: Check) {
    && (chk.CMinLength? || chk.CMaxLength? ==> t == GoString && chk.n <= MaxGoInt)
    && (chk.CPattern? ==> t == GoString && chk.p in c.patterns)
    && (chk.CMinItems? || chk.CMaxItems? ==> t == GoSlice && chk.n <= MaxGoInt)
    && (chk.CIntBound? ==> t == GoInt(chk.k) && Lo(chk.k) <= chk.bound <= Hi(chk.k))
    && (chk.CFloatBound? ==>
          (t == GoFloat(chk.f32) && IsCanonicalDecimal(chk.text)
           && ParseDecimal(chk.text).Some? && RoundBinary(chk.f32, ParseDecimal(chk.text).value).Fin?))
    && (chk.CExactBound? ==> ParseDecimal(chk.text).Some? && ConvFits(chk.conv, t))
  }

  // Every check Lower generates fits t, so the generated code compiles.
  lemma LowerWellFormed(t: GoType, c: Constraints, chk: Check)
    requires Lower(t, c).Ok? && chk in Lower(t, c).value
    ensures CheckFits(t, c, chk)
  {
    PatternChecksRange(c.patterns);
    assert WellFormed(c) && (t.GoFloat? ==> FloatBoundsPrintable(c));
    if chk in BoundChecks(t, c, Minimum) { BoundChecksFit(t, c, Minimum, chk); }
    if chk in BoundChecks(t, c, ExclusiveMinimum) { BoundChecksFit(t, c, ExclusiveMinimum, chk); }
    if chk in BoundChecks(t, c, Maximum) { BoundChecksFit(t, c, Maximum, chk); }
    if chk in BoundChecks(t, c, ExclusiveMaximum) { BoundChecksFit(t, c, ExclusiveMaximum, chk); }
  }

  lemma BoundChecksFit(t: GoType, c: Constraints, s: Slot, chk: Check)
    requires WellFormed(c) && (t.GoFloat? ==> FloatBoundsPrintable(c))
    requires IsBoundSlot(s) && chk in BoundChecks(t, c, s)
    ensures CheckFits(t, c, chk)
  {
    var text := BoundOf(c, s).value;
    var b := ParseDecimal(text).value;
    if t.GoInt? {
      IntChecksFit(t.k, c, s, text, b, chk);
    } else if t.GoFloat? {
      assert IsCanonicalDecimal(text) by {
        match s
        case Minimum => case ExclusiveMinimum => case Maximum => case ExclusiveMaximum =>
      }
      FloatChecksFit(t.f32, c, s, text, b, chk);
    }
  }

  lemma IntChecksFit(k: IntKind, c: Constraints, s: Slot, text: string, b: real, chk: Check)
    requires IsBoundSlot(s) && ParseDecimal(text) == Some(b) && chk in IntBoundChecks(k, s, text, b)
    ensures CheckFits(GoInt(k), c, chk)
  {}

  lemma FloatChecksFit(f32: bool, c: Constraints, s: Slot, text: string, b: real, chk: Check)
    requires IsBoundSlot(s) && ParseDecimal(text) == Some(b) && IsCanonicalDecimal(text)
    requires chk in FloatBoundChecks(f32, s, text, b)
    ensures CheckFits(GoFloat(f32), c, chk)
  {
    RoundOverflow(f32, b);
  }

  // ------------------------------------------------------------------ concatenation

  lemma ReportsConcat(a: seq<Check>, b: seq<Check>, g: GoValue, re: GoMatcher)
    ensures ReportsAll(a + b, g, re) == ReportsAll(a, g, re) + ReportsAll(b, g, re)
  {
    if |a| > 0 {
      assert (a + b)[1..] == a[1..] + b;
      ReportsConcat(a[1..], b, g, re);
    } else {
      assert a + b == b;
    }
  }

  lemma ReportsConcat9(p: seq<seq<Check>>, g: GoValue, re: GoMatcher)
    requires |p| == 9
    ensures ReportsAll(p[0] + p[1] + p[2] + p[3] + p[4] + p[5] + p[6] + p[7] + p[8], g, re)
      == ReportsAll(p[0], g, re) + ReportsAll(p[1], g, re) + ReportsAll(p[2], g, re)
      + ReportsAll(p[3], g, re) + ReportsAll(p[4], g, re) + ReportsAll(p[5], g, re)
      + ReportsAll(p[6], g, re) + ReportsAll(p[7], g, re) + ReportsAll(p[8], g, re)
  {
    var acc := p[0];
    ReportsConcat(acc, p[1], g, re); acc := acc + p[1];
    ReportsConcat(acc, p[2], g, re); acc := acc + p[2];
    ReportsConcat(acc, p[3], g, re); acc := acc + p[3];
    ReportsConcat(acc, p[4], g, re); acc := acc + p[4];
    ReportsConcat(acc, p[5], g, re); acc := acc + p[5];
    ReportsConcat(acc, p[6], g, re); acc := acc + p[6];
    ReportsConcat(acc, p[7], g, re); acc := acc + p[7];
    ReportsConcat(acc, p[8], g, re);
  }

  lemma PatternChecksRange(ps: seq<string>)
    ensures forall chk | chk in PatternChecks(ps) :: chk.CPattern? && chk.p in ps
  {
    if |ps| > 0 { PatternChecksRange(ps[1..]); }
  }

  lemma ReportsSingle(chk: Check, g: GoValue, re: GoMatcher)
    ensures ReportsAll([chk], g, re) == Reports(chk, g, re)
  {
    assert [chk][1..] == [];
  }

  // ------------------------------------------------------------------ the parts

  lemma LengthPart(t: GoType, c: Constraints, g: GoValue, v: Value, re: GoMatcher, m: Matcher)
    requires Lower(t, c).Ok? && WellTyped(t, g) && Encodes(t, g, v) && WellFormed(c)
    ensures ReportsAll(if c.minLength.Some? then [CMinLength(c.minLength.value)] else [], g, re)
      == ReportIf(PrecisionOf(t), c, MinLength, v, m)
    ensures ReportsAll(if c.maxLength.Some? then [CMaxLength(c.maxLength.value)] else [], g, re)
      == ReportIf(PrecisionOf(t), c, MaxLength, v, m)
  {
    if c.minLength.Some? { ReportsSingle(CMinLength(c.minLength.value), g, re); }
    if c.maxLength.Some? { ReportsSingle(CMaxLength(c.maxLength.value), g, re); }
  }

  lemma ItemsPart(t: GoType, c: Constraints, g: GoValue, v: Value, re: GoMatcher, m: Matcher)
    requires Lower(t, c).Ok? && WellTyped(t, g) && Encodes(t, g, v) && WellFormed(c)
    ensures ReportsAll(if c.minItems.Some? then [CMinItems(c.minItems.value)] else [], g, re)
      == ReportIf(PrecisionOf(t), c, MinItems, v, m)
    ensures ReportsAll(if c.maxItems.Some? then [CMaxItems(c.maxItems.value)] else [], g, re)
      == ReportIf(PrecisionOf(t), c, MaxItems, v, m)
  {
    if c.minItems.Some? { ReportsSingle(CMinItems(c.minItems.value), g, re); }
    if c.maxItems.Some? { ReportsSingle(CMaxItems(c.maxItems.value), g, re); }
  }

  lemma PatternPart(t: GoType, c: Constraints, g: GoValue, v: Value, re: GoMatcher, m: Matcher)
    requires Lower(t, c).Ok? && WellTyped(t, g) && Encodes(t, g, v) && WellFormed(c) && RegexFaithful(re, m)
    ensures ReportsAll(PatternChecks(c.patterns), g, re) == PatternReports(PrecisionOf(t), c, c.patterns, v, m)
  {
    if |c.patterns| > 0 {
      assert t == GoString;
      PatternsOf(t, c, c.patterns, g, v, re, m);
    }
  }

  lemma PatternsOf(t: GoType, c: Constraints, ps: seq<string>, g: GoValue, v: Value, re: GoMatcher, m: Matcher)
    requires t == GoString && WellFormed(c) && Encodes(t, g, v) && RegexFaithful(re, m)
    requires forall q | q in ps :: q in c.patterns
    ensures ReportsAll(PatternChecks(ps), g, re) == PatternReports(PrecisionOf(t), c, ps, v, m)
  {
    if |ps| > 0 {
      PatternsOf(t, c, ps[1..], g, v, re, m);
      ReportsConcat([CPattern(ps[0])], PatternChecks(ps[1..]), g, re);
      ReportsSingle(CPattern(ps[0]), g, re);
      assert Pattern(ps[0]) in DeclaredSlots(c) by { assert Pattern(ps[0]) in PatternSlots(c.patterns); }
    }
  }

  lemma BoundPart(t: GoType, c: Constraints, s: Slot, g: GoValue, v: Value, re: GoMatcher, m: Matcher)
    requires Lower(t, c).Ok? && WellTyped(t, g) && Encodes(t, g, v) && WellFormed(c) && IsBoundSlot(s)
    ensures ReportsAll(BoundChecks(t, c, s), g, re) == ReportIf(PrecisionOf(t), c, s, v, m)
  {
    match BoundOf(c, s)
    case None =>
    case Some(text) =>
      var b := ParseDecimal(text).value;
      assert s in DeclaredSlots(c);
      match t
      case GoInt(k) => IntBoundPart(k, c, s, text, b, g, v, re, m);
      case GoFloat(f32) => FloatBoundPart(f32, c, s, text, b, g, v, re, m);
      case GoBig(bk) =>
        ReportsSingle(CExactBound(if bk.Integer? then FromInteger else FromDecimal, IsMaxSlot(s), IsExclusiveSlot(s), text, s), g, re);
      case _ =>
  }

  // A bound that is dropped holds for every value of the type.
  lemma VacuousHolds(k: IntKind, s: Slot, b: real, x: int)
    requires IsBoundSlot(s) && IntVacuous(k, s, b) && Lo(k) <= x <= Hi(k)
    ensures SatisfiesBound(s, Exact, b, x as real)
  {}

  lemma IntBoundPart(k: IntKind, c: Constraints, s: Slot, text: string, b: real, g: GoValue, v: Value, re: GoMatcher, m: Matcher)
    requires WellFormed(c) && IsBoundSlot(s) && BoundOf(c, s) == Some(text) && ParseDecimal(text) == Some(b)
    requires WellTyped(GoInt(k), g) && Encodes(GoInt(k), g, v) && s in DeclaredSlots(c)
    ensures ReportsAll(IntBoundChecks(k, s, text, b), g, re) == ReportIf(Exact, c, s, v, m)
  {
    var checks := IntBoundChecks(k, s, text, b);
    if IntVacuous(k, s, b) {
      VacuousHolds(k, s, b, g.x);
    } else if b == b.Floor as real && Lo(k) <= b.Floor <= Hi(k) {
      assert checks == [CIntBound(k, IsMaxSlot(s), IsExclusiveSlot(s), b.Floor, s)];
      IntCheckPart(k, c, s, text, b, g, v, re, m);
    } else {
      ReportsSingle(checks[0], g, re);
    }
  }

  // An integer bound of the type is one comparison, inclusive or exclusive as declared.
  lemma IntCheckPart(k: IntKind, c: Constraints, s: Slot, text: string, b: real, g: GoValue, v: Value, re: GoMatcher, m: Matcher)
    requires WellFormed(c) && IsBoundSlot(s) && BoundOf(c, s) == Some(text) && ParseDecimal(text) == Some(b)
    requires WellTyped(GoInt(k), g) && Encodes(GoInt(k), g, v) && s in DeclaredSlots(c)
    requires !IntVacuous(k, s, b) && b == b.Floor as real && Lo(k) <= b.Floor <= Hi(k)
    ensures ReportsAll([CIntBound(k, IsMaxSlot(s), IsExclusiveSlot(s), b.Floor, s)], g, re) == ReportIf(Exact, c, s, v, m)
  {
    ReportsSingle(CIntBound(k, IsMaxSlot(s), IsExclusiveSlot(s), b.Floor, s), g, re);
  }

  lemma FloatBoundPart(f32: bool, c: Constraints, s: Slot, text: string, b: real, g: GoValue, v: Value, re: GoMatcher, m: Matcher)
    requires WellFormed(c) && IsBoundSlot(s) && BoundOf(c, s) == Some(text) && ParseDecimal(text) == Some(b)
    requires WellTyped(GoFloat(f32), g) && Encodes(GoFloat(f32), g, v) && s in DeclaredSlots(c)
    ensures ReportsAll(FloatBoundChecks(f32, s, text, b), g, re) == ReportIf(PrecisionOf(GoFloat(f32)), c, s, v, m)
  {
    var checks := FloatBoundChecks(f32, s, text, b);
    RoundOverflow(f32, b);
    RoundOverflow(f32, g.f); // a float is finite: below the overflow magnitude
    if |checks| == 1 { ReportsSingle(checks[0], g, re); }
  }
}
