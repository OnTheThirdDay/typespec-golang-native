// The segments of a URI template, as the route planner sees them (TemplateOf), and the proofs of
// what RouteSpec.Consistent assumes of the generated tests of routes:
//  - AcceptsOnlyPattern: the regular expression of a template such as /files/{name}.json accepts
//    only paths that its ServeMux pattern matches;
//  - PlainExact: a plain template (RouteSpec.Exact, run without a test) can write every path its
//    pattern matches.
module Templates {
  import Spec
  import opened UriSpec
  import RouteSpec
  import Uris
  import opened TemplateSpec

  // ------------------------------------------------------------------ the segments of a template

  // The template as characters and variables; j counts the variables (the groups of the
  // regular expression).
  datatype Tok = C(c: char) | H(v: Var, j: nat)

  function Chars(t: string): seq<Tok> { seq(|t|, i requires 0 <= i < |t| => C(t[i])) }

  function Toks(es: seq<Elem>, j: nat): seq<Tok> {
    if |es| == 0 then []
    else match es[0]
      case Lit(t) => Chars(t) + Toks(es[1..], j)
      case Hole(v) => [H(v, j)] + Toks(es[1..], j + 1)
  }

  // The tokens between slashes.
  function SplitToks(ts: seq<Tok>): seq<seq<Tok>>
    ensures |SplitToks(ts)| > 0
  {
    if |ts| == 0 then [[]]
    else
      var rest := SplitToks(ts[1..]);
      if ts[0] == C('/') then [[]] + rest else [[ts[0]] + rest[0]] + rest[1..]
  }

  predicate AllChars(seg: seq<Tok>) { forall t <- seg :: t.C? }

  function Text(seg: seq<Tok>): string
    requires AllChars(seg)
  {
    seq(|seg|, i requires 0 <= i < |seg| => seg[i].c)
  }

  function Literals(seg: seq<Tok>): nat {
    if |seg| == 0 then 0 else (if seg[0].C? then 1 else 0) + Literals(seg[1..])
  }

  // A segment: literal text, unescaped as ServeMux compares it; {x} alone; a final {+x} alone;
  // anything else (also a variable that is optional, an object, or has a prefix modifier).
  // prefixed: the variables with a prefix modifier ({x:3}). Spec.None: an invalid escape.
  function Classify(seg: seq<Tok>, prefixed: set<nat>, last: bool): Spec.Option<RouteSpec.TSeg> {
    if AllChars(seg) then
      var d := Dec(Text(seg));
      if d.Some? then Spec.Some(RouteSpec.TLit(d.value)) else Spec.None
    else if |seg| == 1 && seg[0].H? && seg[0].j !in prefixed && !seg[0].v.optional && !seg[0].v.shape.Fields?
            && (seg[0].v.op.Simple? || (seg[0].v.op.Reserved? && last)) then
      Spec.Some(if seg[0].v.op.Simple? then RouteSpec.TVar else RouteSpec.TRest)
    else Spec.Some(RouteSpec.TMixed(Literals(seg), exists t <- seg :: t.H? && (t.v.op.Segment? || t.v.op.Reserved?)))
  }

  function ClassifyAll(segs: seq<seq<Tok>>, prefixed: set<nat>): Spec.Option<RouteSpec.Template> {
    if |segs| == 0 then Spec.Some([])
    else
      var s := Classify(segs[0], prefixed, |segs| == 1);
      var rest := ClassifyAll(segs[1..], prefixed);
      if s.Some? && rest.Some? then Spec.Some([s.value] + rest.value) else Spec.None
  }

  // The segments after the leading slash. Spec.None: the template does not start with a slash, or a
  // literal segment has an invalid escape.
  function TemplateOf(es: seq<Elem>, prefixed: set<nat>): Spec.Option<RouteSpec.Template> {
    var segs := SplitToks(Toks(es, 0));
    if segs[0] != [] then Spec.None else ClassifyAll(segs[1..], prefixed)
  }

  // The escaped text of each segment that is literal text (for printing the pattern).
  function SegmentTexts(es: seq<Elem>): seq<Spec.Option<string>> {
    var segs := SplitToks(Toks(es, 0));
    seq(|segs| - 1, i requires 0 <= i < |segs| - 1 => if AllChars(segs[i + 1]) then Spec.Some(Text(segs[i + 1])) else Spec.None)
  }

  // ------------------------------------------------------------------ the path a reading writes

  function Fill(ts: seq<Tok>, texts: seq<string>): string {
    if |ts| == 0 then ""
    else (match ts[0] case C(c) => [c] case H(_, j) => if j < |texts| then texts[j] else "") + Fill(ts[1..], texts)
  }

  // Every variable captured a text its group allows.
  predicate Captured(ts: seq<Tok>, texts: seq<string>, marks: set<char>) {
    forall t <- ts :: t.H? ==> t.j < |texts| && Captures(Uris.PartOf(Hole(t.v), marks), texts[t.j])
  }

  lemma FillAppend(a: seq<Tok>, b: seq<Tok>, texts: seq<string>)
    ensures Fill(a + b, texts) == Fill(a, texts) + Fill(b, texts)
  {
    if |a| > 0 { assert (a + b)[1..] == a[1..] + b; FillAppend(a[1..], b, texts); assert (a + b)[0] == a[0]; } else { assert a + b == b; }
  }

  lemma FillChars(t: string, texts: seq<string>)
    ensures Fill(Chars(t), texts) == t
  {
    if |t| > 0 { assert Chars(t)[1..] == Chars(t[1..]); FillChars(t[1..], texts); assert [t[0]] + t[1..] == t; }
  }

  // The path the regular expression read is the template filled with the captured texts.
  lemma WrittenFill(es: seq<Elem>, marks: set<char>, texts: seq<string>, j: nat)
    requires j <= |texts| && Fits(Uris.PartsOf(es, marks), texts[j..])
    ensures Written(Uris.PartsOf(es, marks), texts[j..]) == Fill(Toks(es, j), texts)
    ensures Captured(Toks(es, j), texts, marks)
  {
    if |es| > 0 {
      var ps := Uris.PartsOf(es, marks);
      assert ps[1..] == Uris.PartsOf(es[1..], marks);
      match es[0]
      case Lit(t) =>
        WrittenFill(es[1..], marks, texts, j);
        FillAppend(Chars(t), Toks(es[1..], j), texts);
        FillChars(t, texts);
      case Hole(v) =>
        assert texts[j..][1..] == texts[j + 1..];
        WrittenFill(es[1..], marks, texts, j + 1);
        FillAppend([H(v, j)], Toks(es[1..], j + 1), texts);
        assert Fill([H(v, j)], texts) == texts[j];
    }
  }

  // ------------------------------------------------------------------ splitting at slashes

  lemma SplitToksFree(ts: seq<Tok>)
    requires C('/') !in ts
    ensures SplitToks(ts) == [ts]
  {
    if |ts| > 0 { SplitToksFree(ts[1..]); assert [ts[0]] + ts[1..] == ts; }
  }

  lemma SplitToksFirst(a: seq<Tok>, b: seq<Tok>)
    requires C('/') !in a
    ensures SplitToks(a + [C('/')] + b) == [a] + SplitToks(b)
  {
    var s := a + [C('/')] + b;
    if |a| == 0 {
      assert s[1..] == b;
    } else {
      assert s[1..] == a[1..] + [C('/')] + b;
      SplitToksFirst(a[1..], b);
      assert a == [a[0]] + a[1..];
    }
  }

  // The first slash of a sequence of tokens.
  lemma FirstSlash(ts: seq<Tok>) returns (a: seq<Tok>, b: seq<Tok>)
    requires C('/') in ts
    ensures ts == a + [C('/')] + b && C('/') !in a
  {
    if ts[0] == C('/') { return [], ts[1..]; }
    a, b := FirstSlash(ts[1..]);
    a := [ts[0]] + a;
  }

  lemma DecNonEmpty(s: string)
    requires s != "" && Dec(s).Some?
    ensures Dec(s).value != ""
  {}

  // ------------------------------------------------------------------ the theorem

  // A variable read as {x} alone in its segment captured a nonempty text without a slash: the
  // slash is not in its group, since {x} percent-encodes it.
  lemma VarText(v: Var, marks: set<char>, s: string)
    requires v.op.Simple? && !v.optional && !v.shape.Fields? && Captures(Uris.PartOf(Hole(v), marks), s)
    ensures s != "" && '/' !in s
  {
    assert !Uris.IsNamed(v);
    assert Uris.Avoids(v, '/');
    var p := Uris.PartOf(Hole(v), marks);
    assert '/' in p.without;
    if '/' in s { var i :| 0 <= i < |s| && s[i] == '/'; assert s[|p.prefix|..][i] == '/'; }
  }

  lemma SegmentsMatch(ts: seq<Tok>, texts: seq<string>, marks: set<char>, prefixed: set<nat>, t: RouteSpec.Template, path: RouteSpec.Path)
    requires Captured(ts, texts, marks) && ClassifyAll(SplitToks(ts), prefixed) == Spec.Some(t)
    requires DecAll(Split(Fill(ts, texts), '/')) == Spec.Some(path)
    ensures RouteSpec.Matches(RouteSpec.PatternOf(t), path)
    decreases |ts|
  {
    var segs := SplitToks(ts);
    var seg, rest: seq<Tok>, more: bool;
    if C('/') in ts {
      seg, rest := FirstSlash(ts);
      SplitToksFirst(seg, rest);
      more := true;
    } else {
      SplitToksFree(ts);
      seg, rest, more := ts, [], false;
    }
    assert segs[0] == seg;
    var k := Classify(seg, prefixed, |segs| == 1).value;
    assert t[0] == k;
    if k.TMixed? || k.TRest? {
      assert RouteSpec.PatternOf(t) == [RouteSpec.Rest];
      return;
    }
    // A literal segment or {x}: its text has no slash.
    var text := Fill(seg, texts);
    if k.TLit? {
      assert AllChars(seg);
      SegText(seg, texts);
    } else {
      assert seg == [seg[0]] && seg[0] in ts;
      VarText(seg[0].v, marks, texts[seg[0].j]);
      assert text == texts[seg[0].j] + Fill([], texts);
    }
    assert '/' !in text;
    if more {
      assert ts == seg + ([C('/')] + rest);
      FillAppend(seg, [C('/')] + rest, texts);
      FillAppend([C('/')], rest, texts);
      assert Fill([C('/')], texts) == ['/'] + Fill([], texts) == ['/'];
      assert Fill(ts, texts) == text + (['/'] + Fill(rest, texts));
      assert Fill(ts, texts) == text + ['/'] + Fill(rest, texts);
      Uris.SplitFirst(text, Fill(rest, texts), '/');
      assert segs[1..] == SplitToks(rest);
      assert forall x <- rest :: x in ts;
      SegmentsMatch(rest, texts, marks, prefixed, t[1..], path[1..]);
    } else {
      Uris.SplitFree(text, '/');
      assert t == [k];
    }
    if k.TVar? { DecNonEmpty(text); }
  }

  // Without a single escaped slash, ServeMux sees the unescaped segments as they are.
  lemma NoSlashSegments(ss: seq<string>)
    requires forall s <- ss :: Dec(s) != Spec.Some("/")
    requires DecAll(ss).Some?
    ensures MuxSegments(DecAll(ss).value) == DecAll(ss).value
  {
    if |ss| > 0 {
      assert forall s <- ss[1..] :: s in ss;
      NoSlashSegments(ss[1..]);
      assert ss[0] in ss;
      var r := DecAll(ss).value;
      assert r == [Dec(ss[0]).value] + DecAll(ss[1..]).value;
      assert MuxSegments(r) == [MuxSegment(r[0])] + MuxSegments(r[1..]);
    }
  }

  lemma SegText(seg: seq<Tok>, texts: seq<string>)
    requires AllChars(seg) && C('/') !in seg
    ensures Fill(seg, texts) == Text(seg) && '/' !in Text(seg)
  {
    if |seg| > 0 {
      SegText(seg[1..], texts);
      assert Text(seg) == [seg[0].c] + Text(seg[1..]);
    }
  }

  // The test of a route accepts only paths that its ServeMux pattern matches: whatever texts
  // the regular expression of the template captures, the segments of the path match the
  // pattern of its segments (RouteSpec.Consistent, for the routes of templates).
  lemma AcceptsOnlyPattern(es: seq<Elem>, prefixed: set<nat>, raw: string, texts: seq<string>, path: RouteSpec.Path)
    requires Uris.Plan(es).Some? && TemplateOf(es, prefixed).Some?
    requires Reads(Uris.Plan(es).value, raw, texts)
    requires MuxPath(raw) == Spec.Some(path) && NoSlashSegment(raw)
    ensures RouteSpec.Matches(RouteSpec.PatternOf(TemplateOf(es, prefixed).value), path)
  {
    var d := DecAll(Split(raw[1..], '/'));
    NoSlashSegments(Split(raw[1..], '/'));
    assert path == MuxSegments(d.value) == d.value;
    var marks := if Uris.Separable(Uris.PartsOf(es, {})) then {} else Uris.Marks(es);
    assert Uris.Plan(es).value == Uris.PartsOf(es, marks);
    assert texts[0..] == texts;
    WrittenFill(es, marks, texts, 0);
    var ts := Toks(es, 0);
    assert raw == Fill(ts, texts);
    // The template starts with a slash: its first segment is empty.
    assert SplitToks(ts)[0] == [];
    if ts == [] {
      assert raw == "";
      return;
    }
    if ts[0] != C('/') {
      assert SplitToks(ts)[0] == [ts[0]] + SplitToks(ts[1..])[0];
    }
    assert ts == [] + [C('/')] + ts[1..];
    SplitToksFirst([], ts[1..]);
    FillAppend([C('/')], ts[1..], texts);
    assert raw[1..] == Fill(ts[1..], texts);
    assert forall x <- ts[1..] :: x in ts;
    SegmentsMatch(ts[1..], texts, marks, prefixed, TemplateOf(es, prefixed).value, path);
  }

  // ------------------------------------------------------------------ the converse, for plain templates

  // The variables of a template are numbered in order.
  predicate Increasing(ts: seq<Tok>) {
    forall p, q | 0 <= p < q < |ts| && ts[p].H? && ts[q].H? :: ts[p].j < ts[q].j
  }

  function Holes(es: seq<Elem>): nat {
    if |es| == 0 then 0 else (if es[0].Hole? then 1 else 0) + Holes(es[1..])
  }

  lemma CharsFree(t: string)
    ensures forall x <- Chars(t) :: x.C?
  {}

  lemma TokHoles(es: seq<Elem>, j: nat)
    ensures Increasing(Toks(es, j))
    ensures forall x <- Toks(es, j) | x.H? :: j <= x.j < j + Holes(es)
  {
    if |es| > 0 {
      TokHoles(es[1..], if es[0].Hole? then j + 1 else j);
      var ts := Toks(es, j);
      match es[0]
      case Lit(t) =>
        var a, b := Chars(t), Toks(es[1..], j);
        assert ts == a + b;
        forall x <- ts | x.H? ensures j <= x.j < j + Holes(es) { assert x in b; }
      case Hole(v) =>
        var b := Toks(es[1..], j + 1);
        assert ts == [H(v, j)] + b;
        forall p, q | 0 <= p < q < |ts| && ts[p].H? && ts[q].H? ensures ts[p].j < ts[q].j {
          assert ts[q] == b[q - 1] && ts[q] in b;
          if p > 0 { assert ts[p] == b[p - 1]; }
        }
        forall x <- ts | x.H? ensures j <= x.j < j + Holes(es) { if x != H(v, j) { assert x in b; } }
    }
  }

  lemma IncreasingAfter(ts: seq<Tok>, k: nat)
    requires Increasing(ts) && k <= |ts|
    ensures Increasing(ts[k..])
    ensures forall p, x | 0 <= p < k && ts[p].H? && x in ts[k..] && x.H? :: ts[p].j < x.j
  {
    forall p, x | 0 <= p < k && ts[p].H? && x in ts[k..] && x.H? ensures ts[p].j < x.j {
      var q :| 0 <= q < |ts[k..]| && ts[k..][q] == x;
      assert ts[k + q] == x;
    }
    forall p, q | 0 <= p < q < |ts[k..]| && ts[k..][p].H? && ts[k..][q].H? ensures ts[k..][p].j < ts[k..][q].j {
      assert ts[k..][p] == ts[k + p] && ts[k..][q] == ts[k + q];
    }
  }

  // The value of a variable that captured s: undefined when empty.
  function ValueOf(v: Var, s: string): Spec.Option<Value> {
    if s == "" then Spec.None else Spec.Some(if v.shape.One? then Scalar(s) else Many([s]))
  }

  function XsFrom(es: seq<Elem>, j: nat, vals: seq<string>): seq<Spec.Option<Value>> {
    if |es| == 0 then []
    else if es[0].Lit? then XsFrom(es[1..], j, vals)
    else [ValueOf(es[0].v, if j < |vals| then vals[j] else "")] + XsFrom(es[1..], j + 1, vals)
  }

  // The variable of a plain segment holds vals[j], and its expansion is texts[j].
  predicate Good(x: Tok, prefixed: set<nat>, vals: seq<string>, texts: seq<string>) {
    x.H? ==>
      && x.j < |vals| && x.j < |texts| && (x.v.op.Simple? || x.v.op.Reserved?) && !x.v.shape.Fields?
      && x.j !in prefixed && Carries(x.v.op, vals[x.j]) && texts[x.j] == Enc(x.v.op, vals[x.j])
  }

  lemma EncEmpty(op: Op, s: string)
    requires Bytes(s)
    ensures (Enc(op, s) == "") == (s == "")
  {}

  lemma ExpandLoose(v: Var, s: string)
    requires (v.op.Simple? || v.op.Reserved?) && !v.shape.Fields? && Carries(v.op, s)
    ensures var x := ValueOf(v, s);
            && (x.Some? ==> HasValue(Loose(v), x.value) && Expand(Loose(v), x.value) != "")
            && (x.None? ==> Loose(v).optional)
            && (x.Some? ==> HasValue(Loose(v), x.value)) && Expansion(Loose(v), x) == Enc(v.op, s)
  {
    EncEmpty(v.op, s);
    var w := Loose(v);
    if s != "" {
      if v.shape.One? {
        assert HasValue(w, Scalar(s));
      } else {
        assert HasValue(w, Many([s]));
        assert Listed(w.op, Spec.None, [s]) == [Enc(w.op, s)];
      }
    }
  }

  lemma LooseTail(es: seq<Elem>)
    requires |es| > 0
    ensures LooseAll(es)[1..] == LooseAll(es[1..])
    ensures LooseAll(es)[0] == if es[0].Hole? then Hole(Loose(es[0].v)) else es[0]
  {}

  // The values a request gives the variables write the path of the tokens.
  lemma PathFill(es: seq<Elem>, j: nat, prefixed: set<nat>, vals: seq<string>, texts: seq<string>)
    requires forall x <- Toks(es, j) :: Good(x, prefixed, vals, texts)
    ensures HasValues(LooseAll(es), XsFrom(es, j, vals))
    ensures UriSpec.Path(LooseAll(es), XsFrom(es, j, vals)) == Fill(Toks(es, j), texts)
    ensures forall i | j <= i < j + |XsFrom(es, j, vals)| :: i !in prefixed
  {
    if |es| > 0 {
      LooseTail(es);
      var les := LooseAll(es);
      match es[0]
      case Lit(t) =>
        assert forall x <- Toks(es[1..], j) :: x in Toks(es, j);
        PathFill(es[1..], j, prefixed, vals, texts);
        assert XsFrom(es, j, vals) == XsFrom(es[1..], j, vals);
        FillAppend(Chars(t), Toks(es[1..], j), texts);
        FillChars(t, texts);
      case Hole(v) =>
        assert forall x <- Toks(es[1..], j + 1) :: x in Toks(es, j);
        assert H(v, j) in Toks(es, j) && Good(H(v, j), prefixed, vals, texts);
        PathFill(es[1..], j + 1, prefixed, vals, texts);
        ExpandLoose(v, vals[j]);
        var xs := XsFrom(es, j, vals);
        assert xs == [ValueOf(v, vals[j])] + XsFrom(es[1..], j + 1, vals);
        assert xs[1..] == XsFrom(es[1..], j + 1, vals);
        FillAppend([H(v, j)], Toks(es[1..], j + 1), texts);
        assert Fill([H(v, j)], texts) == texts[j];
        assert |xs| == 1 + |XsFrom(es[1..], j + 1, vals)|;
    }
  }

  lemma FillSame(ts: seq<Tok>, a: seq<string>, b: seq<string>)
    requires |a| == |b| && forall x <- ts | x.H? && x.j < |a| :: a[x.j] == b[x.j]
    ensures Fill(ts, a) == Fill(ts, b)
  {
    if |ts| > 0 { assert forall x <- ts[1..] :: x in ts; FillSame(ts[1..], a, b); }
  }

  lemma EncAppend(op: Op, a: string, b: string)
    requires Carries(op, a + b)
    ensures Bytes(a) && Bytes(b) && Enc(op, a + b) == Enc(op, a) + Enc(op, b)
  {
    var s := a + b;
    assert forall i | 0 <= i < |b| :: b[i] == s[|a| + i];
    if |a| > 0 {
      Uris.CarriesTail(op, s);
      assert s[1..] == a[1..] + b && s[0] == a[0];
      EncAppend(op, a[1..], b);
      if op.Reserved? && Triplet(a) { assert s[1] == a[1] && s[2] == a[2]; }
    } else {
      assert s == b;
    }
  }

  lemma EncNoSlash(s: string)
    requires Carries(Reserved, s) && '/' !in s
    ensures '/' !in Enc(Reserved, s)
  {
    if |s| > 0 { Uris.CarriesTail(Reserved, s); EncNoSlash(s[1..]); }
  }

  lemma CarriesSlash(a: string, b: string)
    requires Carries(Reserved, a) && Carries(Reserved, b)
    ensures Carries(Reserved, a + "/" + b)
  {
    var s := a + "/" + b;
    assert FromHex('/').None?;
    forall i | 0 <= i < |s| ensures s[i] != '?' && s[i] != '#' && !Triplet(s[i..]) {
      if i < |a| {
        assert s[i] == a[i];
        if Triplet(s[i..]) {
          assert s[|a|] == '/';
          assert i + 3 <= |a|;
          assert s[i + 1] == a[i + 1] && s[i + 2] == a[i + 2];
          assert Triplet(a[i..]);
        }
      } else if i > |a| {
        assert s[i..] == b[i - |a| - 1..];
      }
    }
  }

  // A final {+x} holding the rest of the path, joined with slashes, writes the rest of the path.
  lemma RestRound(path: seq<string>)
    requires |path| > 0 && forall s <- path :: Carries(Reserved, s) && '/' !in s
    ensures Carries(Reserved, Join(path, '/'))
    ensures DecAll(Split(Enc(Reserved, Join(path, '/')), '/')) == Spec.Some(path)
  {
    var a := path[0];
    assert a in path;
    EncNoSlash(a);
    Uris.DecEnc(Reserved, a);
    if |path| == 1 {
      assert Join(path, '/') == a && path == [a];
      Uris.SplitFree(Enc(Reserved, a), '/');
      DecAllCons(Enc(Reserved, a), []);
      assert [Enc(Reserved, a)] + [] == [Enc(Reserved, a)] && [a] + [] == [a];
    } else {
      assert forall s <- path[1..] :: s in path;
      RestRound(path[1..]);
      var b := Join(path[1..], '/');
      CarriesSlash(a, b);
      assert Join(path, '/') == a + "/" + b;
      EncAppend(Reserved, a + "/", b);
      EncAppend(Reserved, a, "/");
      assert Enc(Reserved, "/") == "/";
      Uris.SplitFirst(Enc(Reserved, a), Enc(Reserved, b), '/');
      assert Enc(Reserved, a) + "/" + Enc(Reserved, b) == Enc(Reserved, a) + ['/'] + Enc(Reserved, b);
      DecAllCons(Enc(Reserved, a), Split(Enc(Reserved, b), '/'));
      assert path == [a] + path[1..];
    }
  }

  lemma DecAllCons(a: string, rest: seq<string>)
    ensures DecAll([a] + rest) == if Dec(a).Some? && DecAll(rest).Some? then Spec.Some([Dec(a).value] + DecAll(rest).value) else Spec.None
  {
    assert ([a] + rest)[0] == a && ([a] + rest)[1..] == rest;
  }

  lemma PlainTail(t: RouteSpec.Template, path: RouteSpec.Path)
    requires |t| > 0 && |path| > 1 && RouteSpec.IsPlain(t) && Writable(t, path) && !t[0].TRest?
    ensures RouteSpec.IsPlain(t[1..]) && Writable(t[1..], path[1..])
  {
    assert forall i | 0 <= i < |t[1..]| :: t[1..][i] == t[i + 1];
    assert forall s <- path[1..] :: s in path;
    forall k | RestStart(t[1..]) <= k < |path[1..]| ensures Carries(Reserved, path[1..][k]) && '/' !in path[1..][k] {
      assert path[1..][k] == path[k + 1];
    }
  }

  // The segments of a plain template, given the segments of a path its pattern matches: values
  // for its variables, and their expansions, which write the path.
  lemma {:isolate_assertions} Produce(ts: seq<Tok>, prefixed: set<nat>, t: RouteSpec.Template, path: RouteSpec.Path, n: nat)
      returns (vals: seq<string>, texts: seq<string>)
    requires ClassifyAll(SplitToks(ts), prefixed) == Spec.Some(t) && RouteSpec.IsPlain(t)
    requires RouteSpec.Matches(RouteSpec.PatternOf(t), path) && Writable(t, path)
    requires Increasing(ts) && forall x <- ts | x.H? :: x.j < n
    ensures |vals| == n && |texts| == n
    ensures forall x <- ts :: Good(x, prefixed, vals, texts)
    ensures DecAll(Split(Fill(ts, texts), '/')) == Spec.Some(path)
    decreases |ts|
  {
    var segs := SplitToks(ts);
    var seg, rest: seq<Tok>, more: bool;
    if C('/') in ts {
      seg, rest := FirstSlash(ts);
      SplitToksFirst(seg, rest);
      more := true;
    } else {
      SplitToksFree(ts);
      seg, rest, more := ts, [], false;
    }
    assert segs[0] == seg;
    var k := Classify(seg, prefixed, |segs| == 1).value;
    assert t[0] == k && !k.TMixed?;
    var p0 := RouteSpec.PatternOf(t);
    assert path[0] in path;
    if more {
      assert ts == seg + [C('/')] + rest;
      assert |segs| > 1 && t[1..] == ClassifyAll(SplitToks(rest), prefixed).value;
    } else {
      assert t == [k];
    }
    // The text of the first segment, and its value.
    var text: string;
    var j: int := -1;
    var val: string;
    if k.TLit? {
      SegText(seg, []);
      text := Text(seg);
      assert p0 == [RouteSpec.Lit(k.s)] + RouteSpec.PatternOf(t[1..]);
      assert Dec(text) == Spec.Some(path[0]);
      assert forall x <- seg :: !x.H?;
    } else if k.TVar? {
      j := seg[0].j;
      assert seg == [seg[0]] && seg[0] in ts;
      val := path[0];
      assert p0 == [RouteSpec.Wild] + RouteSpec.PatternOf(t[1..]);
      Uris.EncAvoids(Simple, Spec.None, val, '/');
      Uris.DecEnc(Simple, val);
      text := Enc(Simple, val);
    } else {
      assert k.TRest? && !more && path == path[0..];
      j := seg[0].j;
      assert seg == [seg[0]] && seg[0] in ts;
      assert forall s <- path :: Carries(Reserved, s) && '/' !in s by {
        forall s <- path ensures Carries(Reserved, s) && '/' !in s { var i :| 0 <= i < |path| && path[i] == s; }
      }
      RestRound(path);
      val := Join(path, '/');
      text := Enc(Reserved, val);
    }
    if more {
      assert |path| > 1;
      PlainTail(t, path);
      assert RouteSpec.Matches(RouteSpec.PatternOf(t[1..]), path[1..]);
      IncreasingAfter(ts, |seg| + 1);
      assert ts[|seg| + 1..] == rest;
      assert forall x <- rest :: x in ts;
      var v0, t0 := Produce(rest, prefixed, t[1..], path[1..], n);
      vals, texts := v0, t0;
      if j >= 0 {
        assert ts[0] == seg[0];
        vals, texts := v0[j := val], t0[j := text];
        FillSame(rest, texts, t0);
      }
      forall x <- ts ensures Good(x, prefixed, vals, texts) {
        if x in rest { assert Good(x, prefixed, v0, t0); if j >= 0 { assert ts[0].H?; } }
        else if x != C('/') { assert x in seg; }
      }
      if k.TLit? { SegText(seg, texts); }
      var r := Fill(rest, texts);
      FillAppend(seg, [C('/')] + rest, texts);
      FillAppend([C('/')], rest, texts);
      assert Fill([C('/')], texts) == ['/'];
      if j >= 0 { assert Fill(seg, texts) == texts[j] + Fill([], texts); }
      if j >= 0 { assert texts[j] == text; }
      assert ts == seg + ([C('/')] + rest);
      assert Fill(seg, texts) == text;
      assert Fill(ts, texts) == text + (['/'] + r);
      assert Fill(ts, texts) == text + ['/'] + r;
      assert '/' !in text;
      Uris.SplitFirst(text, r, '/');
      DecAllCons(text, Split(r, '/'));
      assert path == [path[0]] + path[1..];
    } else {
      vals, texts := seq(n, _ => ""), seq(n, _ => "");
      if j >= 0 {
        vals, texts := vals[j := val], texts[j := text];
        assert Fill(seg, texts) == texts[j] + Fill([], texts);
      } else {
        SegText(seg, texts);
      }
      forall x <- ts ensures Good(x, prefixed, vals, texts) { assert x in seg; }
      if j >= 0 { assert texts[j] == text; }
      assert Fill(ts, texts) == text;
      if !k.TRest? {
        assert path == [path[0]];
        Uris.SplitFree(text, '/');
        DecAllCons(text, []);
        assert [text] + [] == [text] && [path[0]] + [] == [path[0]];
      } else {
        assert DecAll(Split(text, '/')) == Spec.Some(path);
      }
    }
  }

  lemma MuxSame(path: seq<string>)
    requires forall s <- path :: s != "/"
    ensures MuxSegments(path) == path
  {
    assert forall i | 0 <= i < |path| :: path[i] in path;
  }

  // Every path that the pattern of a plain template matches is a path of the template: some
  // values of its variables write it. The generated server then runs the operation without
  // testing the path (RouteSpec.Exact): it takes no path that the template cannot write.
  lemma PlainExact(es: seq<Elem>, prefixed: set<nat>, path: RouteSpec.Path)
    requires TemplateOf(es, prefixed).Some? && RouteSpec.IsPlain(TemplateOf(es, prefixed).value)
    requires RouteSpec.Matches(RouteSpec.PatternOf(TemplateOf(es, prefixed).value), path)
    requires Writable(TemplateOf(es, prefixed).value, path)
    ensures exists xs :: HasValues(LooseAll(es), xs) && Prefixed(xs, prefixed)
                         && MuxPath(UriSpec.Path(LooseAll(es), xs)) == Spec.Some(path)
  {
    var t := TemplateOf(es, prefixed).value;
    var ts := Toks(es, 0);
    TokHoles(es, 0);
    if ts == [] {
      assert SplitToks(ts) == [[]] && t == [];
      assert false;
    }
    if ts[0] != C('/') {
      assert SplitToks(ts)[0] == [ts[0]] + SplitToks(ts[1..])[0];
    }
    assert ts == [] + [C('/')] + ts[1..];
    SplitToksFirst([], ts[1..]);
    IncreasingAfter(ts, 1);
    assert forall x <- ts[1..] :: x in ts;
    var vals, texts := Produce(ts[1..], prefixed, t, path, Holes(es));
    assert forall x <- ts :: Good(x, prefixed, vals, texts) by {
      forall x <- ts ensures Good(x, prefixed, vals, texts) { if x != C('/') { assert x in ts[1..]; } }
    }
    PathFill(es, 0, prefixed, vals, texts);
    var xs := XsFrom(es, 0, vals);
    var raw := UriSpec.Path(LooseAll(es), xs);
    FillAppend([C('/')], ts[1..], texts);
    assert raw == "/" + Fill(ts[1..], texts);
    assert raw[1..] == Fill(ts[1..], texts);
    MuxSame(path);
    assert Prefixed(xs, prefixed) by {
      forall j | j in prefixed && j < |xs| && xs[j].Some? ensures Short(xs[j].value) { assert 0 <= j < 0 + |xs|; }
    }
  }

  // ------------------------------------------------------------------ plain templates read by segment

  // The parser of the emitter writes no empty literal text (src/server.ts).
  predicate NoEmptyLit(es: seq<Elem>) {
    forall i | 0 <= i < |es| && es[i].Lit? :: |es[i].text| > 0
  }

  // A variable of a plain template among the tokens after the leading slash: alone between
  // slashes, required, and {x}, or {+x} at the very end.
  predicate HoleOk(u: seq<Tok>, p: nat)
    requires p < |u| && u[p].H?
  {
    && (p == 0 || u[p - 1] == C('/'))
    && (p + 1 == |u| || u[p + 1] == C('/'))
    && !u[p].v.optional
    && (u[p].v.op.Simple? || (u[p].v.op.Reserved? && p + 1 == |u|))
  }

  lemma PlainHoles(u: seq<Tok>, prefixed: set<nat>, t: RouteSpec.Template)
    requires ClassifyAll(SplitToks(u), prefixed) == Spec.Some(t) && RouteSpec.IsPlain(t)
    ensures forall p | 0 <= p < |u| && u[p].H? :: HoleOk(u, p)
    decreases |u|
  {
    if C('/') !in u {
      SplitToksFree(u);
      var s := Classify(u, prefixed, true);
      assert [u][0] == u && [u][1..] == [];
      assert s.Some? && t == [s.value];
      assert t[0] == s.value;
      forall p | 0 <= p < |u| && u[p].H? ensures HoleOk(u, p) {
        assert u[p] in u;
      }
    } else {
      var a, b := FirstSlash(u);
      SplitToksFirst(a, b);
      var segs := SplitToks(u);
      assert segs == [a] + SplitToks(b);
      assert segs[1..] == SplitToks(b);
      var sa := Classify(a, prefixed, false);
      var rest := ClassifyAll(SplitToks(b), prefixed);
      assert sa.Some? && rest.Some? && t == [sa.value] + rest.value;
      assert t[0] == sa.value;
      forall i | 0 <= i < |rest.value| ensures !rest.value[i].TMixed? { assert rest.value[i] == t[i + 1]; }
      PlainHoles(b, prefixed, rest.value);
      forall p | 0 <= p < |u| && u[p].H? ensures HoleOk(u, p) {
        if p < |a| {
          assert u[p] == a[p] && a[p] in a;
          assert u[1] == C('/');
        } else if p == |a| {
          assert u[p] == C('/');
        } else {
          var q := p - |a| - 1;
          assert u[p] == b[q];
          assert HoleOk(b, q);
          if q == 0 { assert u[p - 1] == C('/'); } else { assert u[p - 1] == b[q - 1]; }
          if q + 1 < |b| { assert u[p + 1] == b[q + 1]; }
        }
      }
    }
  }

  lemma TokSplit(es: seq<Elem>, k: nat, j: nat)
    requires k <= |es|
    ensures Toks(es, j) == Toks(es[..k], j) + Toks(es[k..], j + Holes(es[..k]))
    decreases k
  {
    if k == 0 {
      assert es[..0] == [] && es[0..] == es;
    } else {
      var j1 := if es[0].Hole? then j + 1 else j;
      TokSplit(es[1..], k - 1, j1);
      assert es[1..][..k - 1] == es[..k][1..];
      assert es[1..][k - 1..] == es[k..];
      assert es[..k][0] == es[0];
    }
  }

  // Where the variable es[k] is among the tokens, and what is next to it.
  lemma HoleAt(es: seq<Elem>, k: nat) returns (p: nat)
    requires k < |es| && es[k].Hole? && NoEmptyLit(es)
    ensures p == |Toks(es[..k], 0)| && p < |Toks(es, 0)|
    ensures Toks(es, 0)[p] == H(es[k].v, Holes(es[..k]))
    ensures k > 0 && es[k - 1].Lit? ==> Toks(es, 0)[p - 1] == C(es[k - 1].text[|es[k - 1].text| - 1])
    ensures k > 0 && es[k - 1].Hole? ==> Toks(es, 0)[p - 1].H?
    ensures k + 1 < |es| ==> p + 1 < |Toks(es, 0)|
    ensures k + 1 < |es| && es[k + 1].Lit? ==> Toks(es, 0)[p + 1] == C(es[k + 1].text[0])
    ensures k + 1 < |es| && es[k + 1].Hole? ==> Toks(es, 0)[p + 1].H?
  {
    var ts := Toks(es, 0);
    var h := Holes(es[..k]);
    TokSplit(es, k, 0);
    p := |Toks(es[..k], 0)|;
    var after := Toks(es[k..], h);
    assert es[k..][0] == es[k] && es[k..][1..] == es[k + 1..];
    assert after == [H(es[k].v, h)] + Toks(es[k + 1..], h + 1);
    assert ts == Toks(es[..k], 0) + after;
    if k > 0 {
      var pre := es[..k];
      TokSplit(pre, k - 1, 0);
      assert pre[..k - 1] == es[..k - 1] && pre[k - 1..] == [es[k - 1]];
      var last := Toks([es[k - 1]], Holes(es[..k - 1]));
      assert Toks(pre, 0) == Toks(es[..k - 1], 0) + last;
      assert [es[k - 1]][1..] == [];
      match es[k - 1]
      case Lit(t) =>
        assert last == Chars(t);
        assert |t| > 0;
        assert ts[p - 1] == last[|last| - 1];
      case Hole(v) =>
        assert last == [H(v, Holes(es[..k - 1]))];
        assert ts[p - 1] == last[0];
    }
    if k + 1 < |es| {
      var rest := es[k + 1..];
      assert rest[0] == es[k + 1] && rest[1..] == es[k + 2..];
      var nextToks := Toks(rest, h + 1);
      assert ts[p + 1..] == nextToks;
      match es[k + 1]
      case Lit(t) =>
        assert |t| > 0;
        assert nextToks == Chars(t) + Toks(es[k + 2..], h + 1);
        assert ts[p + 1] == nextToks[0];
      case Hole(v) =>
        assert nextToks[0] == H(v, h + 1);
        assert ts[p + 1] == nextToks[0];
    }
  }

  // The variables before es[k] come first among the tokens.
  lemma HoleBefore(es: seq<Elem>, i: nat, k: nat)
    requires i < k <= |es| && es[i].Hole?
    ensures |Toks(es[..i], 0)| < |Toks(es[..k], 0)|
  {
    var pre := es[..k];
    TokSplit(pre, i, 0);
    assert pre[..i] == es[..i];
    var mid := pre[i..];
    assert mid[0] == es[i];
    assert |Toks(mid, Holes(es[..i]))| > 0;
  }

  // The route of a plain template reads each variable from its segment: the generated server
  // tests such a route with its ServeMux pattern (tsgo.MatchesRoute) and reads the variables by
  // segment (Uris.SegmentCorrect), never with the regular expression of the template.
  lemma PlainFills(es: seq<Elem>, prefixed: set<nat>, k: nat)
    requires NoEmptyLit(es) && TemplateOf(es, prefixed).Some? && RouteSpec.IsPlain(TemplateOf(es, prefixed).value)
    requires k < |es| && es[k].Hole?
    ensures Uris.FillsSegments(es, k)
  {
    var t := TemplateOf(es, prefixed).value;
    var ts := Toks(es, 0);
    var p := HoleAt(es, k);
    if ts[0] != C('/') {
      assert SplitToks(ts)[0] == [ts[0]] + SplitToks(ts[1..])[0];
    }
    var u := ts[1..];
    assert ts == [] + [C('/')] + u;
    SplitToksFirst([], u);
    assert SplitToks(ts)[1..] == SplitToks(u);
    PlainHoles(u, prefixed, t);
    assert p > 0 by { if p == 0 { assert ts[0].H?; } }
    assert HoleOk(u, p - 1) by { assert u[p - 1] == ts[p]; }
    // es[0] is literal text that starts with a slash.
    assert es[0].Lit? && "/" <= es[0].text by {
      TokSplit(es, 1, 0);
      assert es[..1] == [es[0]] && [es[0]][1..] == [];
      if es[0].Hole? { assert ts[0].H?; }
      else { assert ts[0] == C(es[0].text[0]); }
    }
    assert k > 0 by { if k == 0 { assert ts[p].H? && p > 0; assert |Toks(es[..0], 0)| == 0; } }
    // The text before es[k] ends with a slash.
    assert ts[p - 1] == C('/') by { if p - 1 > 0 { assert ts[p - 1] == u[p - 2]; } }
    // The text after es[k] starts with a slash, and only a final {+x} is not {x}.
    if k + 1 < |es| {
      assert u[p] == ts[p + 1];
    }
    forall i | 0 <= i < k && es[i].Hole? ensures es[i].v.op.Simple? && !es[i].v.optional {
      var q := HoleAt(es, i);
      HoleBefore(es, i, k);
      assert u[q - 1] == ts[q] by { assert q > 0 by { if q == 0 { assert ts[0].H?; } } }
      assert HoleOk(u, q - 1);
    }
  }
}
