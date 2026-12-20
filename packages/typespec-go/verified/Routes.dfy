// The route planner: which patterns the generated server registers on http.ServeMux, and which
// operations each pattern's handler tries, in order. Proven against RouteSpec:
//
//   PlanRegisters       registering the plan does not panic;
//   PlanCorrect         for every request, the operation that runs is the one that must answer,
//                       and a request that an operation accepts is not redirected;
//   MoreSpecificFirst   the precedence prefers the template that matches fewer paths.
module Routes {
  import Spec
  import opened RouteSpec

  // Loops count with native numbers where the sizes allow (the compiled code indexes sequences
  // with big numbers otherwise, which is slow).
  newtype {:nativeType "number", "long"} u32 = x: int | 0 <= x < 0x1_0000_0000
  const Max: nat := 0xFFFF_FFFF

  // ------------------------------------------------------------------ patterns

  // Some path matches both.
  predicate Overlap(p: Pattern, q: Pattern) {
    if |p| == 0 || |q| == 0 then |p| == 0 && |q| == 0
    else match (p[0], q[0])
      case (Rest, _) => true
      case (_, Rest) => true
      case (Lit(s), Lit(t)) => s == t && Overlap(p[1..], q[1..])
      case (Lit(s), Wild) => s != "" && Overlap(p[1..], q[1..])
      case (Wild, Lit(t)) => t != "" && Overlap(p[1..], q[1..])
      case (Wild, Wild) => Overlap(p[1..], q[1..])
  } by method {
    if |p| > Max || |q| > Max { return OverlapStep(p, q); }
    var i: u32, m: u32, n: u32 := 0, |p| as u32, |q| as u32;
    while i < m && i < n
      invariant i <= m && i <= n
      invariant Overlap(p, q) == Overlap(p[i..], q[i..])
    {
      if p[i].Rest? || q[i].Rest? { return true; }
      if p[i].Lit? && q[i].Lit? { if p[i].s != q[i].s { return false; } }
      else if p[i].Lit? { if p[i].s == "" { return false; } }
      else if q[i].Lit? { if q[i].s == "" { return false; } }
      assert p[i..][1..] == p[i + 1..] && q[i..][1..] == q[i + 1..];
      i := i + 1;
    }
    return i == m && i == n;
  }

  // Overlap, one segment at a time.
  predicate OverlapStep(p: Pattern, q: Pattern)
    ensures OverlapStep(p, q) == Overlap(p, q)
  {
    if |p| == 0 || |q| == 0 then |p| == 0 && |q| == 0
    else match (p[0], q[0])
      case (Rest, _) => true
      case (_, Rest) => true
      case (Lit(s), Lit(t)) => s == t && OverlapStep(p[1..], q[1..])
      case (Lit(s), Wild) => s != "" && OverlapStep(p[1..], q[1..])
      case (Wild, Lit(t)) => t != "" && OverlapStep(p[1..], q[1..])
      case (Wild, Wild) => OverlapStep(p[1..], q[1..])
  }

  // The template's pattern overlaps p.
  predicate Fits(t: Template, p: Pattern) {
    Overlap(PatternOf(t), p)
  } by method {
    if |t| > Max || |p| > Max { return Overlap(PatternOf(t), p); }
    var i: u32, m: u32, n: u32 := 0, |t| as u32, |p| as u32;
    while i < m && i < n
      invariant i <= m && i <= n
      invariant Fits(t, p) == Overlap(PatternOf(t[i..]), p[i..])
    {
      if t[i].TRest? || t[i].TMixed? || p[i].Rest? { return true; }
      if t[i].TLit? && p[i].Lit? { if t[i].s != p[i].s { return false; } }
      else if t[i].TLit? { if t[i].s == "" { return false; } }
      else if p[i].Lit? { if p[i].s == "" { return false; } }
      assert t[i..][1..] == t[i + 1..] && p[i..][1..] == p[i + 1..];
      assert PatternOf(t[i..])[1..] == PatternOf(t[i + 1..]);
      i := i + 1;
    }
    return i == m && i == n;
  }

  // Every path p matches, q matches too.
  predicate Covers(q: Pattern, p: Pattern) {
    if |p| == 0 || |q| == 0 then |p| == 0 && |q| == 0
    else match (q[0], p[0])
      case (Rest, _) => true
      case (_, Rest) => false
      case (Lit(s), Lit(t)) => s == t && Covers(q[1..], p[1..])
      case (Lit(_), Wild) => false
      case (Wild, Lit(t)) => t != "" && Covers(q[1..], p[1..])
      case (Wild, Wild) => Covers(q[1..], p[1..])
  } by method {
    if |p| > Max || |q| > Max { return CoversStep(q, p); }
    var i: u32, m: u32, n: u32 := 0, |p| as u32, |q| as u32;
    while i < m && i < n
      invariant i <= m && i <= n
      invariant Covers(q, p) == Covers(q[i..], p[i..])
    {
      if q[i].Rest? { return true; }
      if p[i].Rest? { return false; }
      if q[i].Lit? { if p[i].Wild? || p[i].s != q[i].s { return false; } }
      else if p[i].Lit? { if p[i].s == "" { return false; } }
      assert p[i..][1..] == p[i + 1..] && q[i..][1..] == q[i + 1..];
      i := i + 1;
    }
    return i == m && i == n;
  }

  // Covers, one segment at a time.
  predicate CoversStep(q: Pattern, p: Pattern)
    ensures CoversStep(q, p) == Covers(q, p)
  {
    if |p| == 0 || |q| == 0 then |p| == 0 && |q| == 0
    else match (q[0], p[0])
      case (Rest, _) => true
      case (_, Rest) => false
      case (Lit(s), Lit(t)) => s == t && CoversStep(q[1..], p[1..])
      case (Lit(_), Wild) => false
      case (Wild, Lit(t)) => t != "" && CoversStep(q[1..], p[1..])
      case (Wild, Wild) => CoversStep(q[1..], p[1..])
  }

  // The most specific pattern covering two overlapping ones.
  function Generalize(p: Pattern, q: Pattern): (r: Pattern)
    requires Overlap(p, q)
    ensures WfPattern(r)
    ensures Covers(r, p) && Covers(r, q)
  {
    if |p| == 0 then []
    else if p[0].Rest? || q[0].Rest? then [Rest]
    else [if p[0] == q[0] then p[0] else Wild] + Generalize(p[1..], q[1..])
  }

  lemma OverlapComplete(p: Pattern, q: Pattern, path: Path)
    requires Matches(p, path) && Matches(q, path)
    ensures Overlap(p, q)
  {
    if |p| > 0 && |q| > 0 && !p[0].Rest? && !q[0].Rest? {
      OverlapComplete(p[1..], q[1..], path[1..]);
    }
  }

  lemma CoversSound(q: Pattern, p: Pattern, path: Path)
    requires Covers(q, p) && Matches(p, path)
    ensures Matches(q, path)
  {
    if |p| > 0 && !q[0].Rest? { CoversSound(q[1..], p[1..], path[1..]); }
  }

  lemma CoversRefl(p: Pattern)
    ensures Covers(p, p)
  {
    if |p| > 0 && !p[0].Rest? { CoversRefl(p[1..]); }
  }

  lemma CoversTrans(a: Pattern, b: Pattern, c: Pattern)
    requires Covers(a, b) && Covers(b, c)
    ensures Covers(a, c)
  {
    if |a| > 0 && |b| > 0 && |c| > 0 && !a[0].Rest? { CoversTrans(a[1..], b[1..], c[1..]); }
  }

  lemma CoversAntisym(p: Pattern, q: Pattern)
    requires WfPattern(p) && WfPattern(q) && Covers(p, q) && Covers(q, p)
    ensures p == q
  {
    if |p| > 0 {
      if p[0].Rest? {
        assert |p| == 1 && |q| == 1;
      } else {
        CoversAntisym(p[1..], q[1..]);
        assert p == [p[0]] + p[1..] && q == [q[0]] + q[1..];
      }
    }
  }

  // A path a pattern matches.
  ghost function Sample(p: Pattern): (path: Path)
    ensures Matches(p, path)
  {
    if |p| == 0 then []
    else match p[0]
      case Rest => ["x"]
      case Wild => ["x"] + Sample(p[1..])
      case Lit(s) => [s] + Sample(p[1..])
  }

  // A path p matches and q does not.
  ghost function Escape(q: Pattern, p: Pattern): (path: Path)
    requires !Covers(q, p)
    ensures Matches(p, path) && !Matches(q, path)
  {
    if |p| == 0 then []
    else if |q| == 0 then Sample(p)
    else match (q[0], p[0])
      case (Lit(s), Rest) => [s + "x"]
      case (Wild, Rest) => [""]
      case (Lit(s), Lit(t)) => if s == t then [t] + Escape(q[1..], p[1..]) else Sample(p)
      case (Lit(s), Wild) => [s + "x"] + Sample(p[1..])
      case (Wild, Lit(t)) => if t == "" then Sample(p) else [t] + Escape(q[1..], p[1..])
      case (Wild, Wild) => ["x"] + Escape(q[1..], p[1..])
  }

  lemma PatternOfWf(t: Template)
    ensures WfPattern(PatternOf(t))
  {
    if |t| > 0 { PatternOfWf(t[1..]); }
  }

  // ------------------------------------------------------------------ precedence

  lemma TemplateLessTrans(a: Template, b: Template, c: Template)
    requires !TemplateLess(b, a) && !TemplateLess(c, b)
    ensures !TemplateLess(c, a)
    ensures TemplateLess(a, b) || TemplateLess(b, c) ==> TemplateLess(a, c)
  {
    if |a| > 0 && |b| > 0 && |c| > 0 && SegKey(a[0]) == SegKey(b[0]) == SegKey(c[0]) {
      TemplateLessTrans(a[1..], b[1..], c[1..]);
    }
  }

  lemma TemplateLessAsym(a: Template, b: Template)
    requires TemplateLess(a, b)
    ensures !TemplateLess(b, a)
  {
    if |a| > 0 && |b| > 0 && SegKey(a[0]) == SegKey(b[0]) { TemplateLessAsym(a[1..], b[1..]); }
  }

  lemma PrecedesTotal(ops: seq<Op>, i: nat, j: nat)
    requires i < |ops| && j < |ops| && i != j
    ensures Precedes(ops, i, j) <==> !Precedes(ops, j, i)
  {
    if TemplateLess(ops[i].template, ops[j].template) { TemplateLessAsym(ops[i].template, ops[j].template); }
  }

  lemma PrecedesTrans(ops: seq<Op>, i: nat, j: nat, k: nat)
    requires i < |ops| && j < |ops| && k < |ops|
    requires Precedes(ops, i, j) && Precedes(ops, j, k)
    ensures Precedes(ops, i, k)
  {
    var a, b, c := ops[i].template, ops[j].template, ops[k].template;
    if TemplateLess(a, b) { TemplateLessAsym(a, b); }
    if TemplateLess(b, c) { TemplateLessAsym(b, c); }
    TemplateLessTrans(a, b, c);
    if !TemplateLess(a, b) && !TemplateLess(b, c) { TemplateLessTrans(c, b, a); }
  }

  // The precedence is meaningful: of two plain templates, the one matching fewer paths wins.
  lemma MoreSpecificFirst(a: Template, b: Template)
    requires IsPlain(a) && IsPlain(b)
    requires forall path: Path :: Matches(PatternOf(a), path) ==> Matches(PatternOf(b), path)
    requires exists path: Path :: Matches(PatternOf(b), path) && !Matches(PatternOf(a), path)
    ensures TemplateLess(a, b)
  {
    var p, q := PatternOf(a), PatternOf(b);
    if !Covers(q, p) { assert Matches(p, Escape(q, p)); assert false; }
    if Covers(p, q) {
      var path: Path :| Matches(q, path) && !Matches(p, path);
      CoversSound(p, q, path);
    }
    CoveredLess(a, b);
  }

  lemma CoveredLess(a: Template, b: Template)
    requires IsPlain(a) && IsPlain(b)
    requires Covers(PatternOf(b), PatternOf(a)) && !Covers(PatternOf(a), PatternOf(b))
    ensures TemplateLess(a, b)
  {
    if |a| > 0 && |b| > 0 && SegKey(a[0]) == SegKey(b[0]) && !a[0].TRest? {
      var p, q := PatternOf(a), PatternOf(b);
      assert p[1..] == PatternOf(a[1..]) && q[1..] == PatternOf(b[1..]);
      CoveredLess(a[1..], b[1..]);
    }
  }

  // ------------------------------------------------------------------ sorting by precedence

  ghost predicate Valid(ops: seq<Op>, l: seq<nat>) { forall k | 0 <= k < |l| :: l[k] < |ops| }

  ghost predicate Sorted(ops: seq<Op>, l: seq<nat>)
    requires Valid(ops, l)
  {
    forall x, y | 0 <= x < y < |l| :: Precedes(ops, l[x], l[y])
  }

  function InsertOp(ops: seq<Op>, i: nat, l: seq<nat>): (r: seq<nat>)
    requires i < |ops| && Valid(ops, l)
    ensures Valid(ops, r) && forall x :: x in r <==> x == i || x in l
  {
    if |l| == 0 then [i]
    else if Precedes(ops, i, l[0]) then [i] + l
    else [l[0]] + InsertOp(ops, i, l[1..])
  }

  function Sort(ops: seq<Op>, l: seq<nat>): (r: seq<nat>)
    requires Valid(ops, l)
    ensures Valid(ops, r) && forall x :: x in r <==> x in l
  {
    if |l| == 0 then []
    else
      var r := Sort(ops, l[1..]);
      if l[0] in l[1..] then r else InsertOp(ops, l[0], r)
  }

  // i precedes every element of l.
  ghost predicate Before(ops: seq<Op>, i: nat, l: seq<nat>)
    requires i < |ops| && Valid(ops, l)
  {
    forall x | x in l :: x < |ops| && Precedes(ops, i, x)
  }

  lemma SortedTail(ops: seq<Op>, l: seq<nat>)
    requires Valid(ops, l) && Sorted(ops, l) && |l| > 0
    ensures Sorted(ops, l[1..]) && Before(ops, l[0], l[1..])
  {
    var t := l[1..];
    forall x, y | 0 <= x < y < |t| ensures Precedes(ops, t[x], t[y]) { assert t[x] == l[x + 1] && t[y] == l[y + 1]; }
    forall x | x in t ensures x < |ops| && Precedes(ops, l[0], x) { var y :| 0 <= y < |t| && t[y] == x; assert l[y + 1] == x; }
  }

  lemma SortedCons(ops: seq<Op>, i: nat, l: seq<nat>)
    requires i < |ops| && Valid(ops, l) && Sorted(ops, l) && Before(ops, i, l)
    ensures Valid(ops, [i] + l) && Sorted(ops, [i] + l)
  {
    var r := [i] + l;
    forall x, y | 0 <= x < y < |r| ensures Precedes(ops, r[x], r[y]) {
      assert r[y] == l[y - 1] && r[y] in l;
      if x > 0 { assert r[x] == l[x - 1]; }
    }
  }

  lemma InsertOpSorted(ops: seq<Op>, i: nat, l: seq<nat>)
    requires i < |ops| && Valid(ops, l) && Sorted(ops, l) && i !in l
    ensures Sorted(ops, InsertOp(ops, i, l))
  {
    if |l| > 0 {
      SortedTail(ops, l);
      if Precedes(ops, i, l[0]) {
        forall x | x in l ensures Precedes(ops, i, x) {
          if x != l[0] { assert x in l[1..]; PrecedesTrans(ops, i, l[0], x); }
        }
        SortedCons(ops, i, l);
      } else {
        assert l[0] in l;
        PrecedesTotal(ops, i, l[0]);
        InsertOpSorted(ops, i, l[1..]);
        SortedCons(ops, l[0], InsertOp(ops, i, l[1..]));
      }
    }
  }

  lemma SortSorted(ops: seq<Op>, l: seq<nat>)
    requires Valid(ops, l)
    ensures Sorted(ops, Sort(ops, l))
  {
    if |l| > 0 {
      SortSorted(ops, l[1..]);
      if l[0] !in l[1..] { InsertOpSorted(ops, l[0], Sort(ops, l[1..])); }
    }
  }

  // ------------------------------------------------------------------ the patterns to register

  // A pattern to register: "VERB /pattern".
  datatype Reg = Reg(verb: Verb, pattern: Pattern)

  function P(ops: seq<Op>, i: nat): Pattern
    requires i < |ops|
  {
    PatternOf(ops[i].template)
  }

  // ServeMux accepts two different patterns of one verb.
  predicate Compatible(a: Reg, b: Reg) {
    a.verb != b.verb || !Overlap(a.pattern, b.pattern) || Covers(a.pattern, b.pattern) || Covers(b.pattern, a.pattern)
  }

  ghost predicate RegsOk(rs: seq<Reg>) {
    && (forall k | 0 <= k < |rs| :: WfPattern(rs[k].pattern))
    && (forall j, k | 0 <= j < k < |rs| :: rs[j] != rs[k] && (Compatible(rs[j], rs[k]) || Compatible(rs[k], rs[j])))
  }

  // Some registered pattern of the verb matches every path of p.
  ghost predicate Covered(rs: seq<Reg>, verb: Verb, p: Pattern) {
    exists k | 0 <= k < |rs| :: rs[k].verb == verb && Covers(rs[k].pattern, p)
  }

  // Everything covered by rs, or by r, is covered by more.
  ghost predicate Extends(more: seq<Reg>, rs: seq<Reg>, r: Reg) {
    && (forall verb: Verb, p: Pattern | Covered(rs, verb, p) :: Covered(more, verb, p))
    && (forall p: Pattern | Covers(r.pattern, p) :: Covered(more, r.verb, p))
  }

  // The first pattern equal to r, or that ServeMux rejects beside it.
  function FindClash(r: Reg, rs: seq<Reg>, from: nat): (k: nat)
    requires from <= |rs|
    ensures from <= k <= |rs|
    ensures k < |rs| ==> rs[k] == r || !Compatible(r, rs[k])
    ensures forall j | from <= j < k :: rs[j] != r && Compatible(r, rs[j])
    decreases |rs| - from
  {
    if from == |rs| || rs[from] == r || !Compatible(r, rs[from]) then from else FindClash(r, rs, from + 1)
  } by method {
    if |rs| > Max {
      k := if from == |rs| || rs[from] == r || !Compatible(r, rs[from]) then from else FindClash(r, rs, from + 1);
      return;
    }
    var i: u32, n: u32 := from as u32, |rs| as u32;
    while i < n && rs[i] != r && Compatible(r, rs[i])
      invariant from <= i as int <= |rs|
      invariant FindClash(r, rs, from) == FindClash(r, rs, i as int)
    {
      i := i + 1;
    }
    k := i as int;
  }

  function Without(rs: seq<Reg>, k: nat): seq<Reg>
    requires k < |rs|
  {
    rs[..k] + rs[k + 1..]
  }

  lemma WithoutOk(rs: seq<Reg>, k: nat)
    requires RegsOk(rs) && k < |rs|
    ensures RegsOk(Without(rs, k))
  {
    var t := Without(rs, k);
    forall x | 0 <= x < |t| ensures t[x] == rs[if x < k then x else x + 1] {}
  }

  // Replacing rs[k] by a wider pattern keeps everything covered.
  lemma ReplaceExtends(rs: seq<Reg>, k: nat, wide: Reg, more: seq<Reg>)
    requires k < |rs| && wide.verb == rs[k].verb && Covers(wide.pattern, rs[k].pattern)
    requires Extends(more, Without(rs, k), wide)
    ensures forall verb: Verb, p: Pattern | Covered(rs, verb, p) :: Covered(more, verb, p)
  {
    forall verb: Verb, p: Pattern | Covered(rs, verb, p) ensures Covered(more, verb, p) {
      var j :| 0 <= j < |rs| && rs[j].verb == verb && Covers(rs[j].pattern, p);
      if j == k { CoversTrans(wide.pattern, rs[k].pattern, p); }
      else {
        var t := Without(rs, k);
        assert t[if j < k then j else j - 1] == rs[j];
        assert Covered(t, verb, p);
      }
    }
  }

  // Registers r too. Patterns that ServeMux rejects beside it are replaced, with it, by the most
  // specific pattern covering both.
  function Add(r: Reg, rs: seq<Reg>): (more: seq<Reg>)
    requires RegsOk(rs) && WfPattern(r.pattern)
    ensures RegsOk(more) && Extends(more, rs, r)
    decreases |rs|
  {
    var k := FindClash(r, rs, 0);
    if k == |rs| then AppendExtends(r, rs); rs + [r]
    else if rs[k] == r then rs
    else
      var wide := Reg(r.verb, Generalize(r.pattern, rs[k].pattern));
      WithoutOk(rs, k);
      var more := Add(wide, Without(rs, k));
      ReplaceExtends(rs, k, wide, more);
      AddExtends(r, wide, more);
      more
  }

  lemma AppendExtends(r: Reg, rs: seq<Reg>)
    ensures Extends(rs + [r], rs, r)
  {
    var more := rs + [r];
    assert more[|rs|] == r;
    forall verb: Verb, p: Pattern | Covered(rs, verb, p) ensures Covered(more, verb, p) {
      var j :| 0 <= j < |rs| && rs[j].verb == verb && Covers(rs[j].pattern, p);
      assert more[j] == rs[j];
    }
  }

  lemma AddExtends(r: Reg, wide: Reg, more: seq<Reg>)
    requires wide.verb == r.verb && Covers(wide.pattern, r.pattern)
    requires forall p: Pattern | Covers(wide.pattern, p) :: Covered(more, wide.verb, p)
    ensures forall p: Pattern | Covers(r.pattern, p) :: Covered(more, r.verb, p)
  {
    forall p: Pattern | Covers(r.pattern, p) ensures Covered(more, r.verb, p) { CoversTrans(wide.pattern, r.pattern, p); }
  }

  // The pattern of every operation.
  function RegsUpTo(ops: seq<Op>, n: nat): (rs: seq<Reg>)
    requires n <= |ops|
    ensures RegsOk(rs)
    ensures forall i | 0 <= i < n :: Covered(rs, ops[i].verb, P(ops, i))
  {
    if n == 0 then []
    else
      var rs := RegsUpTo(ops, n - 1);
      PatternOfWf(ops[n - 1].template);
      CoversRefl(P(ops, n - 1));
      Add(Reg(ops[n - 1].verb, P(ops, n - 1)), rs)
  } by method {
    rs := [];
    var i := 0;
    while i < n
      invariant i <= n && rs == RegsUpTo(ops, i)
    {
      PatternOfWf(ops[i].template);
      rs := Add(Reg(ops[i].verb, P(ops, i)), rs);
      i := i + 1;
    }
  }

  // A HEAD pattern must be inside every GET pattern it overlaps: ServeMux rejects the pair
  // otherwise, because GET answers HEAD requests too.
  predicate HeadClash(h: Reg, g: Reg) {
    h.verb.Head? && g.verb.Get? && Overlap(g.pattern, h.pattern) && !Covers(g.pattern, h.pattern)
  }

  // The paths that ServeMux can redirect because of q are those of Stem(q.pattern).
  predicate HasStem(p: Pattern) { |p| > 1 && (p[|p| - 1].Rest? || p[|p| - 1] == Lit("")) }

  function Stem(p: Pattern): Pattern
    requires |p| > 0
  {
    p[..|p| - 1]
  }

  // Some request can be answered by both verbs.
  predicate VerbsMeet(u: Verb, v: Verb) { VerbAnswers(u, v) || VerbAnswers(v, u) }

  predicate Wanted(ops: seq<Op>, verb: Verb, p: Pattern) {
    exists i | 0 <= i < |ops| :: VerbsMeet(ops[i].verb, verb) && Overlap(P(ops, i), p)
  }

  // A pattern without {x...} matches the paths of p.
  predicate Pinned(rs: seq<Reg>, verb: Verb, p: Pattern) {
    exists k | 0 <= k < |rs| :: VerbAnswers(rs[k].verb, verb) && !EndsInRest(rs[k].pattern) && Covers(rs[k].pattern, p)
  }

  // ServeMux could redirect, because of q, a path that an operation accepts.
  predicate MayRedirect(ops: seq<Op>, rs: seq<Reg>, q: Reg) {
    HasStem(q.pattern) && Wanted(ops, q.verb, Stem(q.pattern)) && !Pinned(rs, q.verb, Stem(q.pattern))
  }

  // The first j for which some HEAD pattern clashes with rs[j], or which may redirect.
  function FindDefect(ops: seq<Op>, rs: seq<Reg>, from: nat): (j: nat)
    requires from <= |rs|
    ensures from <= j <= |rs|
    ensures j < |rs| ==> Defective(ops, rs, j)
    ensures forall k | from <= k < j :: !Defective(ops, rs, k)
    decreases |rs| - from
  {
    if from == |rs| || Defective(ops, rs, from) then from else FindDefect(ops, rs, from + 1)
  } by method {
    j := from;
    while j < |rs| && !Defective(ops, rs, j)
      invariant from <= j <= |rs|
      invariant FindDefect(ops, rs, from) == FindDefect(ops, rs, j)
    {
      j := j + 1;
    }
  }

  predicate Defective(ops: seq<Op>, rs: seq<Reg>, j: nat)
    requires j < |rs|
  {
    FindHead(rs[j], rs, 0) < |rs| || MayRedirect(ops, rs, rs[j])
  }

  function FindHead(g: Reg, rs: seq<Reg>, from: nat): (i: nat)
    requires from <= |rs|
    ensures from <= i <= |rs| && (i < |rs| ==> HeadClash(rs[i], g))
    ensures i == |rs| ==> forall k | from <= k < |rs| :: !HeadClash(rs[k], g)
    decreases |rs| - from
  {
    if from == |rs| || HeadClash(rs[from], g) then from else FindHead(g, rs, from + 1)
  } by method {
    if |rs| > Max {
      i := if from == |rs| || HeadClash(rs[from], g) then from else FindHead(g, rs, from + 1);
      return;
    }
    var k: u32, n: u32 := from as u32, |rs| as u32;
    while k < n && !HeadClash(rs[k], g)
      invariant from <= k as int <= |rs|
      invariant FindHead(g, rs, from) == FindHead(g, rs, k as int)
    {
      k := k + 1;
    }
    i := k as int;
  }

  // Widens GET patterns over the HEAD patterns they overlap, and registers the stems of patterns
  // that may redirect, until neither is needed. (Patterns only become more general, so this
  // ends; fuel saves proving it, and running out is reported as an error.)
  function Settle(ops: seq<Op>, rs: seq<Reg>, fuel: nat): (r: Spec.Option<seq<Reg>>)
    requires RegsOk(rs)
    ensures r.Some? ==> RegsOk(r.value) && forall j | 0 <= j < |r.value| :: !Defective(ops, r.value, j)
    ensures r.Some? ==> forall verb: Verb, p: Pattern | Covered(rs, verb, p) :: Covered(r.value, verb, p)
    decreases fuel
  {
    var j := FindDefect(ops, rs, 0);
    if j == |rs| then Spec.Some(rs)
    else if fuel == 0 then Spec.None
    else
      var g := rs[j];
      var i := FindHead(g, rs, 0);
      if i < |rs| then
        var wide := Reg(g.verb, Generalize(g.pattern, rs[i].pattern));
        WithoutOk(rs, j);
        var more := Add(wide, Without(rs, j));
        ReplaceExtends(rs, j, wide, more);
        Settle(ops, more, fuel - 1)
      else
        Settle(ops, Add(Reg(g.verb, Stem(g.pattern)), rs), fuel - 1)
  }

  // ------------------------------------------------------------------ the operations of a pattern

  // Operation i accepts every request of the paths of p.
  predicate Total(ops: seq<Op>, p: Pattern, i: nat)
    requires i < |ops|
  {
    Exact(ops[i]) && Covers(P(ops, i), p)
  }

  // The paths of p have a more specific pattern than r: ServeMux does not pick r for them.
  predicate Elsewhere(rs: seq<Reg>, r: Reg, p: Pattern) {
    exists j | 0 <= j < |rs| :: rs[j].verb == r.verb && rs[j].pattern != r.pattern && Covers(r.pattern, rs[j].pattern) && Covers(rs[j].pattern, p)
  } by method {
    if |rs| > Max {
      return exists j | 0 <= j < |rs| :: rs[j].verb == r.verb && rs[j].pattern != r.pattern && Covers(r.pattern, rs[j].pattern) && Covers(rs[j].pattern, p);
    }
    var j: u32, n: u32 := 0, |rs| as u32;
    while j < n
      invariant j <= n
      invariant forall k | 0 <= k < j as int :: !(rs[k].verb == r.verb && rs[k].pattern != r.pattern && Covers(r.pattern, rs[k].pattern) && Covers(rs[k].pattern, p))
    {
      if Covers(rs[j].pattern, p) && rs[j].verb == r.verb && Covers(r.pattern, rs[j].pattern) && rs[j].pattern != r.pattern { return true; }
      j := j + 1;
    }
    return false;
  }

  // Operation i, of the given verb, can accept a request for which ServeMux picks r.
  predicate Reaches(ops: seq<Op>, rs: seq<Reg>, r: Reg, verb: Verb, i: nat)
    requires i < |ops|
  {
    ops[i].verb == verb && Fits(ops[i].template, r.pattern) && !Elsewhere(rs, r, P(ops, i))
  }

  function Reaching(ops: seq<Op>, rs: seq<Reg>, r: Reg, verb: Verb, n: nat): (l: seq<nat>)
    requires n <= |ops|
    ensures Valid(ops, l)
    ensures forall i: nat :: i in l <==> i < n && Reaches(ops, rs, r, verb, i)
  {
    if n == 0 then []
    else Reaching(ops, rs, r, verb, n - 1) + (if Reaches(ops, rs, r, verb, n - 1) then [n - 1] else [])
  } by method {
    if n > Max {
      l := Reaching(ops, rs, r, verb, n - 1) + (if Reaches(ops, rs, r, verb, n - 1) then [n - 1] else []);
      return;
    }
    l := [];
    var i: u32, m: u32 := 0, n as u32;
    while i < m
      invariant i <= m && l == Reaching(ops, rs, r, verb, i as int)
    {
      if ops[i].verb == verb && Fits(ops[i].template, r.pattern) {
        if !Elsewhere(rs, r, P(ops, i as int)) { l := l + [i as int]; }
      }
      i := i + 1;
    }
  }

  // l up to its first total operation: the others are never tried.
  function Cut(ops: seq<Op>, p: Pattern, l: seq<nat>): (c: seq<nat>)
    requires Valid(ops, l)
    ensures Valid(ops, c)
  {
    if |l| == 0 then [] else if Total(ops, p, l[0]) then [l[0]] else [l[0]] + Cut(ops, p, l[1..])
  }

  function Tried(ops: seq<Op>, rs: seq<Reg>, r: Reg, verb: Verb): (l: seq<nat>)
    ensures Valid(ops, l)
  {
    Cut(ops, r.pattern, Sort(ops, Reaching(ops, rs, r, verb, |ops|)))
  }

  // A HEAD request that no HEAD operation accepts is answered by a GET operation, as ServeMux
  // does.
  function RouteOf(ops: seq<Op>, rs: seq<Reg>, r: Reg): Route {
    var own := Tried(ops, rs, r, r.verb);
    var total := |own| > 0 && Total(ops, r.pattern, own[|own| - 1]);
    Route(r.verb, r.pattern, own + (if r.verb.Head? && !total then Tried(ops, rs, r, Get) else []))
  }

  function RoutesOf(ops: seq<Op>, rs: seq<Reg>): (routes: seq<Route>)
    ensures |routes| == |rs| && forall k | 0 <= k < |rs| :: routes[k] == RouteOf(ops, rs, rs[k])
  {
    seq(|rs|, k requires 0 <= k < |rs| => RouteOf(ops, rs, rs[k]))
  }

  function Regs(ops: seq<Op>): (r: Spec.Option<seq<Reg>>)
    ensures r.Some? ==> PlanInv(ops, r.value)
  {
    Settle(ops, RegsUpTo(ops, |ops|), 1000)
  }

  function Plan(ops: seq<Op>): Spec.Option<seq<Route>> {
    var r := Regs(ops);
    if r.None? then Spec.None else Spec.Some(RoutesOf(ops, r.value))
  }

  // The route needs no dispatcher: its only operation accepts every request it answers.
  predicate Direct(ops: seq<Op>, r: Route) {
    |r.ops| == 1 && r.ops[0] < |ops| && Total(ops, r.pattern, r.ops[0])
  }

  // ------------------------------------------------------------------ proofs: registration

  ghost predicate PlanInv(ops: seq<Op>, rs: seq<Reg>) {
    && RegsOk(rs)
    && (forall j | 0 <= j < |rs| :: !Defective(ops, rs, j))
    && (forall i | 0 <= i < |ops| :: Covered(rs, ops[i].verb, P(ops, i)))
  }

  lemma SubsumesCovers(q: Route, r: Route)
    requires Subsumes(q, r)
    ensures Covers(q.pattern, r.pattern) && VerbAnswers(q.verb, r.verb)
  {
    if !Covers(q.pattern, r.pattern) {
      var req := Request(r.verb, Escape(q.pattern, r.pattern));
      assert Answers(r, req);
      assert !Answers(q, req);
    }
    var req := Request(r.verb, Sample(r.pattern));
    assert Answers(r, req);
  }

  lemma CoversSubsumes(q: Route, r: Route)
    requires Covers(q.pattern, r.pattern) && VerbAnswers(q.verb, r.verb)
    ensures Subsumes(q, r)
  {
    forall req: Request | Answers(r, req) ensures Answers(q, req) { CoversSound(q.pattern, r.pattern, req.path); }
  }

  // Two routes answering a common request are ordered.
  lemma Ordered(ops: seq<Op>, rs: seq<Reg>, j: nat, k: nat, req: Request)
    requires PlanInv(ops, rs) && j < |rs| && k < |rs| && j != k
    requires Answers(RouteOf(ops, rs, rs[j]), req) && Answers(RouteOf(ops, rs, rs[k]), req)
    ensures var q, r := RouteOf(ops, rs, rs[j]), RouteOf(ops, rs, rs[k]); Subsumes(q, r) || Subsumes(r, q)
  {
    var a, b := rs[j], rs[k];
    var q, r := RouteOf(ops, rs, a), RouteOf(ops, rs, b);
    OverlapComplete(a.pattern, b.pattern, req.path);
    OverlapComplete(b.pattern, a.pattern, req.path);
    if a.verb == b.verb {
      assert Compatible(a, b) || Compatible(b, a);
      if Covers(a.pattern, b.pattern) { CoversSubsumes(q, r); } else { CoversSubsumes(r, q); }
    } else if a.verb.Get? {
      assert !Defective(ops, rs, j);
      assert !HeadClash(b, a);
      CoversSubsumes(q, r);
    } else {
      assert !Defective(ops, rs, k);
      assert !HeadClash(a, b);
      CoversSubsumes(r, q);
    }
  }

  lemma Distinct(ops: seq<Op>, rs: seq<Reg>, j: nat, k: nat)
    requires RegsOk(rs) && j < |rs| && k < |rs| && j != k
    requires Subsumes(RouteOf(ops, rs, rs[j]), RouteOf(ops, rs, rs[k]))
    ensures !Subsumes(RouteOf(ops, rs, rs[k]), RouteOf(ops, rs, rs[j]))
  {
    var q, r := RouteOf(ops, rs, rs[j]), RouteOf(ops, rs, rs[k]);
    if Subsumes(r, q) {
      SubsumesCovers(q, r);
      SubsumesCovers(r, q);
      CoversAntisym(rs[j].pattern, rs[k].pattern);
      assert rs[j] == rs[k];
    }
  }

  ghost predicate Registers(routes: seq<Route>) {
    forall j, k | 0 <= j < |routes| && 0 <= k < |routes| && j != k :: !Conflict(routes[j], routes[k])
  }

  lemma RegsRegister(ops: seq<Op>, rs: seq<Reg>)
    requires PlanInv(ops, rs)
    ensures Registers(RoutesOf(ops, rs))
  {
    var routes := RoutesOf(ops, rs);
    forall j: nat, k: nat | j < |rs| && k < |rs| && j != k ensures !Conflict(routes[j], routes[k]) {
      if exists req: Request :: Answers(routes[j], req) && Answers(routes[k], req) {
        var req: Request :| Answers(routes[j], req) && Answers(routes[k], req);
        Ordered(ops, rs, j, k, req);
        if Subsumes(routes[j], routes[k]) { Distinct(ops, rs, j, k); } else { Distinct(ops, rs, k, j); }
      }
    }
  }

  // Registering the plan never panics.
  lemma PlanRegisters(ops: seq<Op>)
    requires Plan(ops).Some?
    ensures Registers(Plan(ops).value)
  {
    var rs := Regs(ops).value;
    assert Plan(ops).value == RoutesOf(ops, rs);
    RegsRegister(ops, rs);
  }

  lemma SubsumesTrans(a: Route, b: Route, c: Route)
    requires Subsumes(a, b) && Subsumes(b, c)
    ensures Subsumes(a, c)
  {}

  // ServeMux picks a route whenever one answers.
  lemma SomePick(routes: seq<Route>, req: Request, n: nat) returns (k: nat)
    requires n <= |routes| && Registers(routes)
    requires exists j | 0 <= j < n :: Answers(routes[j], req)
    ensures k < n && Answers(routes[k], req)
    ensures forall j | 0 <= j < n && j != k && Answers(routes[j], req) :: Subsumes(routes[j], routes[k])
  {
    var last := n - 1;
    if exists j | 0 <= j < last :: Answers(routes[j], req) {
      k := SomePick(routes, req, last);
      if Answers(routes[last], req) {
        assert !Conflict(routes[last], routes[k]);
        if !Subsumes(routes[last], routes[k]) {
          assert Subsumes(routes[k], routes[last]);
          forall j | 0 <= j < n && j != last && Answers(routes[j], req) ensures Subsumes(routes[j], routes[last]) {
            if j != k { SubsumesTrans(routes[j], routes[k], routes[last]); }
          }
          k := last;
        }
      }
    } else {
      k := last;
    }
  }

  // ------------------------------------------------------------------ proofs: selection

  lemma FirstIsBest(ops: seq<Op>, l: seq<nat>, acc: Acceptance)
    requires Valid(ops, l) && Sorted(ops, l)
    ensures match FirstAccepted(l, acc)
            case None => forall i | i in l :: !acc(i)
            case Some(x) => x in l && acc(x) && forall i | i in l && acc(i) && i != x :: Precedes(ops, x, i)
  {
    if |l| > 0 {
      SortedTail(ops, l);
      FirstIsBest(ops, l[1..], acc);
      assert forall i | i in l :: i == l[0] || i in l[1..];
    }
  }

  lemma FirstConcat(a: seq<nat>, b: seq<nat>, acc: Acceptance)
    ensures FirstAccepted(a + b, acc) == (if FirstAccepted(a, acc).Some? then FirstAccepted(a, acc) else FirstAccepted(b, acc))
  {
    if |a| == 0 { assert a + b == b; } else { assert (a + b)[1..] == a[1..] + b; FirstConcat(a[1..], b, acc); }
  }

  lemma TotalAccepts(ops: seq<Op>, p: Pattern, i: nat, req: Request, acc: Acceptance)
    requires i < |ops| && Total(ops, p, i) && Matches(p, req.path) && Consistent(ops, req, acc)
    ensures acc(i)
  {
    CoversSound(P(ops, i), p, req.path);
  }

  lemma FirstCut(ops: seq<Op>, p: Pattern, l: seq<nat>, req: Request, acc: Acceptance)
    requires Valid(ops, l) && Matches(p, req.path) && Consistent(ops, req, acc)
    ensures FirstAccepted(Cut(ops, p, l), acc) == FirstAccepted(l, acc)
    ensures |Cut(ops, p, l)| > 0 && Total(ops, p, Cut(ops, p, l)[|Cut(ops, p, l)| - 1]) ==> FirstAccepted(l, acc).Some?
  {
    if |l| > 0 {
      if Total(ops, p, l[0]) { TotalAccepts(ops, p, l[0], req, acc); }
      else {
        FirstCut(ops, p, l[1..], req, acc);
        var t := Cut(ops, p, l[1..]);
        if |t| > 0 { assert ([l[0]] + t)[|t|] == t[|t| - 1]; }
      }
    }
  }

  // x is the preferred operation of a verb that accepts the request (None: there is none).
  ghost predicate BestOf(ops: seq<Op>, verb: Verb, acc: Acceptance, x: Spec.Option<nat>) {
    match x
    case None => forall i: nat | i < |ops| && ops[i].verb == verb :: !acc(i)
    case Some(x) => x < |ops| && ops[x].verb == verb && acc(x)
                    && forall i: nat | i < |ops| && ops[i].verb == verb && acc(i) && i != x :: Precedes(ops, x, i)
  }

  // When ServeMux picks rs[k], every operation that accepts the request reaches it.
  lemma AcceptedReaches(ops: seq<Op>, rs: seq<Reg>, req: Request, acc: Acceptance, k: nat, i: nat)
    requires PlanInv(ops, rs) && Consistent(ops, req, acc) && Picks(RoutesOf(ops, rs), req, k)
    requires i < |ops| && acc(i)
    ensures Reaches(ops, rs, rs[k], ops[i].verb, i)
  {
    var r := rs[k];
    assert Answers(RouteOf(ops, rs, r), req);
    OverlapComplete(P(ops, i), r.pattern, req.path);
    if Elsewhere(rs, r, P(ops, i)) {
      var j: nat :| j < |rs| && rs[j].verb == r.verb && rs[j].pattern != r.pattern && Covers(r.pattern, rs[j].pattern) && Covers(rs[j].pattern, P(ops, i));
      CoversSound(rs[j].pattern, P(ops, i), req.path);
      assert Answers(RoutesOf(ops, rs)[j], req);
      SubsumesCovers(RouteOf(ops, rs, rs[j]), RouteOf(ops, rs, r));
      CoversAntisym(r.pattern, rs[j].pattern);
    }
  }

  lemma TriedIsBest(ops: seq<Op>, rs: seq<Reg>, req: Request, acc: Acceptance, k: nat, verb: Verb)
    requires PlanInv(ops, rs) && Consistent(ops, req, acc) && Picks(RoutesOf(ops, rs), req, k)
    ensures BestOf(ops, verb, acc, FirstAccepted(Tried(ops, rs, rs[k], verb), acc))
    ensures var l := Tried(ops, rs, rs[k], verb); |l| > 0 && Total(ops, rs[k].pattern, l[|l| - 1]) ==> FirstAccepted(l, acc).Some?
  {
    var r := rs[k];
    assert Answers(RouteOf(ops, rs, r), req);
    var all := Reaching(ops, rs, r, verb, |ops|);
    var l := Sort(ops, all);
    SortSorted(ops, all);
    FirstIsBest(ops, l, acc);
    FirstCut(ops, r.pattern, l, req, acc);
    assert Tried(ops, rs, r, verb) == Cut(ops, r.pattern, l);
    forall i: nat | i < |ops| && ops[i].verb == verb && acc(i) ensures i in l {
      AcceptedReaches(ops, rs, req, acc, k, i);
    }
  }

  // When ServeMux picks a GET route for a HEAD request, no HEAD operation accepts it.
  lemma NoHeadOp(ops: seq<Op>, rs: seq<Reg>, req: Request, acc: Acceptance, k: nat)
    requires PlanInv(ops, rs) && Consistent(ops, req, acc) && Picks(RoutesOf(ops, rs), req, k)
    requires req.verb.Head? && rs[k].verb.Get?
    ensures BestOf(ops, Head, acc, Spec.None)
  {
    forall i: nat | i < |ops| && ops[i].verb.Head? ensures !acc(i) {
      if acc(i) {
        assert Covered(rs, ops[i].verb, P(ops, i));
        var j: nat :| j < |rs| && rs[j].verb.Head? && Covers(rs[j].pattern, P(ops, i));
        CoversSound(rs[j].pattern, P(ops, i), req.path);
        assert Answers(RoutesOf(ops, rs)[j], req);
        SubsumesCovers(RouteOf(ops, rs, rs[j]), RouteOf(ops, rs, rs[k]));
      }
    }
  }

  // A route for HEAD goes on with the GET operations, unless its last operation takes the rest.
  lemma HeadGoesOn(ops: seq<Op>, rs: seq<Reg>, r: Reg)
    requires r.verb.Head?
    ensures var own := Tried(ops, rs, r, Head);
      RouteOf(ops, rs, r).ops
      == (if |own| > 0 && Total(ops, r.pattern, own[|own| - 1]) then own else own + Tried(ops, rs, r, Get))
  {}

  lemma PickedAnswers(ops: seq<Op>, rs: seq<Reg>, req: Request, acc: Acceptance, k: nat)
    requires PlanInv(ops, rs) && Consistent(ops, req, acc)
    requires Picks(RoutesOf(ops, rs), req, k)
    ensures MustAnswer(ops, req, acc, FirstAccepted(RoutesOf(ops, rs)[k].ops, acc))
  {
    var r := rs[k];
    assert Answers(RouteOf(ops, rs, r), req);
    TriedIsBest(ops, rs, req, acc, k, r.verb);
    if r.verb != req.verb {
      NoHeadOp(ops, rs, req, acc, k);
      assert RouteOf(ops, rs, r).ops == Tried(ops, rs, r, Get);
    } else if r.verb.Head? {
      TriedIsBest(ops, rs, req, acc, k, Get);
      HeadGoesOn(ops, rs, r);
      var own := Tried(ops, rs, r, Head);
      if |own| > 0 && Total(ops, r.pattern, own[|own| - 1]) {
        assert RouteOf(ops, rs, r).ops == own;
      } else {
        assert RouteOf(ops, rs, r).ops == own + Tried(ops, rs, r, Get);
        FirstConcat(own, Tried(ops, rs, r, Get), acc);
      }
    } else {
      assert RouteOf(ops, rs, r).ops == Tried(ops, rs, r, r.verb);
    }
  }

  // ------------------------------------------------------------------ proofs: redirects

  lemma StemMatches(p: Pattern, path: Path)
    requires WfPattern(p) && |path| > 0 && path[|path| - 1] != "" && Matches(p, path + [""])
    requires EndsInRest(p) ==> |p| == |path| + 1
    ensures HasStem(p) && Matches(Stem(p), path)
  {
    var longer := path + [""];
    if |path| == 1 {
      assert longer[1..] == [""];
      if p[0].Rest? { assert |p| == 1; }
      assert |p| > 1;
      assert Matches(p[1..], [""]);
      if !p[1].Rest? { assert Matches(p[1..][1..], longer[1..][1..]); }
      assert |p| == 2;
      assert Stem(p) == [p[0]];
    } else {
      assert longer[1..] == path[1..] + [""];
      if p[0].Rest? { assert |p| == 1; }
      assert EndsInRest(p) ==> EndsInRest(p[1..]) by { if EndsInRest(p) { assert p[1..][|p| - 2] == p[|p| - 1]; } }
      assert EndsInRest(p[1..]) ==> EndsInRest(p);
      StemMatches(p[1..], path[1..]);
      assert p[1..][|p| - 2] == p[|p| - 1];
      assert Stem(p)[1..] == Stem(p[1..]);
    }
  }

  lemma CoversNoRest(q: Pattern, p: Pattern)
    requires WfPattern(q) && WfPattern(p) && Covers(q, p) && !EndsInRest(q)
    ensures !EndsInRest(p)
  {
    if |p| > 0 && |q| > 0 {
      assert !q[0].Rest?;
      if |q| > 1 { assert q[1..][|q| - 2] == q[|q| - 1]; }
      CoversNoRest(q[1..], p[1..]);
      if |p| > 1 { assert p[1..][|p| - 2] == p[|p| - 1]; }
    }
  }

  // A request that an operation accepts is not redirected.
  lemma NotRedirected(ops: seq<Op>, rs: seq<Reg>, req: Request, acc: Acceptance, i: nat, k: nat)
    requires PlanInv(ops, rs) && Consistent(ops, req, acc) && Candidate(ops, req, acc, i)
    requires Picks(RoutesOf(ops, rs), req, k)
    ensures !Redirects(RoutesOf(ops, rs), req)
  {
    var routes := RoutesOf(ops, rs);
    if Redirects(routes, req) {
      var s: nat :| Picks(routes, WithSlash(req), s) && (EndsInRest(routes[s].pattern) ==> |routes[s].pattern| == |req.path| + 1);
      var q := rs[s];
      assert Answers(RouteOf(ops, rs, q), WithSlash(req));
      StemMatches(q.pattern, req.path);
      OverlapComplete(P(ops, i), Stem(q.pattern), req.path);
      assert Wanted(ops, q.verb, Stem(q.pattern));
      assert !Defective(ops, rs, s);
      assert Pinned(rs, q.verb, Stem(q.pattern));
      var x: nat :| x < |rs| && VerbAnswers(rs[x].verb, q.verb) && !EndsInRest(rs[x].pattern) && Covers(rs[x].pattern, Stem(q.pattern));
      CoversSound(rs[x].pattern, Stem(q.pattern), req.path);
      assert Answers(routes[x], req);
      if x != k {
        SubsumesCovers(routes[x], routes[k]);
        CoversNoRest(rs[x].pattern, rs[k].pattern);
      }
    }
  }

  // ------------------------------------------------------------------ the theorem

  lemma CandidateAnswered(ops: seq<Op>, rs: seq<Reg>, req: Request, acc: Acceptance, i: nat)
    requires PlanInv(ops, rs) && Consistent(ops, req, acc) && Candidate(ops, req, acc, i)
    ensures exists j | 0 <= j < |rs| :: Answers(RoutesOf(ops, rs)[j], req)
  {
    assert Covered(rs, ops[i].verb, P(ops, i));
    var j: nat :| j < |rs| && rs[j].verb == ops[i].verb && Covers(rs[j].pattern, P(ops, i));
    CoversSound(rs[j].pattern, P(ops, i), req.path);
    assert Answers(RoutesOf(ops, rs)[j], req);
  }

  // For every request:
  //  - the handler of the pattern ServeMux picks runs the operation that must answer, or none
  //    when none must;
  //  - if an operation accepts the request, ServeMux picks a pattern and does not redirect.
  lemma PlanCorrect(ops: seq<Op>, req: Request, acc: Acceptance)
    requires Plan(ops).Some? && Consistent(ops, req, acc)
    ensures var routes := Plan(ops).value;
            && (forall k: nat | Picks(routes, req, k) :: MustAnswer(ops, req, acc, FirstAccepted(routes[k].ops, acc)))
            && ((exists i: nat :: Candidate(ops, req, acc, i)) ==> (exists k: nat :: Picks(routes, req, k)) && !Redirects(routes, req))
  {
    var rs := Regs(ops).value;
    var routes := RoutesOf(ops, rs);
    assert Plan(ops).value == routes;
    forall k: nat | Picks(routes, req, k) ensures MustAnswer(ops, req, acc, FirstAccepted(routes[k].ops, acc)) { PickedAnswers(ops, rs, req, acc, k); }
    if i: nat :| Candidate(ops, req, acc, i) {
      CandidateAnswered(ops, rs, req, acc, i);
      RegsRegister(ops, rs);
      var k := SomePick(routes, req, |routes|);
      assert Picks(routes, req, k);
      NotRedirected(ops, rs, req, acc, i, k);
    }
  }

  // Running the only operation of a Direct route without testing it changes nothing.
  lemma DirectCorrect(ops: seq<Op>, r: Route, req: Request, acc: Acceptance)
    requires Direct(ops, r) && Answers(r, req) && Consistent(ops, req, acc)
    ensures FirstAccepted(r.ops, acc) == Spec.Some(r.ops[0])
  {
    TotalAccepts(ops, r.pattern, r.ops[0], req, acc);
  }
}
