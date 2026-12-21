// The binding of path and query parameters: which regular expression reads a URI template, which
// templates are refused because their variables cannot be told apart, and which names of a query
// belong to which parameter.
module Uris {
  import opened UriSpec
  import Spec

  // ------------------------------------------------------------------ what an expansion contains

  predicate UpperHex(c: char) { '0' <= c <= '9' || 'A' <= c <= 'F' }

  // c occurs in no text that the operator writes.
  predicate TextAvoids(op: Op, chars: Option<set<char>>, c: char) {
    if op.Reserved? && (c == '?' || c == '#') then true
    else c != '%'
         && (Passes(op, c) ==> chars.Some? && c !in chars.value && (UpperHex(c) ==> forall x | x in chars.value :: Passes(op, x)))
  }

  // The names of fields can have any characters.
  function TextChars(v: Var): Option<set<char>> { if v.shape.Fields? then Spec.None else v.chars }

  function SeparatorOf(v: Var): char { if v.explode then Separator(v.op) else ',' }

  // c occurs in no expansion of the variable, its prefix aside. Only for variables read as Plain.
  predicate Avoids(v: Var, c: char) {
    TextAvoids(v.op, TextChars(v), c) && (v.shape.One? || c != SeparatorOf(v)) && (v.shape.Fields? && v.explode ==> c != '=')
  }

  // ------------------------------------------------------------------ the parts of a template

  // The characters at which a part of the template can end or start.
  function Marks(es: seq<Elem>): set<char> {
    if |es| == 0 then {}
    else (match es[0]
          case Lit(t) => if |t| == 0 then {} else {t[0], t[|t| - 1]}
          case Hole(v) => if |First(v.op)| == 0 then {} else {First(v.op)[0]}) + Marks(es[1..])
  }

  predicate IsNamed(v: Var) { v.op.Matrix? && !(v.shape.Fields? && v.explode) }

  // c occurs in no text after '=' in a matrix expansion.
  predicate NamedAvoids(v: Var, c: char) { TextAvoids(Matrix, TextChars(v), c) && c != ',' && c != '=' }

  function PartOf(e: Elem, marks: set<char>): Part {
    match e
    case Lit(t) => Text(t)
    case Hole(v) =>
      if IsNamed(v) then Named(v.name, (set c: char | c in {';', '/', '?', '#'} + marks && NamedAvoids(v, c)), v.explode && v.shape.Items?, v.optional)
      else Plain(First(v.op), (set c: char | c in {'/', '?', '#'} + marks && Avoids(v, c)), v.optional)
  }

  function PartsOf(es: seq<Elem>, marks: set<char>): seq<Part> {
    if |es| == 0 then [] else [PartOf(es[0], marks)] + PartsOf(es[1..], marks)
  }

  // ------------------------------------------------------------------ telling variables apart

  // Everything that can follow starts with '/' or ';', or there is nothing.
  predicate Stopped(rest: seq<Part>) {
    |rest| == 0 || match rest[0]
      case Text(t) => |t| > 0 && t[0] == '/'
      case Plain(prefix, _, optional) => |prefix| > 0 && prefix[0] in {'/', ';'} && (optional ==> Stopped(rest[1..]))
      case Named(_, _, _, optional) => optional ==> Stopped(rest[1..])
  }

  // What follows a group starts with a character at which the group ends.
  predicate Delimited(p: Part, rest: seq<Part>)
    requires !p.Text?
  {
    |rest| == 0 || match p
      case Text(_) => false
      case Plain(prefix, without, optional) =>
        (match rest[0]
         case Text(t) => |t| > 0 && Ends(p, t[0])
         case Plain(prefix', _, optional') => |prefix'| > 0 && Ends(p, prefix'[0]) && (optional' ==> Delimited(p, rest[1..]))
         case Named(_, _, _, optional') => Ends(p, ';') && (optional' ==> Delimited(p, rest[1..])))
      case Named(name, _, _, _) =>
        (match rest[0]
         case Text(t) => |t| > 0 && NamedEnds(p, t[0])
         case Plain(prefix', _, optional') => |prefix'| > 0 && NamedEnds(p, prefix'[0]) && (optional' ==> Delimited(p, rest[1..]))
         case Named(name', _, _, optional') => name' != name && Stopped(rest[1..]) && (optional' ==> Delimited(p, rest[1..])))
  }

  // A matrix group ends at a character outside its texts and names.
  predicate NamedEnds(p: Part, c: char)
    requires p.Named?
  {
    c in p.without && c != ';' && c != '=' && !Word(c)
  }

  predicate Ends(p: Part, c: char)
    requires p.Plain?
  {
    c in p.without && (p.optional && |p.prefix| > 0 ==> c != p.prefix[0])
  }

  // Read from the end of the path, each group starts after the last occurrence of a character
  // that it does not contain.
  predicate FromEnd(ps: seq<Part>) {
    |ps| == 0
    || (var last, init := ps[|ps| - 1], ps[..|ps| - 1];
        FromEnd(init) && match last
          case Text(_) => true
          case Named(_, _, _, _) => false
          case Plain(prefix, without, optional) =>
            !optional
            && (if |prefix| > 0 then |prefix| == 1 && prefix[0] in without
                else |init| > 0 && init[|init| - 1].Text? && |init[|init| - 1].text| > 0
                     && init[|init| - 1].text[|init[|init| - 1].text| - 1] in without))
  }

  predicate Separable(ps: seq<Part>) {
    |ps| == 0
    || (if ps[0].Text? then Separable(ps[1..]) else (Delimited(ps[0], ps[1..]) && Separable(ps[1..])) || FromEnd(ps[1..]))
  }

  predicate Word(c: char) { 'a' <= c <= 'z' || 'A' <= c <= 'Z' || '0' <= c <= '9' || c == '_' }

  // The names of variables are letters, digits and underscores.
  predicate GoodName(name: string) { |name| > 0 && forall i | 0 <= i < |name| :: Word(name[i]) }

  predicate GoodNames(es: seq<Elem>) { forall i | 0 <= i < |es| && es[i].Hole? :: GoodName(es[i].v.name) }

  // The regular expression of a template: the one that excludes the least, or else every mark
  // that the values cannot contain. None: two choices of values have the same path.
  function Plan(es: seq<Elem>): Option<seq<Part>> {
    var loose := PartsOf(es, {});
    if !GoodNames(es) then Spec.None
    else if Separable(loose) then Spec.Some(loose)
    else
      var strict := PartsOf(es, Marks(es));
      if Separable(strict) then Spec.Some(strict) else Spec.None
  }

  // The items or fields of a value cannot be told apart: {.x*} and {+x} write their separator in
  // a text as it is.
  predicate Blends(v: Var) {
    !v.shape.One?
    && (!TextAvoids(v.op, TextChars(v), SeparatorOf(v)) || (v.shape.Fields? && v.explode && !TextAvoids(v.op, Spec.None, '=')))
  }

  // ------------------------------------------------------------------ a variable that fills its segments

  function Slashes(s: string): nat { if |s| == 0 then 0 else (if s[0] == '/' then 1 else 0) + Slashes(s[1..]) }

  function SlashesBefore(es: seq<Elem>, k: nat): nat
    requires k <= |es|
  {
    if k == 0 then 0 else (if es[0].Lit? then Slashes(es[0].text) else 0) + SlashesBefore(es[1..], k - 1)
  }

  // The index, among the segments after the leading slash, of the segment that es[k] fills.
  function SegmentIndex(es: seq<Elem>, k: nat): int
    requires k <= |es|
  {
    SlashesBefore(es, k) - 1
  }

  // es[k] is {x} between slashes, after other such variables, or a final {+x}.
  predicate FillsSegments(es: seq<Elem>, k: nat) {
    k < |es| && es[k].Hole? && k > 0
    && (forall j | 0 <= j < k && es[j].Hole? :: es[j].v.op.Simple? && !es[j].v.optional)
    && es[0].Lit? && "/" <= es[0].text
    && es[k - 1].Lit? && |es[k - 1].text| > 0 && es[k - 1].text[|es[k - 1].text| - 1] == '/'
    && (k + 1 == |es| || (es[k].v.op.Simple? && es[k + 1].Lit? && "/" <= es[k + 1].text))
    && (es[k].v.op.Simple? || es[k].v.op.Reserved?)
  }

  // ------------------------------------------------------------------ query parameters

  function NamesOf(r: Reader): seq<string> {
    match r case Single(n) => [n] case Exploded(fs, _) => fs
  }

  function AllNames(rs: seq<Reader>, skip: int, at: nat): seq<string>
    requires at <= |rs|
    decreases |rs| - at
  {
    if at == |rs| then [] else (if at == skip then [] else NamesOf(rs[at])) + AllNames(rs, skip, at + 1)
  }

  // Two parameters that read the same name, or both the names that nothing declares.
  predicate Shared(rs: seq<Reader>) {
    exists i, j | 0 <= i < j < |rs| :: (KeepsRest(rs[i]) && KeepsRest(rs[j])) || exists n | n in NamesOf(rs[i]) :: n in NamesOf(rs[j])
  }

  predicate SomeKeeps(rs: seq<Reader>) { exists k | 0 <= k < |rs| :: KeepsRest(rs[k]) }

  // The names an exploded object reads from the query.
  function NamesFor(rs: seq<Reader>, literals: seq<string>, i: nat): Names
    requires i < |rs| && rs[i].Exploded?
  {
    if KeepsRest(rs[i]) || (rs[i].rest.Refused? && !SomeKeeps(rs)) then Except(AllNames(rs, i, 0) + Outside(literals, rs[i].fields))
    else Only(rs[i].fields)
  }

  // A literal name that the object itself declares stays readable.
  function Outside(literals: seq<string>, fields: seq<string>): seq<string> {
    if |literals| == 0 then [] else (if literals[0] in fields then [] else [literals[0]]) + Outside(literals[1..], fields)
  }

  lemma OutsideIn(literals: seq<string>, fields: seq<string>, n: string)
    ensures n in Outside(literals, fields) <==> n in literals && n !in fields
  {
    if |literals| > 0 {
      OutsideIn(literals[1..], fields, n);
      assert literals == [literals[0]] + literals[1..];
    }
  }

  lemma AllNamesIn(rs: seq<Reader>, skip: int, at: nat, n: string)
    requires at <= |rs|
    ensures n in AllNames(rs, skip, at) <==> exists k | at <= k < |rs| && k != skip :: Declares(rs[k], n)
    decreases |rs| - at
  {
    if at < |rs| {
      AllNamesIn(rs, skip, at + 1, n);
      assert n in NamesOf(rs[at]) <==> Declares(rs[at], n);
    }
  }

  // Every name of a query is read by the parameter that owns it and by no other: an object takes
  // the names it owns, and besides those only the names it must refuse.
  lemma QueryCorrect(rs: seq<Reader>, literals: seq<string>, i: nat, key: string)
    requires !Shared(rs) && i < |rs| && rs[i].Exploded?
    ensures Takes(NamesFor(rs, literals, i), key) <==> Owns(rs, literals, i, key) || Refuses(rs, literals, i, key)
    ensures !(Owns(rs, literals, i, key) && Refuses(rs, literals, i, key))
  {
    AllNamesIn(rs, i, 0, key);
    OutsideIn(literals, rs[i].fields, key);
    forall k | 0 <= k < |rs| && k != i && Declares(rs[k], key)
      ensures !Declares(rs[i], key)
    {
      var a, b := if k < i then k else i, if k < i then i else k;
      if Declares(rs[i], key) {
        assert key in NamesOf(rs[a]) && key in NamesOf(rs[b]);
      }
    }
  }

  lemma OneOwner(rs: seq<Reader>, literals: seq<string>, i: nat, j: nat, key: string)
    requires !Shared(rs) && i < j < |rs|
    ensures !(Owns(rs, literals, i, key) && Owns(rs, literals, j, key))
  {
    if Owns(rs, literals, i, key) && Owns(rs, literals, j, key) {
      if Declares(rs[i], key) && Declares(rs[j], key) {
        assert key in NamesOf(rs[i]) && key in NamesOf(rs[j]);
      }
    }
  }

  // ------------------------------------------------------------------ proofs: at most one reading

  // What can follow p in a path.
  predicate Follows(p: Part, w: string)
    requires !p.Text?
  {
    w == "" || match p
      case Plain(_, _, _) => Ends(p, w[0])
      case Named(name, _, _, _) => NamedEnds(p, w[0]) || (w[0] == ';' && Until(w[1..]) != name)
  }

  // The letters, digits and underscores at the start.
  function Until(s: string): string {
    if |s| == 0 || !Word(s[0]) then "" else [s[0]] + Until(s[1..])
  }

  lemma UntilName(name: string, rest: string)
    requires GoodName(name) || name == ""
    requires rest == "" || !Word(rest[0])
    ensures Until(name + rest) == name
  {
    if name == "" {
      assert name + rest == rest;
    } else {
      assert (name + rest)[1..] == name[1..] + rest;
      assert (name + rest)[0] == name[0];
      UntilName(name[1..], rest);
    }
  }

  predicate GoodParts(ps: seq<Part>) { forall i | 0 <= i < |ps| && ps[i].Named? :: GoodNamed(ps[i]) }

  predicate GoodNamed(p: Part) { p.Named? && GoodName(p.name) && ';' in p.without && '/' in p.without }

  lemma StoppedStarts(rest: seq<Part>, ts: seq<string>)
    requires Stopped(rest) && Fits(rest, ts)
    ensures var w := Written(rest, ts); w == "" || w[0] in {'/', ';'}
  {
    if |rest| > 0 && !rest[0].Text? && ts[0] == "" { StoppedStarts(rest[1..], ts[1..]); }
  }

  lemma NamedStarts(s: string, name: string, without: set<char>, repeated: bool, w: string)
    requires NamedItems(s, name, without, repeated) && GoodName(name)
    requires w == "" || !Word(w[0])
    ensures Until((s + w)[1..]) == name
  {
    var after := s[1 + |name|..];
    assert AfterName(after, name, without, repeated);
    if after != "" && after[0] != '=' { assert NamedItems(after, name, without, repeated); }
    assert (s + w)[1..] == name + (after + w);
    if after == "" { assert after + w == w; } else { assert (after + w)[0] == after[0]; }
    UntilName(name, after + w);
  }

  lemma DelimitedStarts(p: Part, rest: seq<Part>, ts: seq<string>)
    requires !p.Text? && Delimited(p, rest) && Fits(rest, ts) && GoodParts(rest)
    ensures Follows(p, Written(rest, ts))
  {
    if |rest| > 0 {
      if rest[0].Text? {
        assert Written(rest, ts)[0] == rest[0].text[0];
      } else if ts[0] == "" {
        assert GoodParts(rest[1..]);
        DelimitedStarts(p, rest[1..], ts[1..]);
        assert Written(rest, ts) == Written(rest[1..], ts[1..]);
      } else {
        var w := Written(rest[1..], ts[1..]);
        assert Written(rest, ts) == ts[0] + w;
        assert (ts[0] + w)[0] == ts[0][0];
        if rest[0].Named? && p.Named? {
          StoppedStarts(rest[1..], ts[1..]);
          assert GoodNamed(rest[0]);
          NamedStarts(ts[0], rest[0].name, rest[0].without, rest[0].repeated, w);
        }
      }
    }
  }

  // A later item of a named group starts with its name.
  lemma LaterItem(s: string, name: string, without: set<char>, repeated: bool, i: nat)
    requires GoodName(name) && ';' in without && i < |s| && s[i] == ';'
    ensures NamedItems(s, name, without, repeated) ==> NamedItems(s[i..], name, without, repeated)
    ensures AfterName(s, name, without, repeated) ==> NamedItems(s[i..], name, without, repeated)
    ensures AfterEquals(s, name, without, repeated) ==> NamedItems(s[i..], name, without, repeated)
    decreases |s|
  {
    if i == 0 {
      assert s[0..] == s;
    } else {
      if NamedItems(s, name, without, repeated) {
        if i < 1 + |name| { assert s[1..][i - 1] == name[i - 1]; }
        var j := 1 + |name|;
        LaterItem(s[j..], name, without, repeated, i - j);
        assert s[j..][i - j..] == s[i..];
      }
      LaterItem(s[1..], name, without, repeated, i - 1);
      assert s[1..][i - 1..] == s[i..];
    }
  }

  // The characters of a matrix group: ';', '=', those of the name and those of the texts.
  lemma NamedChars(s: string, name: string, without: set<char>, repeated: bool, i: nat)
    requires GoodName(name) && i < |s|
    ensures NamedItems(s, name, without, repeated) || AfterName(s, name, without, repeated) || AfterEquals(s, name, without, repeated)
            ==> s[i] == ';' || s[i] == '=' || Word(s[i]) || s[i] !in without
    decreases |s|, 1
  {
    if NamedItems(s, name, without, repeated) {
      var j := 1 + |name|;
      if 1 <= i < j { assert s[1..][i - 1] == name[i - 1]; }
      if i >= j { NamedChars(s[j..], name, without, repeated, i - j); }
    } else if i > 0 { NamedChars(s[1..], name, without, repeated, i - 1); }
  }

  // A group ends where what follows starts.
  lemma NotLonger(p: Part, x1: string, w1: string, x2: string, w2: string)
    requires !p.Text? && Captures(p, x1) && Captures(p, x2) && x1 + w1 == x2 + w2
    requires p.Named? ==> GoodNamed(p) && (w2 == "" || !Word(w2[0]))
    requires Follows(p, w1)
    ensures |x1| >= |x2|
  {
    if |x1| < |x2| {
      var n := |x1|;
      assert (x1 + w1)[n] == w1[0];
      assert (x2 + w2)[n] == x2[n];
      if p.Plain? {
        if n < |p.prefix| {
          assert x1 == "";
          assert x2[0] == p.prefix[0];
        } else {
          assert x2[n] == x2[|p.prefix|..][n - |p.prefix|];
        }
      } else {
        NamedChars(x2, p.name, p.without, p.repeated, n);
        if w1[0] == ';' {
          LaterItem(x2, p.name, p.without, p.repeated, n);
          assert w1 == (x1 + w1)[n..] == (x2 + w2)[n..] == x2[n..] + w2;
          NamedStarts(x2[n..], p.name, p.without, p.repeated, w2);
        }
      }
    }
  }

  lemma FollowsWord(p: Part, w: string)
    requires p.Named? && Follows(p, w)
    ensures w == "" || !Word(w[0])
  {}

  lemma FitsInit(ps: seq<Part>, ts: seq<string>)
    requires |ps| > 0 && Fits(ps, ts)
    ensures var init, last := ps[..|ps| - 1], ps[|ps| - 1];
            if last.Text? then Fits(init, ts) && Written(ps, ts) == Written(init, ts) + last.text
            else |ts| > 0 && Fits(init, ts[..|ts| - 1]) && Captures(last, ts[|ts| - 1])
                 && Written(ps, ts) == Written(init, ts[..|ts| - 1]) + ts[|ts| - 1]
  {
    var init, last := ps[..|ps| - 1], ps[|ps| - 1];
    if |ps| == 1 {
      if !last.Text? { assert |ts[1..]| == 0; assert ts[..|ts| - 1] == []; }
    } else {
      assert init[0] == ps[0] && init[1..] == ps[1..][..|ps[1..]| - 1];
      if ps[0].Text? {
        FitsInit(ps[1..], ts);
      } else {
        FitsInit(ps[1..], ts[1..]);
        if !last.Text? {
          assert ts[..|ts| - 1][1..] == ts[1..][..|ts[1..]| - 1];
        }
      }
    }
  }

  lemma WrittenEnd(ps: seq<Part>, ts: seq<string>)
    requires Fits(ps, ts) && |ps| > 0 && ps[|ps| - 1].Text? && |ps[|ps| - 1].text| > 0
    ensures var w, t := Written(ps, ts), ps[|ps| - 1].text; |w| > 0 && w[|w| - 1] == t[|t| - 1]
  {
    FitsInit(ps, ts);
  }

  lemma SameAfterMark(a1: string, b1: string, a2: string, b2: string, without: set<char>)
    requires a1 + b1 == a2 + b2 && |a1| > 0 && |a2| > 0
    requires a1[|a1| - 1] in without && a2[|a2| - 1] in without && Free(b1, without) && Free(b2, without)
    ensures a1 == a2 && b1 == b2
  {
    var s := a1 + b1;
    if |a1| < |a2| {
      assert s[|a2| - 1] == b1[|a2| - 1 - |a1|];
      assert (a2 + b2)[|a2| - 1] == a2[|a2| - 1];
    } else if |a2| < |a1| {
      assert (a2 + b2)[|a1| - 1] == b2[|a1| - 1 - |a2|];
      assert s[|a1| - 1] == a1[|a1| - 1];
    }
    assert a1 == s[..|a1|] && a2 == (a2 + b2)[..|a2|];
    assert b1 == s[|a1|..] && b2 == (a2 + b2)[|a2|..];
  }

  lemma SameFromEnd(ps: seq<Part>, x1: string, t1: seq<string>, x2: string, t2: seq<string>)
    requires FromEnd(ps) && Fits(ps, t1) && Fits(ps, t2) && x1 + Written(ps, t1) == x2 + Written(ps, t2)
    ensures t1 == t2 && x1 == x2
    decreases |ps|
  {
    if |ps| == 0 {
      assert x1 + "" == x1 && x2 + "" == x2;
    } else {
      var init, last := ps[..|ps| - 1], ps[|ps| - 1];
      FitsInit(ps, t1);
      FitsInit(ps, t2);
      if last.Text? {
        var a1, a2 := x1 + Written(init, t1), x2 + Written(init, t2);
        assert a1 + last.text == x1 + Written(ps, t1);
        assert a2 + last.text == x2 + Written(ps, t2);
        assert |a1| == |a2|;
        assert a1 == (a1 + last.text)[..|a1|] == a2;
        SameFromEnd(init, x1, t1, x2, t2);
      } else {
        var i1, i2, b1, b2 := t1[..|t1| - 1], t2[..|t2| - 1], t1[|t1| - 1], t2[|t2| - 1];
        var a1, a2 := x1 + Written(init, i1), x2 + Written(init, i2);
        assert a1 + b1 == x1 + Written(ps, t1);
        assert a2 + b2 == x2 + Written(ps, t2);
        var n := |last.prefix|;
        if n > 0 {
          assert b1 == last.prefix + b1[1..] && b2 == last.prefix + b2[1..];
          var c1, c2 := a1 + last.prefix, a2 + last.prefix;
          assert c1 + b1[1..] == a1 + b1 && c2 + b2[1..] == a2 + b2;
          SameAfterMark(c1, b1[1..], c2, b2[1..], last.without);
          assert a1 == c1[..|c1| - 1] && a2 == c2[..|c2| - 1];
        } else {
          WrittenEnd(init, i1);
          WrittenEnd(init, i2);
          assert b1[0..] == b1 && b2[0..] == b2;
          SameAfterMark(a1, b1, a2, b2, last.without);
        }
        SameFromEnd(init, x1, i1, x2, i2);
        assert t1 == i1 + [b1] && t2 == i2 + [b2];
      }
    }
  }

  // A path has at most one reading: whichever match the regular expression finds, its groups are
  // the expansions that were written.
  lemma OneReading(ps: seq<Part>, path: string, t1: seq<string>, t2: seq<string>)
    requires Separable(ps) && GoodParts(ps) && Reads(ps, path, t1) && Reads(ps, path, t2)
    ensures t1 == t2
  {
    if |ps| > 0 {
      var rest := ps[1..];
      if ps[0].Text? {
        var w1, w2, t := Written(rest, t1), Written(rest, t2), ps[0].text;
        assert w1 == (t + w1)[|t|..] == (t + w2)[|t|..] == w2;
        OneReading(rest, w1, t1, t2);
      } else {
        var w1, w2 := Written(rest, t1[1..]), Written(rest, t2[1..]);
        if FromEnd(rest) {
          SameFromEnd(rest, t1[0], t1[1..], t2[0], t2[1..]);
        } else {
          DelimitedStarts(ps[0], rest, t1[1..]);
          DelimitedStarts(ps[0], rest, t2[1..]);
          if ps[0].Named? {
            assert GoodNamed(ps[0]);
            FollowsWord(ps[0], w1);
            FollowsWord(ps[0], w2);
          }
          NotLonger(ps[0], t1[0], w1, t2[0], w2);
          NotLonger(ps[0], t2[0], w2, t1[0], w1);
          assert t1[0] == path[..|t1[0]|] && t2[0] == path[..|t2[0]|];
          assert w1 == path[|t1[0]|..] && w2 == path[|t2[0]|..];
          OneReading(rest, w1, t1[1..], t2[1..]);
        }
        assert t1 == [t1[0]] + t1[1..] && t2 == [t2[0]] + t2[1..];
      }
    }
  }

  // ------------------------------------------------------------------ proofs: texts

  lemma CarriesTail(op: Op, s: string)
    requires Carries(op, s) && |s| > 0
    ensures Carries(op, s[1..]) && (op.Reserved? ==> !Triplet(s))
  {
    assert s[0..] == s;
    forall i | 0 <= i < |s[1..]| ensures s[1..][i..] == s[1 + i..] && s[1..][i] == s[1 + i] {}
  }

  // A character that no text contains is not the '%' of an escape.
  lemma NotPercent(op: Op, chars: Option<set<char>>, c: char)
    requires TextAvoids(op, chars, c)
    ensures c != '%'
  {}

  lemma EncAvoids(op: Op, chars: Option<set<char>>, s: string, c: char)
    requires Carries(op, s) && TextAvoids(op, chars, c)
    requires chars.Some? ==> forall i | 0 <= i < |s| :: s[i] in chars.value
    ensures c !in Enc(op, s)
  {
    if |s| > 0 {
      CarriesTail(op, s);
      EncAvoids(op, chars, s[1..], c);
      if !Passes(op, s[0]) {
        NotPercent(op, chars, c);
        var a, b := HexDigit(s[0] as int / 16), HexDigit(s[0] as int % 16);
        assert UpperHex(a) && UpperHex(b);
        if c == a || c == b { assert Passes(op, c); assert s[0] in chars.value; }
      }
    }
  }

  lemma HexBack(n: nat)
    requires n < 16
    ensures FromHex(HexDigit(n)) == Spec.Some(n)
  {}

  lemma DecHex(c: char, rest: string)
    requires c as int < 256 && Dec(rest).Some?
    ensures Dec(['%', HexDigit(c as int / 16), HexDigit(c as int % 16)] + rest) == Spec.Some([c] + Dec(rest).value)
  {
    var h, l := c as int / 16, c as int % 16;
    HexBack(h);
    HexBack(l);
    var e := ['%', HexDigit(h), HexDigit(l)] + rest;
    assert e[0] == '%' && e[1] == HexDigit(h) && e[2] == HexDigit(l) && e[3..] == rest;
    assert Triplet(e);
    assert h * 16 + l == c as int;
  }

  lemma DecEnc(op: Op, s: string)
    requires Carries(op, s)
    ensures Dec(Enc(op, s)) == Spec.Some(s)
  {
    if |s| > 0 {
      CarriesTail(op, s);
      DecEnc(op, s[1..]);
      var rest := Enc(op, s[1..]);
      if Passes(op, s[0]) {
        assert Enc(op, s) == [s[0]] + rest;
        assert ([s[0]] + rest)[1..] == rest;
      } else {
        assert Enc(op, s) == ['%', HexDigit(s[0] as int / 16), HexDigit(s[0] as int % 16)] + rest;
        DecHex(s[0], rest);
      }
      assert s == [s[0]] + s[1..];
    }
  }

  // ------------------------------------------------------------------ proofs: lists

  predicate AllFree(parts: seq<string>, c: char) { forall i | 0 <= i < |parts| :: c !in parts[i] }

  lemma SplitFree(s: string, sep: char)
    requires sep !in s
    ensures Split(s, sep) == [s]
  {
    if |s| > 0 { SplitFree(s[1..], sep); assert s == [s[0]] + s[1..]; }
  }

  lemma SplitFirst(a: string, b: string, sep: char)
    requires sep !in a
    ensures Split(a + [sep] + b, sep) == [a] + Split(b, sep)
  {
    var s := a + [sep] + b;
    if |a| == 0 {
      assert s[1..] == b;
    } else {
      assert s[1..] == a[1..] + [sep] + b;
      SplitFirst(a[1..], b, sep);
      assert a == [a[0]] + a[1..];
    }
  }

  lemma SplitJoin(parts: seq<string>, sep: char)
    requires |parts| > 0 && AllFree(parts, sep)
    ensures Split(Join(parts, sep), sep) == parts
  {
    if |parts| == 1 {
      SplitFree(parts[0], sep);
    } else {
      SplitJoin(parts[1..], sep);
      SplitFirst(parts[0], Join(parts[1..], sep), sep);
    }
  }

  lemma JoinSplit(s: string, sep: char)
    ensures Join(Split(s, sep), sep) == s
  {
    if |s| > 0 {
      JoinSplit(s[1..], sep);
      var rest := Split(s[1..], sep);
      if s[0] == sep {
        assert ([""] + rest)[1..] == rest;
      } else if |rest| > 1 {
        assert ([[s[0]] + rest[0]] + rest[1..])[1..] == rest[1..];
      }
    }
  }

  lemma JoinAvoids(parts: seq<string>, sep: char, c: char)
    requires AllFree(parts, c) && c != sep
    ensures c !in Join(parts, sep)
  {
    if |parts| > 1 { JoinAvoids(parts[1..], sep, c); }
  }

  predicate TextsOf(op: Op, chars: Option<set<char>>, xs: seq<string>) {
    forall i | 0 <= i < |xs| :: Carries(op, xs[i]) && (chars.Some? ==> forall j | 0 <= j < |xs[i]| :: xs[i][j] in chars.value)
  }

  lemma ListedAvoids(op: Op, chars: Option<set<char>>, xs: seq<string>, c: char)
    requires TextsOf(op, chars, xs) && TextAvoids(op, chars, c)
    ensures |Listed(op, Spec.None, xs)| == |xs| && AllFree(Listed(op, Spec.None, xs), c)
  {
    if |xs| > 0 {
      EncAvoids(op, chars, xs[0], c);
      ListedAvoids(op, chars, xs[1..], c);
    }
  }

  lemma NamedListAvoids(name: string, xs: seq<string>)
    requires GoodName(name) && TextsOf(Matrix, Spec.None, xs)
    ensures |Listed(Matrix, Spec.Some(name), xs)| == |xs| && AllFree(Listed(Matrix, Spec.Some(name), xs), ';')
  {
    if |xs| > 0 {
      EncAvoids(Matrix, Spec.None, xs[0], ';');
      NamedListAvoids(name, xs[1..]);
    }
  }

  lemma DecListed(op: Op, xs: seq<string>)
    requires TextsOf(op, Spec.None, xs)
    ensures DecAll(Listed(op, Spec.None, xs)) == Spec.Some(xs)
  {
    if |xs| > 0 {
      DecEnc(op, xs[0]);
      DecListed(op, xs[1..]);
      assert Listed(op, Spec.None, xs)[1..] == Listed(op, Spec.None, xs[1..]);
      assert xs == [xs[0]] + xs[1..];
    }
  }

  lemma CutAssigned(name: string, text: string)
    ensures CutNamed(Assigned(name, text), name) == Spec.Some(text)
  {
    if text != "" {
      var s := name + "=" + text;
      assert |s| > |name|;
      assert s[|name + "="|..] == text;
    }
  }

  lemma CutListed(name: string, xs: seq<string>)
    requires TextsOf(Matrix, Spec.None, xs)
    ensures CutAll(Listed(Matrix, Spec.Some(name), xs), name) == Spec.Some(Listed(Matrix, Spec.None, xs))
  {
    if |xs| > 0 {
      CutAssigned(name, Enc(Matrix, xs[0]));
      CutListed(name, xs[1..]);
      assert Listed(Matrix, Spec.Some(name), xs)[1..] == Listed(Matrix, Spec.Some(name), xs[1..]);
    }
  }

  lemma PairFlat(ps: seq<(string, string)>)
    ensures PairUp(Flat(ps)) == Spec.Some(ps)
  {
    if |ps| > 0 {
      PairFlat(ps[1..]);
      assert Flat(ps)[2..] == Flat(ps[1..]);
      assert ps == [ps[0]] + ps[1..];
    }
  }

  predicate PairsOf(op: Op, ps: seq<(string, string)>) { forall i | 0 <= i < |ps| :: Carries(op, ps[i].0) && Carries(op, ps[i].1) }

  lemma FlatTexts(op: Op, ps: seq<(string, string)>)
    requires PairsOf(op, ps)
    ensures TextsOf(op, Spec.None, Flat(ps))
  {
    if |ps| > 0 { FlatTexts(op, ps[1..]); }
  }

  lemma CutEqualsAt(k: string, v: string)
    requires '=' !in k
    ensures CutEquals(k + "=" + v) == (k, v, true) && CutEquals(k) == (k, "", false)
  {
    if |k| == 0 {
      assert (k + "=" + v)[1..] == v;
    } else {
      assert (k + "=" + v)[1..] == k[1..] + "=" + v;
      CutEqualsAt(k[1..], v);
      assert k == [k[0]] + k[1..];
    }
  }

  lemma AssignmentsAvoid(op: Op, ps: seq<(string, string)>, c: char)
    requires PairsOf(op, ps) && TextAvoids(op, Spec.None, c) && c != '='
    ensures |Assignments(op, ps)| == |ps| && AllFree(Assignments(op, ps), c)
  {
    if |ps| > 0 {
      EncAvoids(op, Spec.None, ps[0].0, c);
      EncAvoids(op, Spec.None, ps[0].1, c);
      AssignmentsAvoid(op, ps[1..], c);
    }
  }

  lemma DecAssignments(op: Op, ps: seq<(string, string)>)
    requires PairsOf(op, ps) && TextAvoids(op, Spec.None, '=')
    ensures DecPairs(Assignments(op, ps), op.Matrix?) == Spec.Some(ps)
  {
    if |ps| > 0 {
      var k, v := Enc(op, ps[0].0), Enc(op, ps[0].1);
      EncAvoids(op, Spec.None, ps[0].0, '=');
      CutEqualsAt(k, v);
      DecEnc(op, ps[0].0);
      DecEnc(op, ps[0].1);
      DecAssignments(op, ps[1..]);
      assert Assignments(op, ps)[1..] == Assignments(op, ps[1..]);
      assert ps == [ps[0]] + ps[1..];
    }
  }

  // ------------------------------------------------------------------ proofs: reading a value back

  lemma BodyOf(v: Var, text: string, named: bool)
    requires named ==> v.op.Matrix?
    ensures Body(v, First(v.op) + (if named then Assigned(v.name, text) else text), named) == Spec.Some(text)
  {
    var body := if named then Assigned(v.name, text) else text;
    assert (First(v.op) + body)[|First(v.op)|..] == body;
    if named { CutAssigned(v.name, text); }
  }

  // The generated reader returns the value that was written.
  lemma ReadBack(v: Var, x: Value)
    requires HasValue(v, x) && GoodName(v.name) && !Blends(v)
    ensures Receive(v, Expand(v, x)) == Spec.Some(x)
  {
    match x
    case Scalar(s) =>
      BodyOf(v, Enc(v.op, s), v.op.Matrix?);
      DecEnc(v.op, s);
    case Many(xs) =>
      assert TextsOf(v.op, v.chars, xs) && TextsOf(v.op, Spec.None, xs);
      ListedAvoids(v.op, v.chars, xs, SeparatorOf(v));
      DecListed(v.op, xs);
      if v.explode && v.op.Matrix? {
        var list := Listed(Matrix, Spec.Some(v.name), xs);
        NamedListAvoids(v.name, xs);
        SplitJoin(list, ';');
        CutListed(v.name, xs);
        BodyOf(v, Join(list, ';'), false);
      } else {
        var list := Listed(v.op, Spec.None, xs);
        SplitJoin(list, SeparatorOf(v));
        BodyOf(v, Join(list, SeparatorOf(v)), v.op.Matrix?);
        if v.explode { BodyOf(v, Join(list, SeparatorOf(v)), false); }
      }
    case Pairs(ps) =>
      assert PairsOf(v.op, ps);
      if v.explode {
        AssignmentsAvoid(v.op, ps, Separator(v.op));
        SplitJoin(Assignments(v.op, ps), Separator(v.op));
        DecAssignments(v.op, ps);
        BodyOf(v, Join(Assignments(v.op, ps), Separator(v.op)), false);
      } else {
        FlatTexts(v.op, ps);
        var list := Listed(v.op, Spec.None, Flat(ps));
        ListedAvoids(v.op, Spec.None, Flat(ps), ',');
        SplitJoin(list, ',');
        DecListed(v.op, Flat(ps));
        PairFlat(ps);
        BodyOf(v, Join(list, ','), v.op.Matrix?);
      }
  }

  // ------------------------------------------------------------------ proofs: expansions match

  lemma NamedText(name: string, text: string, without: set<char>, repeated: bool)
    requires Free(text, without)
    ensures NamedItems(";" + Assigned(name, text), name, without, repeated)
  {
    var s := ";" + Assigned(name, text);
    assert s[1..] == Assigned(name, text);
    if text == "" {
      assert s[1 + |name|..] == "";
    } else {
      assert s[1 + |name|..] == "=" + text;
      assert ("=" + text)[1..] == text;
      BodyText(text, name, without, repeated);
    }
  }

  lemma BodyText(text: string, name: string, without: set<char>, repeated: bool)
    requires Free(text, without)
    ensures AfterEquals(text, name, without, repeated)
  {
    if |text| > 0 { BodyText(text[1..], name, without, repeated); }
  }

  lemma BodyThen(text: string, rest: string, name: string, without: set<char>)
    requires Free(text, without) && NamedItems(rest, name, without, true)
    ensures AfterEquals(text + rest, name, without, true)
  {
    if |text| == 0 {
      assert text + rest == rest;
    } else {
      assert (text + rest)[1..] == text[1..] + rest;
      BodyThen(text[1..], rest, name, without);
    }
  }

  // A text in a matrix expansion avoids what its group excludes.
  lemma EncFree(chars: Option<set<char>>, s: string, without: set<char>)
    requires Carries(Matrix, s) && (chars.Some? ==> forall i | 0 <= i < |s| :: s[i] in chars.value)
    requires forall c | c in without :: TextAvoids(Matrix, chars, c)
    ensures Free(Enc(Matrix, s), without)
  {
    var e := Enc(Matrix, s);
    forall i | 0 <= i < |e| ensures e[i] !in without {
      if e[i] in without { EncAvoids(Matrix, chars, s, e[i]); }
    }
  }

  lemma NamedList(name: string, chars: Option<set<char>>, xs: seq<string>, without: set<char>)
    requires |xs| > 0 && TextsOf(Matrix, chars, xs)
    requires forall c | c in without :: TextAvoids(Matrix, chars, c)
    ensures NamedItems(";" + Join(Listed(Matrix, Spec.Some(name), xs), ';'), name, without, true)
  {
    var text := Enc(Matrix, xs[0]);
    EncFree(chars, xs[0], without);
    var list := Listed(Matrix, Spec.Some(name), xs);
    if |xs| == 1 {
      NamedText(name, text, without, true);
    } else {
      NamedList(name, chars, xs[1..], without);
      var rest := ";" + Join(Listed(Matrix, Spec.Some(name), xs[1..]), ';');
      assert list[1..] == Listed(Matrix, Spec.Some(name), xs[1..]);
      assert |list| > 1;
      var s := ";" + Join(list, ';');
      assert s == ";" + Assigned(name, text) + rest;
      if text == "" {
        assert s[1 + |name|..] == rest;
      } else {
        assert s[1 + |name|..] == "=" + (text + rest);
        assert ("=" + (text + rest))[1..] == text + rest;
        BodyThen(text, rest, name, without);
      }
      assert name <= s[1..];
    }
  }

  // What Avoids promises.
  lemma ExpandAvoids(v: Var, x: Value, c: char)
    requires HasValue(v, x) && !IsNamed(v) && Avoids(v, c)
    ensures c !in Expand(v, x)[|First(v.op)|..]
  {
    match x
    case Scalar(s) =>
      EncAvoids(v.op, v.chars, s, c);
    case Many(xs) =>
      assert TextsOf(v.op, v.chars, xs);
      ListedAvoids(v.op, v.chars, xs, c);
      JoinAvoids(Listed(v.op, Spec.None, xs), SeparatorOf(v), c);
    case Pairs(ps) =>
      if v.explode {
        AssignmentsAvoid(v.op, ps, c);
        JoinAvoids(Assignments(v.op, ps), Separator(v.op), c);
      } else {
        FlatTexts(v.op, ps);
        ListedAvoids(v.op, Spec.None, Flat(ps), c);
        JoinAvoids(Listed(v.op, Spec.None, Flat(ps)), ',', c);
      }
  }

  lemma CommaListFree(chars: Option<set<char>>, xs: seq<string>, without: set<char>)
    requires TextsOf(Matrix, chars, xs)
    requires forall c | c in without :: TextAvoids(Matrix, chars, c) && c != ','
    ensures Free(Join(Listed(Matrix, Spec.None, xs), ','), without)
  {
    var s := Join(Listed(Matrix, Spec.None, xs), ',');
    forall i | 0 <= i < |s| ensures s[i] !in without {
      if s[i] in without {
        ListedAvoids(Matrix, chars, xs, s[i]);
        JoinAvoids(Listed(Matrix, Spec.None, xs), ',', s[i]);
      }
    }
  }

  lemma ExpansionFits(v: Var, x: Value, marks: set<char>)
    requires HasValue(v, x) && Expand(v, x) != ""
    ensures Captures(PartOf(Hole(v), marks), Expand(v, x))
  {
    if IsNamed(v) {
      var w := PartOf(Hole(v), marks).without;
      assert forall c | c in w :: NamedAvoids(v, c);
      match x
      case Scalar(s) =>
        EncFree(v.chars, s, w);
        NamedText(v.name, Enc(v.op, s), w, false);
      case Many(xs) =>
        assert TextsOf(Matrix, v.chars, xs);
        if v.explode {
          NamedList(v.name, v.chars, xs, w);
        } else {
          CommaListFree(v.chars, xs, w);
          NamedText(v.name, Join(Listed(Matrix, Spec.None, xs), ','), w, false);
        }
      case Pairs(ps) =>
        FlatTexts(Matrix, ps);
        CommaListFree(Spec.None, Flat(ps), w);
        NamedText(v.name, Join(Listed(Matrix, Spec.None, Flat(ps)), ','), w, false);
    } else {
      var body := Expand(v, x)[|First(v.op)|..];
      forall i | 0 <= i < |body| ensures !Avoids(v, body[i]) {
        if Avoids(v, body[i]) { ExpandAvoids(v, x, body[i]); }
      }
    }
  }

  function Expansions(es: seq<Elem>, xs: seq<Option<Value>>): seq<string>
    requires HasValues(es, xs)
  {
    if |es| == 0 then []
    else if es[0].Lit? then Expansions(es[1..], xs)
    else [Expansion(es[0].v, xs[0])] + Expansions(es[1..], xs[1..])
  }

  lemma PathReads(es: seq<Elem>, xs: seq<Option<Value>>, marks: set<char>)
    requires HasValues(es, xs)
    ensures Reads(PartsOf(es, marks), Path(es, xs), Expansions(es, xs))
  {
    if |es| > 0 {
      assert PartsOf(es, marks)[1..] == PartsOf(es[1..], marks);
      if es[0].Lit? {
        PathReads(es[1..], xs, marks);
      } else {
        PathReads(es[1..], xs[1..], marks);
        if xs[0].Some? { ExpansionFits(es[0].v, xs[0].value, marks); }
        assert Expansions(es, xs)[1..] == Expansions(es[1..], xs[1..]);
      }
    }
  }

  lemma PartsGood(es: seq<Elem>, marks: set<char>)
    requires GoodNames(es)
    ensures |PartsOf(es, marks)| == |es| && GoodParts(PartsOf(es, marks))
  {
    if |es| > 0 {
      PartsGood(es[1..], marks);
      if es[0].Hole? && IsNamed(es[0].v) {
        assert NamedAvoids(es[0].v, ';') && NamedAvoids(es[0].v, '/');
      }
    }
  }

  lemma BindExpansions(es: seq<Elem>, xs: seq<Option<Value>>)
    requires HasValues(es, xs) && GoodNames(es)
    requires forall i | 0 <= i < |es| && es[i].Hole? :: !Blends(es[i].v)
    ensures Bind(es, Expansions(es, xs)) == Spec.Some(xs)
  {
    if |es| > 0 {
      if es[0].Lit? {
        BindExpansions(es[1..], xs);
      } else {
        BindExpansions(es[1..], xs[1..]);
        var ts := Expansions(es, xs);
        assert ts[1..] == Expansions(es[1..], xs[1..]);
        if xs[0].Some? { ReadBack(es[0].v, xs[0].value); }
        assert xs == [xs[0]] + xs[1..];
      }
    }
  }

  // The path written for any values matches the printed expression, whatever groups it finds are
  // the expansions, and binding them gives the values back.
  lemma PathCorrect(es: seq<Elem>, xs: seq<Option<Value>>)
    requires Plan(es).Some? && HasValues(es, xs)
    ensures Reads(Plan(es).value, Path(es, xs), Expansions(es, xs))
    ensures forall ts | Reads(Plan(es).value, Path(es, xs), ts) :: ts == Expansions(es, xs)
    ensures (forall i | 0 <= i < |es| && es[i].Hole? :: !Blends(es[i].v)) ==> Bind(es, Expansions(es, xs)) == Spec.Some(xs)
  {
    var marks := if Separable(PartsOf(es, {})) then {} else Marks(es);
    assert Plan(es).value == PartsOf(es, marks);
    PathReads(es, xs, marks);
    PartsGood(es, marks);
    forall ts | Reads(Plan(es).value, Path(es, xs), ts) ensures ts == Expansions(es, xs) {
      OneReading(Plan(es).value, Path(es, xs), ts, Expansions(es, xs));
    }
    if forall i | 0 <= i < |es| && es[i].Hole? :: !Blends(es[i].v) { BindExpansions(es, xs); }
  }

  // Two choices of values with the same path are the same choice.
  lemma PathsDiffer(es: seq<Elem>, xs: seq<Option<Value>>, ys: seq<Option<Value>>)
    requires Plan(es).Some? && HasValues(es, xs) && HasValues(es, ys)
    requires forall i | 0 <= i < |es| && es[i].Hole? :: !Blends(es[i].v)
    requires Path(es, xs) == Path(es, ys)
    ensures xs == ys
  {
    PathCorrect(es, xs);
    PathCorrect(es, ys);
  }

  // ------------------------------------------------------------------ proofs: whole segments

  function HolesBefore(es: seq<Elem>, k: nat): nat
    requires k <= |es|
  {
    if k == 0 then 0 else (if es[0].Hole? then 1 else 0) + HolesBefore(es[1..], k - 1)
  }

  lemma SlashesAdd(a: string, b: string)
    ensures Slashes(a + b) == Slashes(a) + Slashes(b)
  {
    if |a| == 0 {
      assert a + b == b;
    } else {
      assert (a + b)[1..] == a[1..] + b;
      SlashesAdd(a[1..], b);
    }
  }

  lemma NoSlashes(a: string)
    requires '/' !in a
    ensures Slashes(a) == 0
  {
    if |a| > 0 { NoSlashes(a[1..]); }
  }

  // The path before and after the expansion of es[k].
  lemma PathAround(es: seq<Elem>, xs: seq<Option<Value>>, k: nat) returns (before: string, after: string)
    requires HasValues(es, xs) && k < |es| && es[k].Hole?
    requires forall j | 0 <= j < k && es[j].Hole? :: es[j].v.op.Simple?
    ensures HolesBefore(es, k) < |xs| && (var x := xs[HolesBefore(es, k)]; x.Some? ==> HasValue(es[k].v, x.value))
    ensures Path(es, xs) == before + Expansion(es[k].v, xs[HolesBefore(es, k)]) + after
    ensures Slashes(before) == SlashesBefore(es, k) && (k == 0 ==> before == "")
    ensures k > 0 && es[k - 1].Lit? && |es[k - 1].text| > 0 ==> |before| > 0 && before[|before| - 1] == es[k - 1].text[|es[k - 1].text| - 1]
    ensures k > 0 && es[0].Lit? && |es[0].text| > 0 ==> |before| > 0 && before[0] == es[0].text[0]
    ensures k + 1 == |es| ==> after == ""
    ensures k + 1 < |es| && es[k + 1].Lit? && |es[k + 1].text| > 0 ==> |after| > 0 && after[0] == es[k + 1].text[0]
  {
    if k == 0 {
      before := "";
      after := Path(es[1..], xs[1..]);
    } else {
      var head := if es[0].Lit? then es[0].text else Expansion(es[0].v, xs[0]);
      var tail := if es[0].Lit? then xs else xs[1..];
      assert es[1..][k - 1] == es[k];
      forall j | 0 <= j < k - 1 && es[1..][j].Hole? ensures es[1..][j].v.op.Simple? { assert es[1..][j] == es[j + 1]; }
      var b, a := PathAround(es[1..], tail, k - 1);
      before, after := head + b, a;
      SlashesAdd(head, b);
      if es[0].Hole? {
        if xs[0].Some? {
          assert TextAvoids(Simple, TextChars(es[0].v), '/');
          assert Avoids(es[0].v, '/');
          ExpandAvoids(es[0].v, xs[0].value, '/');
          assert head == head[0..];
        }
        NoSlashes(head);
      }
      if k == 1 { assert b == ""; assert head + b == head; }
    }
  }

  lemma SplitAfter(a: string, b: string)
    requires a == "" || a[|a| - 1] == '/'
    ensures Slashes(a) < |Split(a + b, '/')| && Split(a + b, '/')[Slashes(a)..] == Split(b, '/')
  {
    if |a| == 0 {
      assert a + b == b;
    } else {
      assert (a + b)[1..] == a[1..] + b;
      SplitAfter(a[1..], b);
      var rest := Split(a[1..] + b, '/');
      if a[0] == '/' {
        assert ([""] + rest)[1 + Slashes(a[1..])..] == rest[Slashes(a[1..])..];
      } else {
        LastSlash(a[1..]);
        var all := [[a[0]] + rest[0]] + rest[1..];
        assert all[Slashes(a)..] == rest[Slashes(a)..];
      }
    }
  }

  lemma LastSlash(a: string)
    requires |a| > 0 && a[|a| - 1] == '/'
    ensures Slashes(a) > 0
  {
    if |a| > 1 { LastSlash(a[1..]); }
  }

  // A variable that fills its segments is read by index, without an expression.
  lemma SegmentCorrect(es: seq<Elem>, xs: seq<Option<Value>>, k: nat)
    requires HasValues(es, xs) && FillsSegments(es, k)
    ensures HolesBefore(es, k) < |xs| && (var x := xs[HolesBefore(es, k)]; x.Some? ==> HasValue(es[k].v, x.value))
    ensures SegmentIndex(es, k) >= 0
    ensures SegmentAt(Path(es, xs), SegmentIndex(es, k), es[k].v.op.Reserved?) == Expansion(es[k].v, xs[HolesBefore(es, k)])
  {
    var before, after := PathAround(es, xs, k);
    var v, x := es[k].v, xs[HolesBefore(es, k)];
    var text := Expansion(v, x);
    var path := Path(es, xs);
    var a := before[1..];
    assert path[1..] == a + (text + after);
    assert before == "/" + a;
    assert a == "" || a[|a| - 1] == before[|before| - 1];
    SplitAfter(a, text + after);
    var segments, i := Split(path[1..], '/'), SegmentIndex(es, k);
    assert i == Slashes(a);
    if v.op.Reserved? {
      assert text + after == text;
      JoinSplit(text, '/');
    } else {
      if x.Some? {
        assert Avoids(v, '/');
        ExpandAvoids(v, x.value, '/');
        assert text == text[0..];
      }
      assert segments[i] == segments[i..][0];
      if after == "" {
        assert text + after == text;
        SplitFree(text, '/');
      } else {
        assert text + after == text + ['/'] + after[1..];
        SplitFirst(text, after[1..], '/');
      }
    }
  }

  // ------------------------------------------------------------------ query lists that are not exploded

  // Enc(Simple, _) writes only unreserved characters and escapes.
  lemma EncWithout(s: string, c: char)
    requires Bytes(s) && !Unreserved(c) && c != '%'
    ensures c !in Enc(Simple, s)
  {
    if |s| > 0 {
      EncWithout(s[1..], c);
      if !Passes(Simple, s[0]) {
        var a, b := HexDigit(s[0] as int / 16), HexDigit(s[0] as int % 16);
        assert a in "0123456789ABCDEF" && b in "0123456789ABCDEF";
      }
    }
  }

  lemma QueryDecIsDec(s: string)
    requires '+' !in s
    ensures QueryDec(s) == Dec(s)
  {
    if |s| > 0 {
      if s[0] != '%' { QueryDecIsDec(s[1..]); }
      else if Triplet(s) { assert forall c <- s[3..] :: c in s; QueryDecIsDec(s[3..]); }
    }
  }

  lemma QueryDecEnc(s: string)
    requires Bytes(s)
    ensures QueryDec(Enc(Simple, s)) == Spec.Some(s)
  {
    EncWithout(s, '+');
    QueryDecIsDec(Enc(Simple, s));
    DecEnc(Simple, s);
  }

  lemma CutBefore(a: string, b: string, sep: char)
    requires sep !in a
    ensures CutAt(a + [sep] + b, sep) == (a, b)
  {
    if |a| > 0 {
      assert a[0] in a;
      assert (a + [sep] + b)[0] == a[0] && (a + [sep] + b)[1..] == a[1..] + [sep] + b;
      CutBefore(a[1..], b, sep);
      assert [a[0]] + a[1..] == a;
    } else {
      assert a + [sep] + b == [sep] + b;
    }
  }

  lemma ItemsBack(xs: seq<string>)
    requires forall x <- xs :: Bytes(x)
    ensures QueryItems(seq(|xs|, i requires 0 <= i < |xs| => Enc(Simple, xs[i]))) == Spec.Some(xs)
  {
    if |xs| > 0 {
      var es := seq(|xs|, i requires 0 <= i < |xs| => Enc(Simple, xs[i]));
      assert xs[0] in xs;
      QueryDecEnc(xs[0]);
      assert forall x <- xs[1..] :: x in xs;
      ItemsBack(xs[1..]);
      assert es[1..] == seq(|xs[1..]|, i requires 0 <= i < |xs[1..]| => Enc(Simple, xs[1..][i]));
      assert es[0] == Enc(Simple, xs[0]);
      assert [xs[0]] + xs[1..] == xs;
    }
  }

  // A field of the query that belongs to another parameter: no & in it, and a key that unescapes
  // to another name.
  predicate OtherField(f: string, name: string) {
    '&' !in f && QueryDec(CutAt(f, '=').0).Some? && QueryDec(CutAt(f, '=').0).value != name
  }

  lemma OthersSkipped(fs: seq<string>, rest: seq<string>, name: string, found: Option<seq<string>>)
    requires forall f <- fs :: OtherField(f, name)
    ensures GoQueryList(fs + rest, name, found) == GoQueryList(rest, name, found)
  {
    if |fs| > 0 {
      assert (fs + rest)[0] == fs[0] && (fs + rest)[1..] == fs[1..] + rest;
      assert fs[0] in fs;
      assert forall f <- fs[1..] :: f in fs;
      OthersSkipped(fs[1..], rest, name, found);
    } else {
      assert fs + rest == rest;
    }
  }

  // tsgo.DecodeQueryList reads exactly the items a client writes, wherever the field is among the
  // fields of other parameters: a literal comma separates items, and a comma inside an item (or
  // any other character) stays in it. So different lists never read the same.
  lemma QueryListReadBack(before: seq<string>, name: string, xs: seq<string>, after: seq<string>)
    requires Bytes(name) && |xs| > 0 && forall x <- xs :: Bytes(x)
    requires forall f <- before + after :: OtherField(f, name)
    ensures GoReadQueryList(Join(before + [QueryListField(name, xs)] + after, '&'), name) == LItems(xs)
  {
    var es := seq(|xs|, i requires 0 <= i < |xs| => Enc(Simple, xs[i]));
    var value := Join(es, ',');
    var field := QueryListField(name, xs);
    var key := Enc(Simple, name);
    assert field == key + ['='] + value;
    EncWithout(name, '=');
    EncWithout(name, '&');
    forall i | 0 <= i < |es| ensures ',' !in es[i] && '&' !in es[i] { assert xs[i] in xs; EncWithout(xs[i], ','); EncWithout(xs[i], '&'); }
    JoinAvoids(es, ',', '&');
    assert '&' !in field;
    var fields := before + [field] + after;
    forall i | 0 <= i < |fields| ensures '&' !in fields[i] {
      if i < |before| { assert fields[i] in before + after; }
      else if i > |before| { assert fields[i] == after[i - |before| - 1]; assert fields[i] in before + after; }
    }
    SplitJoin(fields, '&');
    CutBefore(key, value, '=');
    QueryDecEnc(name);
    SplitJoin(es, ',');
    ItemsBack(xs);
    assert forall f <- before :: f in before + after;
    assert forall f <- after :: f in before + after;
    assert fields == before + ([field] + after);
    OthersSkipped(before, [field] + after, name, Spec.None);
    assert ([field] + after)[1..] == after;
    OthersSkipped(after, [], name, Spec.Some(xs));
    assert after + [] == after;
  }
}
