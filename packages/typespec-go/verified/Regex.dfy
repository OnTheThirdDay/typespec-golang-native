// The translation of ECMAScript patterns into Go regular expressions (Translate), and its proofs:
//  - TranslateCorrect: both match the same strings;
//  - TranslateCompiles: Go compiles the result;
//  - RejectedForAReason: only patterns outside the model, or beyond Go's limits, are rejected;
//  - PatternsAreFaithful: the hypothesis RegexFaithful of the validation proofs holds.
module Regex {
  import Spec
  import GoModel
  import opened RegexSpec

  // Why a pattern has no translation.
  datatype Problem = NotSupported | LoneSurrogate | TooManyRepetitions | TooDeep | TooLarge

  datatype Result = Ok(re: Go) | Rejected(problem: Problem)

  // r has only constructs that Go has.
  predicate Supported(r: Ecma) {
    match r
    case EClass(ranges, _) => forall i | 0 <= i < |ranges| :: ranges[i].lo <= ranges[i].hi
    case ESeq(rs) => forall i | 0 <= i < |rs| :: Supported(rs[i])
    case EAlt(rs) => |rs| > 0 && forall i | 0 <= i < |rs| :: Supported(rs[i])
    case ERepeat(x, min, max) => (max.Some? ==> min <= max.value) && Supported(x)
    case EOther => false
    case _ => true
  }

  // No surrogates: a Go string cannot hold them.
  predicate ScalarsOnly(r: Ecma) {
    match r
    case EChar(c) => IsScalar(c)
    case EClass(ranges, _) => forall i | 0 <= i < |ranges| :: IsScalar(ranges[i].lo) && IsScalar(ranges[i].hi)
    case ESeq(rs) => forall i | 0 <= i < |rs| :: ScalarsOnly(rs[i])
    case EAlt(rs) => forall i | 0 <= i < |rs| :: ScalarsOnly(rs[i])
    case ERepeat(x, _, _) => ScalarsOnly(x)
    case _ => true
  }

  const LineTerminators: seq<Range> := [Range(0x0A, 0x0A), Range(0x0D, 0x0D), Range(0x2028, 0x2029)]

  function Tr(r: Ecma): Go {
    match r
    case EChar(c) => GChar(c)
    case EAny => GClass(LineTerminators, true)
    case EDigit(negate) => GDigit(negate)
    case EWord(negate) => GWord(negate)
    case EClass(ranges, negate) => if |ranges| == 0 then GClass([Range(0, MaxCodePoint)], !negate) else GClass(ranges, negate)
    case EStart => GStart
    case EEnd => GEnd
    case EBoundary(negate) => GBoundary(negate)
    case ESeq(rs) => GSeq(seq(|rs|, i requires 0 <= i < |rs| => Tr(rs[i])))
    case EAlt(rs) => GAlt(seq(|rs|, i requires 0 <= i < |rs| => Tr(rs[i])))
    case ERepeat(x, min, max) => GRepeat(Tr(x), min, max)
    case EOther => GSeq([])
  }

  // Tr(r) has at most height h. Checked first: the other functions recurse as deeply as r.
  predicate Shallow(r: Ecma, h: nat) {
    h > 0
    && match r
       case ESeq(rs) => forall i | 0 <= i < |rs| :: Shallow(rs[i], h - 1)
       case EAlt(rs) => forall i | 0 <= i < |rs| :: Shallow(rs[i], h - 1)
       case ERepeat(x, _, _) => Shallow(x, h - 1)
       case _ => true
  }

  function Translate(r: Ecma): Result {
    if !Shallow(r, MaxHeight) then Rejected(TooDeep)
    else if !Supported(r) then Rejected(NotSupported)
    else if !ScalarsOnly(r) then Rejected(LoneSurrogate)
    else
      var g := Tr(r);
      if !RepeatFits(g, MaxRepeat) then Rejected(TooManyRepetitions)
      else if Size(g) > MaxSize then Rejected(TooLarge)
      else Ok(g)
  }

  // ------------------------------------------------------------------ the same matches

  lemma Same(r: Ecma, s: Text, i: nat, j: nat)
    requires Supported(r) && i <= |s| && j <= |s|
    ensures EcmaMatch(r, s, i, j) <==> GoMatch(Tr(r), s, i, j)
    decreases r, 0, 0
  {
    match r
    case EAny => AnySame(s, i, j);
    case EClass(ranges, negate) => if j == i + 1 { EmptyClass(s[i]); }
    case ESeq(rs) =>
      SameSeq(rs, s, i, j);
    case EAlt(rs) =>
      forall a | 0 <= a < |rs| ensures EcmaMatch(rs[a], s, i, j) <==> GoMatch(Tr(rs[a]), s, i, j) { Same(rs[a], s, i, j); }
      var gs := Tr(r).rs;
      assert forall a | 0 <= a < |rs| :: gs[a] == Tr(rs[a]);
      if EcmaMatch(r, s, i, j) {
        var a :| 0 <= a < |rs| && EcmaMatch(rs[a], s, i, j);
        assert GoMatch(gs[a], s, i, j);
      }
      if GoMatch(Tr(r), s, i, j) {
        var a :| 0 <= a < |gs| && GoMatch(gs[a], s, i, j);
        assert EcmaMatch(rs[a], s, i, j);
      }
    case ERepeat(x, min, max) =>
      if EcmaMatch(r, s, i, j) {
        var n := IterationsExist(x, min, max, s, i, j);
        assert GoRepeat(Tr(x), min, max, s, i, j);
      }
      if GoMatch(Tr(r), s, i, j) {
        assert Tr(r) == GRepeat(Tr(x), min, max);
        assert GoRepeat(Tr(x), min, max, s, i, j);
        var n: nat :| min <= n && (max.Some? ==> n <= max.value) && GoPower(Tr(x), n, s, i, j);
        IterationsSuffice(x, min, max, n, s, i, j);
      }
    case _ =>
  }

  // . excludes the line terminators.
  lemma AnySame(s: Text, i: nat, j: nat)
    requires i <= |s| && j <= |s|
    ensures EcmaMatch(EAny, s, i, j) <==> GoMatch(GClass(LineTerminators, true), s, i, j)
  {
    if j == i + 1 {
      var c := s[i];
      assert LineTerminators[0] == Range(0x0A, 0x0A) && LineTerminators[1] == Range(0x0D, 0x0D) && LineTerminators[2] == Range(0x2028, 0x2029);
    }
  }

  lemma EmptyClass(c: Spec.CodePoint)
    ensures InRanges([Range(0, MaxCodePoint)], c) && !InRanges([], c)
  {
    assert [Range(0, MaxCodePoint)][0].lo <= c <= [Range(0, MaxCodePoint)][0].hi;
  }

  lemma SameSeq(rs: seq<Ecma>, s: Text, i: nat, j: nat)
    requires (forall a | 0 <= a < |rs| :: Supported(rs[a])) && i <= |s| && j <= |s|
    ensures EcmaSeq(rs, s, i, j) <==> GoSeq(seq(|rs|, a requires 0 <= a < |rs| => Tr(rs[a])), s, i, j)
    decreases rs, 0, 0
  {
    var gs := seq(|rs|, a requires 0 <= a < |rs| => Tr(rs[a]));
    if |rs| > 0 {
      var rest := rs[1..];
      assert gs[1..] == seq(|rest|, a requires 0 <= a < |rest| => Tr(rest[a]));
      forall k: nat | i <= k <= |s|
        ensures EcmaMatch(rs[0], s, i, k) <==> GoMatch(gs[0], s, i, k)
        ensures EcmaSeq(rest, s, k, j) <==> GoSeq(gs[1..], s, k, j)
      {
        Same(rs[0], s, i, k);
        SameSeq(rest, s, k, j);
      }
    }
  }

  // What ECMAScript matches is some number of iterations.
  lemma IterationsExist(r: Ecma, min: nat, max: Option<nat>, s: Text, i: nat, j: nat) returns (n: nat)
    requires Supported(r) && i <= |s| && j <= |s| && (max.Some? ==> min <= max.value)
    requires EcmaRepeat(r, min, max, s, i, j)
    ensures min <= n && (max.Some? ==> n <= max.value) && GoPower(Tr(r), n, s, i, j)
    decreases r, 1, min, |s| - i
  {
    if i == j && min == 0 { return 0; }
    if max == Spec.Some(0) { return 0; }
    var rest := if max.Some? then Spec.Some(max.value - 1) else Spec.None;
    var next := if min > 0 then min - 1 else 0;
    var k :| i <= k <= |s| && (min == 0 ==> i < k) && EcmaMatch(r, s, i, k) && EcmaRepeat(r, next, rest, s, k, j);
    var m := IterationsExist(r, next, rest, s, k, j);
    Same(r, s, i, k);
    n := m + 1;
  }

  // Iterations that match nothing can be left out, except the first min.
  lemma IterationsSuffice(r: Ecma, min: nat, max: Option<nat>, n: nat, s: Text, i: nat, j: nat)
    requires Supported(r) && i <= |s| && j <= |s|
    requires min <= n && (max.Some? ==> n <= max.value) && GoPower(Tr(r), n, s, i, j)
    ensures EcmaRepeat(r, min, max, s, i, j)
    decreases r, 1, n
  {
    if n > 0 {
      var k :| i <= k <= |s| && GoMatch(Tr(r), s, i, k) && GoPower(Tr(r), n - 1, s, k, j);
      Same(r, s, i, k);
      var rest := if max.Some? then Spec.Some(max.value - 1) else Spec.None;
      if min > 0 {
        IterationsSuffice(r, min - 1, rest, n - 1, s, k, j);
      } else if k == i {
        IterationsSuffice(r, 0, max, n - 1, s, i, j);
      } else {
        IterationsSuffice(r, 0, rest, n - 1, s, k, j);
      }
    }
  }

  // ------------------------------------------------------------------ theorems

  // The translation matches exactly the strings the pattern matches.
  lemma TranslateCorrect(r: Ecma, s: Text)
    requires Translate(r).Ok?
    ensures GoTest(Translate(r).re, s) <==> EcmaTest(r, s)
  {
    forall i: nat, j: nat | i <= j <= |s| ensures EcmaMatch(r, s, i, j) <==> GoMatch(Tr(r), s, i, j) { Same(r, s, i, j); }
    forall i: nat | i <= |s| ensures EcmaMatchAt(r, s, i) <==> GoMatchAt(Tr(r), s, i) {
      if EcmaMatchAt(r, s, i) {
        var j :| i <= j <= |s| && EcmaMatch(r, s, i, j);
        assert GoMatch(Tr(r), s, i, j);
      }
      if GoMatchAt(Tr(r), s, i) {
        var j :| i <= j <= |s| && GoMatch(Tr(r), s, i, j);
        assert EcmaMatch(r, s, i, j);
      }
    }
  }

  lemma TrSyntax(r: Ecma)
    requires Supported(r) && ScalarsOnly(r)
    ensures GoSyntax(Tr(r))
  {
    match r
    case ESeq(rs) => forall i | 0 <= i < |rs| ensures GoSyntax(Tr(rs[i])) { TrSyntax(rs[i]); }
    case EAlt(rs) => forall i | 0 <= i < |rs| ensures GoSyntax(Tr(rs[i])) { TrSyntax(rs[i]); }
    case ERepeat(x, _, _) => TrSyntax(x);
    case _ =>
  }

  lemma TrHeight(r: Ecma, h: nat)
    ensures Shallow(r, h) <==> HeightFits(Tr(r), h)
  {
    if h > 0 {
      match r
      case ESeq(rs) =>
        TrHeights(rs, h - 1);
        assert forall i | 0 <= i < |rs| :: Tr(r).rs[i] == Tr(rs[i]);
      case EAlt(rs) =>
        TrHeights(rs, h - 1);
        assert forall i | 0 <= i < |rs| :: Tr(r).rs[i] == Tr(rs[i]);
      case ERepeat(x, _, _) => TrHeight(x, h - 1);
      case _ =>
    }
  }

  lemma TrHeights(rs: seq<Ecma>, h: nat)
    ensures (forall i | 0 <= i < |rs| :: Shallow(rs[i], h)) <==> (forall i | 0 <= i < |rs| :: HeightFits(Tr(rs[i]), h))
  {
    forall i | 0 <= i < |rs| ensures Shallow(rs[i], h) <==> HeightFits(Tr(rs[i]), h) { TrHeight(rs[i], h); }
  }

  // regexp.MustCompile does not panic.
  lemma TranslateCompiles(r: Ecma)
    requires Translate(r).Ok?
    ensures GoCompiles(Translate(r).re)
  {
    TrSyntax(r);
    TrHeight(r, MaxHeight);
  }

  lemma RejectedForAReason(r: Ecma)
    requires Translate(r).Rejected?
    ensures !Supported(r) || !ScalarsOnly(r) || !GoCompiles(Tr(r))
  {
    TrHeight(r, MaxHeight);
  }

  // ------------------------------------------------------------------ the validation proofs

  // What the declared patterns mean, given how their text is parsed.
  ghost function Declared(parse: string -> Ecma): Spec.Matcher {
    (p: string, s: Text) => EcmaTest(parse(p), s)
  }

  // What generated code tests. No code is generated with a rejected pattern.
  ghost function Generated(parse: string -> Ecma): GoModel.GoMatcher {
    (p: string, b: seq<GoModel.byte>) =>
      var s := GoModel.Utf8Decode(b);
      match Translate(parse(p))
      case Ok(re) => GoTest(re, s)
      case Rejected(_) => EcmaTest(parse(p), s)
  }

  // The hypothesis of Lower.LowerCorrect and Validate.ValidationCorrect about patterns.
  lemma PatternsAreFaithful(parse: string -> Ecma)
    ensures GoModel.RegexFaithful(Generated(parse), Declared(parse))
  {
    forall p: string, b: seq<GoModel.byte>
      ensures Generated(parse)(p, b) == Declared(parse)(p, GoModel.Utf8Decode(b))
    {
      if Translate(parse(p)).Ok? { TranslateCorrect(parse(p), GoModel.Utf8Decode(b)); }
    }
  }
}
