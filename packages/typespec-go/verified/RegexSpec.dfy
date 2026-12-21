// What patterns mean: ECMAScript regular expressions in Unicode mode (the language of @pattern),
// and the regular expressions of Go's regexp package (RE2) that generated code compiles.
//
// Trusted: this is the specification of Regex.dfy. A pattern is only tested against a string
// (RegExp.prototype.test, regexp.MatchString), so captures and the preference between several
// matches (greedy or lazy) do not matter.
module RegexSpec {
  import Spec

  type Option<T> = Spec.Option<T>
  type Text = seq<Spec.CodePoint>

  // The code points from lo to hi.
  datatype Range = Range(lo: nat, hi: nat)

  predicate InRanges(rs: seq<Range>, c: nat) { exists i | 0 <= i < |rs| :: rs[i].lo <= c <= rs[i].hi }

  predicate IsDigit(c: nat) { '0' as nat <= c <= '9' as nat }
  predicate IsWordChar(c: nat) {
    IsDigit(c) || 'a' as nat <= c <= 'z' as nat || 'A' as nat <= c <= 'Z' as nat || c == '_' as nat
  }

  // Between a word character and something else.
  predicate AtBoundary(s: Text, i: nat)
    requires i <= |s|
  {
    (i > 0 && IsWordChar(s[i - 1])) != (i < |s| && IsWordChar(s[i]))
  }

  // ------------------------------------------------------------------ ECMAScript

  // ECMA-262, 22.2, with the u flag and no others.
  datatype Ecma =
    | EChar(c: nat)
    | EAny                                          // .
    | EDigit(negate: bool)                          // \d \D
    | EWord(negate: bool)                           // \w \W
    | EClass(ranges: seq<Range>, negate: bool)      // [...], \s, \p{...}: their code points
    | EStart                                        // ^
    | EEnd                                          // $
    | EBoundary(negate: bool)                       // \b \B
    | ESeq(rs: seq<Ecma>)
    | EAlt(rs: seq<Ecma>)
    | ERepeat(r: Ecma, min: nat, max: Option<nat>)  // * + ? {n} {n,} {n,m}, greedy or lazy
    | EOther                                        // a construct outside this model

  // Some match of r at i ends at j.
  predicate EcmaMatch(r: Ecma, s: Text, i: nat, j: nat)
    requires i <= |s| && j <= |s|
    decreases r, 0, 0, 0
  {
    match r
    case EChar(c) => j == i + 1 && s[i] == c
    case EAny => j == i + 1 && s[i] != 0x0A && s[i] != 0x0D && s[i] != 0x2028 && s[i] != 0x2029
    case EDigit(negate) => j == i + 1 && IsDigit(s[i]) != negate
    case EWord(negate) => j == i + 1 && IsWordChar(s[i]) != negate
    case EClass(ranges, negate) => j == i + 1 && InRanges(ranges, s[i]) != negate
    case EStart => i == j == 0
    case EEnd => i == j == |s|
    case EBoundary(negate) => i == j && AtBoundary(s, i) != negate
    case ESeq(rs) => EcmaSeq(rs, s, i, j)
    case EAlt(rs) => exists a | 0 <= a < |rs| :: EcmaMatch(rs[a], s, i, j)
    case ERepeat(x, min, max) => EcmaRepeat(x, min, max, s, i, j)
    case EOther => false
  }

  predicate EcmaSeq(rs: seq<Ecma>, s: Text, i: nat, j: nat)
    requires i <= |s| && j <= |s|
    decreases rs, 0, 0, 0
  {
    if |rs| == 0 then i == j
    else exists k | i <= k <= |s| :: EcmaMatch(rs[0], s, i, k) && EcmaSeq(rs[1..], s, k, j)
  }

  // RepeatMatcher (22.2.2.3.1): once min iterations are done, one that matches nothing fails.
  predicate EcmaRepeat(r: Ecma, min: nat, max: Option<nat>, s: Text, i: nat, j: nat)
    requires i <= |s| && j <= |s|
    decreases r, 1, min, |s| - i
  {
    if max == Spec.Some(0) then i == j
    else
      var rest := if max.Some? then Spec.Some(max.value - 1) else Spec.None;
      if min > 0 then exists k | i <= k <= |s| :: EcmaMatch(r, s, i, k) && EcmaRepeat(r, min - 1, rest, s, k, j)
      else i == j || exists k | i < k <= |s| :: EcmaMatch(r, s, i, k) && EcmaRepeat(r, 0, rest, s, k, j)
  }

  // Some match at i.
  predicate EcmaMatchAt(r: Ecma, s: Text, i: nat)
    requires i <= |s|
  {
    exists j | i <= j <= |s| :: EcmaMatch(r, s, i, j)
  }

  // new RegExp(pattern, "u").test(s)
  predicate EcmaTest(r: Ecma, s: Text) { exists i | 0 <= i <= |s| :: EcmaMatchAt(r, s, i) }

  // ------------------------------------------------------------------ Go

  // The syntax of Go's regexp package (regexp/syntax, flags Perl) that the emitter prints.
  datatype Go =
    | GChar(c: nat)
    | GDigit(negate: bool)
    | GWord(negate: bool)
    | GClass(ranges: seq<Range>, negate: bool)
    | GStart
    | GEnd                                          // $ without (?m): the end of the text
    | GBoundary(negate: bool)                       // of ASCII words
    | GSeq(rs: seq<Go>)
    | GAlt(rs: seq<Go>)
    | GRepeat(r: Go, min: nat, max: Option<nat>)

  // RE2 expressions are regular expressions: a repetition is any number of iterations within its
  // bounds, also empty ones.
  ghost predicate GoMatch(r: Go, s: Text, i: nat, j: nat)
    requires i <= |s| && j <= |s|
    decreases r, 0, 0
  {
    match r
    case GChar(c) => j == i + 1 && s[i] == c
    case GDigit(negate) => j == i + 1 && IsDigit(s[i]) != negate
    case GWord(negate) => j == i + 1 && IsWordChar(s[i]) != negate
    case GClass(ranges, negate) => j == i + 1 && InRanges(ranges, s[i]) != negate
    case GStart => i == j == 0
    case GEnd => i == j == |s|
    case GBoundary(negate) => i == j && AtBoundary(s, i) != negate
    case GSeq(rs) => GoSeq(rs, s, i, j)
    case GAlt(rs) => exists a | 0 <= a < |rs| :: GoMatch(rs[a], s, i, j)
    case GRepeat(x, min, max) => GoRepeat(x, min, max, s, i, j)
  }

  ghost predicate GoRepeat(r: Go, min: nat, max: Option<nat>, s: Text, i: nat, j: nat)
    requires i <= |s| && j <= |s|
    decreases r, 2, 0
  {
    exists n: nat :: min <= n && (max.Some? ==> n <= max.value) && GoPower(r, n, s, i, j)
  }

  ghost predicate GoSeq(rs: seq<Go>, s: Text, i: nat, j: nat)
    requires i <= |s| && j <= |s|
    decreases rs, 0, 0
  {
    if |rs| == 0 then i == j
    else exists k | i <= k <= |s| :: GoMatch(rs[0], s, i, k) && GoSeq(rs[1..], s, k, j)
  }

  // n iterations of r.
  ghost predicate GoPower(r: Go, n: nat, s: Text, i: nat, j: nat)
    requires i <= |s| && j <= |s|
    decreases r, 1, n
  {
    if n == 0 then i == j
    else exists k | i <= k <= |s| :: GoMatch(r, s, i, k) && GoPower(r, n - 1, s, k, j)
  }

  // re.MatchString(s)
  ghost predicate GoTest(r: Go, s: Text) { exists i | 0 <= i <= |s| :: GoMatchAt(r, s, i) }

  ghost predicate GoMatchAt(r: Go, s: Text, i: nat)
    requires i <= |s|
  {
    exists j | i <= j <= |s| :: GoMatch(r, s, i, j)
  }

  // ------------------------------------------------------------------ what Go compiles

  const MaxCodePoint: nat := 0x10FFFF

  predicate IsScalar(c: nat) { c <= MaxCodePoint && !(0xD800 <= c <= 0xDFFF) }

  // Counts, characters and class ranges regexp/syntax reads. It has no empty class.
  predicate GoSyntax(r: Go) {
    match r
    case GChar(c) => IsScalar(c)
    case GClass(ranges, _) =>
      |ranges| > 0 && forall i | 0 <= i < |ranges| :: ranges[i].lo <= ranges[i].hi && IsScalar(ranges[i].lo) && IsScalar(ranges[i].hi)
    case GSeq(rs) => forall i | 0 <= i < |rs| :: GoSyntax(rs[i])
    case GAlt(rs) => |rs| > 0 && forall i | 0 <= i < |rs| :: GoSyntax(rs[i])
    case GRepeat(x, min, max) => (max.Some? ==> min <= max.value) && GoSyntax(x)
    case _ => true
  }

  // syntax.repeatIsValid: nested counts multiply to at most n.
  predicate RepeatFits(r: Go, n: nat) {
    match r
    case GSeq(rs) => forall i | 0 <= i < |rs| :: RepeatFits(rs[i], n)
    case GAlt(rs) => forall i | 0 <= i < |rs| :: RepeatFits(rs[i], n)
    case GRepeat(x, min, max) =>
      var m := if max.Some? then max.value else min;
      m <= n && RepeatFits(x, if m > 1 then n / m else n)
    case _ => true
  }

  // The height of the syntax tree.
  predicate HeightFits(r: Go, h: nat) {
    h > 0
    && match r
       case GSeq(rs) => forall i | 0 <= i < |rs| :: HeightFits(rs[i], h - 1)
       case GAlt(rs) => forall i | 0 <= i < |rs| :: HeightFits(rs[i], h - 1)
       case GRepeat(x, _, _) => HeightFits(x, h - 1)
       case _ => true
  }

  // At least the number of instructions (syntax.calcSize).
  function Size(r: Go): nat
    decreases r, 0
  {
    match r
    case GSeq(rs) => 1 + SizeAll(rs)
    case GAlt(rs) => |rs| + SizeAll(rs)
    case GRepeat(x, min, max) => if max.Some? then 1 + max.value * Size(x) + max.value else 2 + min * Size(x) + (if min == 0 then Size(x) else 0)
    case _ => 1
  }

  function SizeAll(rs: seq<Go>): nat
    decreases rs, 1
  {
    if |rs| == 0 then 0 else Size(rs[0]) + SizeAll(rs[1..])
  }

  // regexp/syntax allows a height of 1000. Its parser can nest alternatives deeper than they are
  // written (a common prefix becomes a group), hence the margin.
  const MaxRepeat: nat := 1000
  const MaxHeight: nat := 250
  const MaxSize: nat := 3_355_443

  // regexp.MustCompile accepts r.
  predicate GoCompiles(r: Go) { GoSyntax(r) && RepeatFits(r, MaxRepeat) && HeightFits(r, MaxHeight) && Size(r) <= MaxSize }
}
