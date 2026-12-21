// Proofs about the readers and writers of headers, cookies and form bodies: what Go writes reads
// back as itself, the reader of a header list means what RFC 9110 says however proxies split or
// combine its lines, and a value is refused only when nothing could carry it.
module Params {
  import opened Spec
  import opened ParamSpec

  // ------------------------------------------------------------------ splitting and joining

  lemma SplitAppend(a: string, b: string, sep: char)
    ensures Split(a + [sep] + b, sep) == Split(a, sep) + Split(b, sep)
  {
    if |a| > 0 {
      assert (a + [sep] + b)[1..] == a[1..] + [sep] + b;
      SplitAppend(a[1..], b, sep);
    } else {
      assert a + [sep] + b == [sep] + b;
    }
  }

  lemma SplitNoSep(s: string, sep: char)
    requires sep !in s
    ensures Split(s, sep) == [s]
  {
    if |s| > 0 { SplitNoSep(s[1..], sep); assert [s[0]] + s[1..] == s; }
  }

  lemma SplitJoin(xs: seq<string>, sep: char)
    requires |xs| > 0 && forall x <- xs :: sep !in x
    ensures Split(Join(xs, [sep]), sep) == xs
  {
    if |xs| == 1 {
      SplitNoSep(xs[0], sep);
    } else {
      SplitJoin(xs[1..], sep);
      SplitAppend(xs[0], Join(xs[1..], [sep]), sep);
      SplitNoSep(xs[0], sep);
      assert [xs[0]] + xs[1..] == xs;
    }
  }

  // Every piece is between separators: it has none, and its characters are the text's.
  lemma SplitPieces(s: string, sep: char)
    ensures forall p <- Split(s, sep) :: sep !in p && forall c <- p :: c in s
  {
    if |s| > 0 { SplitPieces(s[1..], sep); }
  }

  lemma SplitPrefix(c: char, s: string, sep: char)
    requires c != sep
    ensures Split([c] + s, sep) == [[c] + Split(s, sep)[0]] + Split(s, sep)[1..]
  {
    assert ([c] + s)[1..] == s;
  }

  lemma SplitSuffix(s: string, c: char, sep: char)
    requires c != sep
    ensures var p := Split(s, sep); Split(s + [c], sep) == p[..|p| - 1] + [p[|p| - 1] + [c]]
  {
    if |s| > 0 {
      var t := s[1..];
      assert (s + [c])[1..] == t + [c] && (s + [c])[0] == s[0];
      SplitSuffix(t, c, sep);
      var p' := Split(t, sep);
      var n := |p'|;
      var r' := Split(t + [c], sep);
      assert r' == p'[..n - 1] + [p'[n - 1] + [c]];
      if s[0] == sep {
        assert Split(s, sep) == [""] + p';
        assert Split(s + [c], sep) == [""] + r';
      } else {
        assert Split(s, sep) == [[s[0]] + p'[0]] + p'[1..];
        assert Split(s + [c], sep) == [[s[0]] + r'[0]] + r'[1..];
        if n == 1 {
          assert r' == [p'[0] + [c]] && r'[1..] == [] && p'[1..] == [];
          assert [s[0]] + (p'[0] + [c]) == ([s[0]] + p'[0]) + [c];
          var p := Split(s, sep);
          assert p == [[s[0]] + p'[0]] && |p| == 1 && p[..0] == [];
        } else {
          assert r'[0] == p'[0];
          assert r'[1..] == p'[1..n - 1] + [p'[n - 1] + [c]];
        }
      }
    } else {
      assert s + [c] == [c];
      assert [c][0] == c && [c][1..] == [];
      assert Split([], sep) == [""];
      assert Split([c], sep) == [[c] + ""] + [""][1..];
      assert [c] + "" == [c];
    }
  }

  // ------------------------------------------------------------------ trimming

  lemma TrimLeftShape(s: string)
    ensures var t := TrimLeft(s); (|t| == 0 || !Ows(t[0])) && |t| <= |s| && t == s[|s| - |t|..] && (forall c <- t :: c in s)
  {
    if |s| > 0 && Ows(s[0]) { TrimLeftShape(s[1..]); assert s[1..][|s[1..]| - |TrimLeft(s)|..] == s[|s| - |TrimLeft(s)|..]; }
  }

  lemma TrimRightShape(s: string)
    ensures var t := TrimRight(s); (|t| == 0 || !Ows(t[|t| - 1])) && (forall c <- t :: c in s) && |t| <= |s| && t == s[..|t|]
  {
    if |s| > 0 && Ows(s[|s| - 1]) { TrimRightShape(s[..|s| - 1]); }
  }

  lemma TrimLeftClean(s: string)
    requires |s| == 0 || !Ows(s[0])
    ensures TrimLeft(s) == s
  {}

  lemma TrimRightClean(s: string)
    requires |s| == 0 || !Ows(s[|s| - 1])
    ensures TrimRight(s) == s
  {}

  // A trimmed text has no space or tab at either end, and its characters are the text's.
  lemma TrimShape(s: string)
    ensures var t := Trim(s); (|t| == 0 || (!Ows(t[0]) && !Ows(t[|t| - 1]))) && forall c <- t :: c in s
  {
    var l := TrimLeft(s);
    TrimLeftShape(s);
    TrimRightShape(l);
    var t := TrimRight(l);
    if |t| > 0 { assert t[0] == l[0]; }
  }

  lemma TrimTwice(s: string)
    ensures Trim(Trim(s)) == Trim(s)
  {
    var t := Trim(s);
    TrimShape(s);
    TrimLeftClean(t);
    TrimRightClean(t);
  }

  lemma TrimClean(s: string)
    requires |s| == 0 || (!Ows(s[0]) && !Ows(s[|s| - 1]))
    ensures Trim(s) == s
  {
    TrimLeftClean(s);
    TrimRightClean(s);
  }

  lemma TrimLeftSpace(c: char, s: string)
    requires Ows(c)
    ensures Trim([c] + s) == Trim(s)
  {
    assert ([c] + s)[1..] == s;
  }

  lemma TrimRightSpace(s: string, c: char)
    requires Ows(c)
    ensures Trim(s + [c]) == Trim(s)
  {
    if |s| > 0 && Ows(s[0]) {
      assert (s + [c])[1..] == s[1..] + [c];
      TrimRightSpace(s[1..], c);
    } else if |s| == 0 {
      assert [] + [c] == [c] && [c][1..] == [];
      assert TrimLeft([c]) == TrimLeft([]);
    } else {
      assert TrimLeft(s + [c]) == s + [c];
      assert (s + [c])[..|s + [c]| - 1] == s;
    }
  }

  // ------------------------------------------------------------------ elements

  lemma TrimsAppend(a: seq<string>, b: seq<string>)
    ensures Trims(a + b) == Trims(a) + Trims(b)
  {}

  lemma NonEmptyAppend(a: seq<string>, b: seq<string>)
    ensures NonEmpty(a + b) == NonEmpty(a) + NonEmpty(b)
  {
    if |a| > 0 { assert (a + b)[1..] == a[1..] + b; NonEmptyAppend(a[1..], b); assert (a + b)[0] == a[0]; } else { assert a + b == b; }
  }

  lemma ElementsAppend(a: string, b: string)
    ensures Elements(a + [','] + b) == Elements(a) + Elements(b)
  {
    SplitAppend(a, b, ',');
    TrimsAppend(Split(a, ','), Split(b, ','));
    NonEmptyAppend(Trims(Split(a, ',')), Trims(Split(b, ',')));
  }

  // Whitespace after a comma belongs to no element.
  lemma ElementsSpace(c: char, s: string)
    requires Ows(c)
    ensures Elements([c] + s) == Elements(s)
  {
    SplitPrefix(c, s, ',');
    var p := Split(s, ',');
    TrimLeftSpace(c, p[0]);
    assert Trims(Split([c] + s, ',')) == Trims(p);
  }

  // Whitespace at the ends of a line belongs to no element: net/http's trimming changes nothing.
  lemma ElementsTrim(s: string)
    ensures Elements(Trim(s)) == Elements(s)
  {
    ElementsTrimLeft(s);
    ElementsTrimRight(TrimLeft(s));
  }

  lemma ElementsTrimLeft(s: string)
    ensures Elements(TrimLeft(s)) == Elements(s)
  {
    if |s| > 0 && Ows(s[0]) {
      ElementsTrimLeft(s[1..]);
      assert s == [s[0]] + s[1..];
      ElementsSpace(s[0], s[1..]);
    }
  }

  lemma ElementsTrimRight(s: string)
    ensures Elements(TrimRight(s)) == Elements(s)
  {
    if |s| > 0 && Ows(s[|s| - 1]) {
      var r := s[..|s| - 1];
      ElementsTrimRight(r);
      assert s == r + [s[|s| - 1]];
      SplitSuffix(r, s[|s| - 1], ',');
      var p := Split(r, ',');
      TrimRightSpace(p[|p| - 1], s[|s| - 1]);
      assert Trims(Split(s, ',')) == Trims(p);
    }
  }

  // ------------------------------------------------------------------ the theorems: headers

  // The reader means what RFC 9110 says: the elements of the lines combined with ", ". So it
  // reads the same however proxies split or combine the lines, and net/http's trimming of each
  // line changes nothing.
  lemma ListCorrect(lines: seq<string>)
    ensures GoReadArray(lines) == ListMeaning(lines)
    ensures GoReadArray(seq(|lines|, i requires 0 <= i < |lines| => Received(lines[i]))) == ListMeaning(lines)
  {
    Combined(lines);
    ReceivedLines(lines);
  }

  lemma Combined(lines: seq<string>)
    ensures GoReadArray(lines) == ListMeaning(lines)
  {
    if |lines| > 0 { assert GoPieces(lines[0]) == Elements(lines[0]); }
    if |lines| > 1 {
      Combined(lines[1..]);
      var rest := Combine(lines[1..]);
      assert Combine(lines) == lines[0] + [','] + ([' '] + rest);
      ElementsAppend(lines[0], [' '] + rest);
      ElementsSpace(' ', rest);
    }
  }

  lemma ReceivedLines(lines: seq<string>)
    ensures GoReadArray(seq(|lines|, i requires 0 <= i < |lines| => Received(lines[i]))) == GoReadArray(lines)
  {
    if |lines| > 0 {
      var r := seq(|lines|, i requires 0 <= i < |lines| => Received(lines[i]));
      ElementsTrim(lines[0]);
      assert GoPieces(lines[0]) == Elements(lines[0]) && GoPieces(r[0]) == Elements(r[0]);
      ReceivedLines(lines[1..]);
      assert r[1..] == seq(|lines[1..]|, i requires 0 <= i < |lines[1..]| => Received(lines[1..][i]));
    }
  }

  // Proxies may combine the lines: the reader gives the same items.
  lemma CombineInvariant(lines: seq<string>)
    ensures GoReadArray([Combine(lines)]) == GoReadArray(lines)
  {
    Combined(lines);
    Combined([Combine(lines)]);
  }

  // What Go writes in an array header reads back as the same items.
  lemma ArrayReadBack(xs: seq<string>)
    requires GoSendArray(xs).Some?
    ensures GoReadArray([Received(GoSendArray(xs).value)]) == xs
  {
    var t := GoSendArray(xs).value;
    if |xs| == 0 { return; }
    JoinEnds(xs);
    TrimClean(t);
    SplitJoin(xs, ',');
    forall i | 0 <= i < |xs| ensures Trim(xs[i]) == xs[i] { assert xs[i] in xs; }
    assert Trims(xs) == xs;
    AllNonEmpty(xs);
    assert GoPieces(t) == Elements(t);
    assert Elements(t) + GoReadArray([]) == xs;
  }

  lemma AllNonEmpty(xs: seq<string>)
    requires forall x <- xs :: x != ""
    ensures NonEmpty(xs) == xs
  {
    if |xs| > 0 { assert forall x <- xs[1..] :: x in xs; AllNonEmpty(xs[1..]); assert xs[0] in xs; assert [xs[0]] + xs[1..] == xs; }
  }

  // The ends of the joined items are the ends of the first and last items.
  lemma JoinEnds(xs: seq<string>)
    requires |xs| > 0 && forall x <- xs :: Carried(x)
    ensures var t := Join(xs, ","); |t| > 0 && !Ows(t[0]) && !Ows(t[|t| - 1])
  {
    assert xs[0] in xs;
    var x := xs[0];
    TrimShape(x);
    assert Trim(x) == x;
    if |xs| > 1 {
      JoinEnds(xs[1..]);
    }
  }

  // An item is refused only when no header could carry it: every element of a field value is
  // a nonempty field value without a comma or whitespace at its ends.
  lemma ArrayRefusal(xs: seq<string>, lines: seq<string>)
    requires GoSendArray(xs).None? && forall l <- lines :: FieldValue(l)
    ensures ListMeaning(lines) != xs
  {
    CombineFieldValue(lines);
    ElementsCarried(Combine(lines));
  }

  lemma CombineFieldValue(lines: seq<string>)
    requires forall l <- lines :: FieldValue(l)
    ensures FieldValue(Combine(lines))
  {
    if |lines| > 1 { CombineFieldValue(lines[1..]); assert lines[0] in lines; }
  }

  lemma ElementsCarried(v: string)
    requires FieldValue(v)
    ensures forall e <- Elements(v) :: Carried(e)
  {
    var ps := Split(v, ',');
    SplitPieces(v, ',');
    forall i | 0 <= i < |ps| ensures ',' !in Trim(ps[i]) && FieldValue(Trim(ps[i])) && Trim(Trim(ps[i])) == Trim(ps[i]) {
      assert ps[i] in ps;
      TrimShape(ps[i]);
      TrimTwice(ps[i]);
    }
    NonEmptyCarried(Trims(ps));
  }

  lemma NonEmptyCarried(xs: seq<string>)
    requires forall x <- xs :: ',' !in x && FieldValue(x) && Trim(x) == x
    ensures forall e <- NonEmpty(xs) :: Carried(e)
  {
    if |xs| > 0 { NonEmptyCarried(xs[1..]); assert xs[0] in xs; }
  }

  // What Go writes in a single-valued header reads back as itself.
  lemma ValueReadBack(s: string)
    requires GoSendValue(s).Some?
    ensures GoReadValue([Received(GoSendValue(s).value)]) == Value(s)
  {}

  // A value is refused only when no field line is received as it.
  lemma ValueRefusal(s: string, line: string)
    requires GoSendValue(s).None? && FieldValue(line)
    ensures Received(line) != s
  {
    TrimShape(line);
    TrimTwice(line);
  }

  // ------------------------------------------------------------------ cookies

  // An array a client sends in a cookie reads back as the same items.
  lemma CookieReadBack(xs: seq<string>)
    requires |xs| > 0 && forall x <- xs, c <- x :: CookieOctet(c)
    ensures GoReadCookieArray(CookieArray(xs)) == xs
  {
    forall x <- xs ensures ',' !in x { if ',' in x { var c :| c in x && c == ','; } }
    SplitJoin(xs, ',');
  }

  // No cookie reads as an empty array, which the form style does not send.
  lemma CookieNeverEmpty(value: string)
    ensures |GoReadCookieArray(value)| > 0
  {}

  // ------------------------------------------------------------------ form bodies

  function Names(fs: seq<Field>): set<string> { set f <- fs :: f.name }

  lemma ValuesAppend(a: Pairs, b: Pairs, name: string)
    ensures ValuesOf(a + b, name) == ValuesOf(a, name) + ValuesOf(b, name)
  {
    if |a| > 0 { assert (a + b)[1..] == a[1..] + b; ValuesAppend(a[1..], b, name); assert (a + b)[0] == a[0]; } else { assert a + b == b; }
  }

  lemma ValuesPair(n: string, ss: seq<string>, name: string)
    ensures ValuesOf(Pair(n, ss), name) == if n == name then ss else []
  {
    if |ss| > 0 {
      assert Pair(n, ss)[1..] == Pair(n, ss[1..]);
      ValuesPair(n, ss[1..], name);
      assert [ss[0]] + ss[1..] == ss;
    }
  }

  lemma ValuesOfWrite(fs: seq<Field>, vs: seq<FieldVal>, name: string)
    requires |fs| == |vs| && GoWrite(fs, vs).Some? && name !in Names(fs)
    ensures ValuesOf(GoWrite(fs, vs).value, name) == []
  {
    if |fs| > 0 {
      assert fs[0] in fs;
      assert Names(fs[1..]) <= Names(fs);
      ValuesOfWrite(fs[1..], vs[1..], name);
      FieldPairs(fs[0], vs[0], name);
      ValuesAppend(GoWriteField(fs[0], vs[0]).value, GoWrite(fs[1..], vs[1..]).value, name);
    }
  }

  lemma FieldPairs(f: Field, v: FieldVal, name: string)
    requires GoWriteField(f, v).Some?
    ensures ValuesOf(GoWriteField(f, v).value, name) ==
            if f.name != name then [] else match v case FAbsent => [] case FOne(s) => [s] case FMany(xs) => xs
  {
    if v.FMany? { ValuesPair(f.name, v.xs, name); }
  }

  // Every value Go writes in a form body reads back as itself (names distinct: the generated
  // writer refuses an additional property named like a field).
  lemma FormRoundTrip(fs: seq<Field>, vs: seq<FieldVal>, i: nat)
    requires |fs| == |vs| && i < |fs| && GoWrite(fs, vs).Some?
    requires forall a, b | 0 <= a < b < |fs| :: fs[a].name != fs[b].name
    ensures GoReadField(fs[i], GoWrite(fs, vs).value) == Value(vs[i])
  {
    var ps := GoWrite(fs, vs).value;
    var a, b := GoWriteField(fs[0], vs[0]).value, GoWrite(fs[1..], vs[1..]).value;
    ValuesAppend(a, b, fs[i].name);
    FieldPairs(fs[0], vs[0], fs[i].name);
    if i == 0 {
      assert fs[0].name !in Names(fs[1..]) by {
        if fs[0].name in Names(fs[1..]) { var f :| f in fs[1..] && f.name == fs[0].name; var k :| 0 <= k < |fs[1..]| && fs[1..][k] == f; assert fs[k + 1] == f; }
      }
      ValuesOfWrite(fs[1..], vs[1..], fs[0].name);
      var ss := ValuesOf(ps, fs[0].name);
      assert ps == a + b;
      match vs[0]
      case FAbsent => assert ss == [];
      case FOne(x) => assert ss == [x];
      case FMany(xs) => assert ss == xs + [] == xs;
    } else {
      assert forall x, y | 0 <= x < y < |fs[1..]| :: fs[1..][x].name != fs[1..][y].name by {
        forall x, y | 0 <= x < y < |fs[1..]| ensures fs[1..][x].name != fs[1..][y].name { assert fs[1..][x] == fs[x + 1] && fs[1..][y] == fs[y + 1]; }
      }
      FormRoundTrip(fs[1..], vs[1..], i - 1);
      assert fs[1..][i - 1] == fs[i] && vs[1..][i - 1] == vs[i];
      assert fs[0].name != fs[i].name;
      assert ValuesOf(a, fs[i].name) == [];
      assert ValuesOf(ps, fs[i].name) == ValuesOf(b, fs[i].name);
    }
  }

  // Nothing in a body is ignored: a field reads as a value only when the value writes exactly
  // the pairs of its name (a single value given twice is refused).
  lemma FormNothingIgnored(f: Field, ps: Pairs, v: FieldVal)
    requires GoReadField(f, ps) == Value(v)
    ensures GoWriteField(f, v).Some? && GoWriteField(f, v).value == Pair(f.name, ValuesOf(ps, f.name))
  {
    var ss := ValuesOf(ps, f.name);
    if v.FOne? { assert ss == [v.s]; }
  }

  // An empty array is refused only because no body reads as one.
  lemma FormNeverEmpty(f: Field, ps: Pairs)
    ensures GoReadField(f, ps) != Value(FMany([]))
  {}
}
