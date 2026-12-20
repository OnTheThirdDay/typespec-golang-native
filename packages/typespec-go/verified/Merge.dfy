// Merging the constraints of a value declared in two places (a custom scalar and the scalars it
// extends, or a property and its scalar type) into one set of constraints.
//
// Main theorem (MergeCorrect): at every precision, the merged constraints are violated exactly
// where either input is. Together with Lower.LowerCorrect, the checks generated for a scalar
// chain report exactly the constraints declared along it (the tighter of two bounds of a kind).
module Merge {
  import opened Spec

  // The tighter lower limit (the larger one).
  function MaxNat(a: Option<nat>, b: Option<nat>): Option<nat> {
    if a.None? then b else if b.None? then a else Some(if a.value >= b.value then a.value else b.value)
  }

  // The tighter upper limit (the smaller one).
  function MinNat(a: Option<nat>, b: Option<nat>): Option<nat> {
    if a.None? then b else if b.None? then a else Some(if a.value <= b.value then a.value else b.value)
  }

  // The tighter lower bound: a when a > b, else b (as the emitter has always chosen).
  function MaxBound(a: Option<string>, b: Option<string>): Option<string>
    requires BoundOk(a) && BoundOk(b)
  {
    if a.None? then b
    else if b.None? then a
    else if ParseDecimal(b.value).value < ParseDecimal(a.value).value then a
    else b
  }

  // The tighter upper bound: a when a < b, else b.
  function MinBound(a: Option<string>, b: Option<string>): Option<string>
    requires BoundOk(a) && BoundOk(b)
  {
    if a.None? then b
    else if b.None? then a
    else if ParseDecimal(a.value).value < ParseDecimal(b.value).value then a
    else b
  }

  // The patterns of s, each once, in order of first occurrence.
  function Dedup(s: seq<string>): (r: seq<string>)
    ensures forall p :: p in r <==> p in s
  {
    if |s| == 0 then []
    else
      var r := Dedup(s[..|s| - 1]);
      assert s == s[..|s| - 1] + [s[|s| - 1]];
      if s[|s| - 1] in r then r else r + [s[|s| - 1]]
  }

  function MergeConstraints(a: Constraints, b: Constraints): (c: Constraints)
    requires WellFormed(a) && WellFormed(b)
    ensures WellFormed(c)
  {
    Constraints(
      MaxNat(a.minLength, b.minLength),
      MinNat(a.maxLength, b.maxLength),
      Dedup(a.patterns + b.patterns),
      MaxNat(a.minItems, b.minItems),
      MinNat(a.maxItems, b.maxItems),
      MaxBound(a.min, b.min),
      MaxBound(a.minExclusive, b.minExclusive),
      MinBound(a.max, b.max),
      MinBound(a.maxExclusive, b.maxExclusive))
  }

  lemma MergeCorrect(p: Precision, a: Constraints, b: Constraints, v: Value, m: Matcher)
    requires WellFormed(a) && WellFormed(b)
    ensures Violations(p, MergeConstraints(a, b), v, m) == Violations(p, a, v, m) + Violations(p, b, v, m)
  {
    forall s ensures s in Violations(p, MergeConstraints(a, b), v, m)
                 <==> s in Violations(p, a, v, m) || s in Violations(p, b, v, m) {
      MergeSlot(p, a, b, s, v, m);
    }
  }

  // One constraint at a time: the merged one is violated exactly where an input one is.
  lemma MergeSlot(p: Precision, a: Constraints, b: Constraints, s: Slot, v: Value, m: Matcher)
    requires WellFormed(a) && WellFormed(b)
    ensures var c := MergeConstraints(a, b);
      (s in DeclaredSlots(c) && !Holds(p, c, s, v, m))
      <==> (s in DeclaredSlots(a) && !Holds(p, a, s, v, m)) || (s in DeclaredSlots(b) && !Holds(p, b, s, v, m))
  {
    var c := MergeConstraints(a, b);
    match s
    case Pattern(pt) =>
      assert s in PatternSlots(c.patterns) <==> pt in c.patterns;
      assert s in PatternSlots(a.patterns) <==> pt in a.patterns;
      assert s in PatternSlots(b.patterns) <==> pt in b.patterns;
    case Minimum => LowerBound(s, p, a.min, b.min, v);
    case ExclusiveMinimum => LowerBound(s, p, a.minExclusive, b.minExclusive, v);
    case Maximum => UpperBound(s, p, a.max, b.max, v);
    case ExclusiveMaximum => UpperBound(s, p, a.maxExclusive, b.maxExclusive, v);
    case _ =>
  }

  ghost predicate BoundHolds(s: Slot, p: Precision, bound: Option<string>, v: Value)
    requires IsBoundSlot(s) && BoundOk(bound)
  {
    bound.None? || !v.VNumber? || SatisfiesBound(s, p, ParseDecimal(bound.value).value, v.r)
  }

  lemma RoundMono(p: Precision, x: real, y: real)
    requires x <= y
    ensures ExtLe(Round(p, x), Round(p, y))
  {
    match p
    case Exact =>
    case Binary32 => RoundMonotone(true, x, y);
    case Binary64 => RoundMonotone(false, x, y);
  }

  lemma LowerBound(s: Slot, p: Precision, a: Option<string>, b: Option<string>, v: Value)
    requires (s.Minimum? || s.ExclusiveMinimum?) && BoundOk(a) && BoundOk(b)
    ensures BoundHolds(s, p, MaxBound(a, b), v) <==> BoundHolds(s, p, a, v) && BoundHolds(s, p, b, v)
  {
    if a.Some? && b.Some? && v.VNumber? {
      var x := ParseDecimal(a.value).value;
      var y := ParseDecimal(b.value).value;
      if y < x { RoundMono(p, y, x); } else { RoundMono(p, x, y); }
    }
  }

  lemma UpperBound(s: Slot, p: Precision, a: Option<string>, b: Option<string>, v: Value)
    requires (s.Maximum? || s.ExclusiveMaximum?) && BoundOk(a) && BoundOk(b)
    ensures BoundHolds(s, p, MinBound(a, b), v) <==> BoundHolds(s, p, a, v) && BoundHolds(s, p, b, v)
  {
    if a.Some? && b.Some? && v.VNumber? {
      var x := ParseDecimal(a.value).value;
      var y := ParseDecimal(b.value).value;
      if x < y { RoundMono(p, x, y); } else { RoundMono(p, y, x); }
    }
  }
}
