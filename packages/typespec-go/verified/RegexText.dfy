// The printer of Go regular expressions, and the proof that regexp/syntax reads the printed text
// back (RegexTextSpec.GoReads) as an expression that matches the same strings and compiles.
module RegexText {
  import Spec
  import opened RegexSpec
  import opened RegexTextSpec
  import Regex

  // ------------------------------------------------------------------ the printer

  function LowerHex(n: nat): char
    requires n < 16
  {
    if n < 10 then ('0' as int + n) as char else ('a' as int + n - 10) as char
  }

  function Hex(n: nat): string
    decreases n
  {
    if n < 16 then [LowerHex(n)] else Hex(n / 16) + [LowerHex(n % 16)]
  }

  function Digit(n: nat): char
    requires n < 10
  {
    ('0' as int + n) as char
  }

  function Decimal(n: nat): string
    decreases n
  {
    if n < 10 then [Digit(n)] else Decimal(n / 10) + [Digit(n % 10)]
  }

  function Rune(c: nat): string { "\\x{" + Hex(c) + "}" }

  predicate LiteralCode(c: nat) { c < 128 && Literal(c as char) }

  // An expression a count follows without a group.
  predicate Single(g: Go) { g.GChar? || g.GDigit? || g.GWord? || g.GClass? }

  // Go reads a count with a leading zero ({01}) as literal text: numbers are printed, not
  // source text.
  function PrintCount(min: nat, max: Spec.Option<nat>): string {
    if max.None? then (if min == 0 then "*" else if min == 1 then "+" else "{" + Decimal(min) + ",}")
    else if min == 0 && max.value == 1 then "?"
    else if min == max.value then "{" + Decimal(min) + "}"
    else "{" + Decimal(min) + "," + Decimal(max.value) + "}"
  }

  function ClassItems(rs: seq<Range>): string {
    if |rs| == 0 then ""
    else (if rs[0].lo == rs[0].hi then Rune(rs[0].lo) else Rune(rs[0].lo) + "-" + Rune(rs[0].hi)) + ClassItems(rs[1..])
  }

  function PrintItem(g: Go): string
    decreases g, 0
  {
    match g
    case GChar(c) => if LiteralCode(c) then [c as char] else Rune(c)
    case GDigit(n) => if n then "\\D" else "\\d"
    case GWord(n) => if n then "\\W" else "\\w"
    case GClass(rs, n) => "[" + (if n then "^" else "") + ClassItems(rs) + "]"
    case GStart => "^"
    case GEnd => "$"
    case GBoundary(n) => if n then "\\B" else "\\b"
    case GRepeat(x, min, max) => (if Single(x) then PrintItem(x) else "(?:" + Print(x) + ")") + PrintCount(min, max)
    case GSeq(rs) => "(?:" + Items(rs) + ")"
    case GAlt(rs) => "(?:" + Branches(rs) + ")"
  }

  function Items(rs: seq<Go>): string
    decreases rs, 1
  {
    if |rs| == 0 then "" else PrintItem(rs[0]) + Items(rs[1..])
  }

  function Branches(rs: seq<Go>): string
    decreases rs, 1
  {
    if |rs| == 0 then "" else if |rs| == 1 then PrintSeq(rs[0]) else PrintSeq(rs[0]) + "|" + Branches(rs[1..])
  }

  function PrintSeq(g: Go): string
    decreases g, 1
  {
    if g.GSeq? then Items(g.rs) else PrintItem(g)
  }

  // The text of an expression, in the syntax of Go's regexp package.
  function Print(g: Go): string
    decreases g, 2
  {
    if g.GAlt? then Branches(g.rs) else PrintSeq(g)
  }

  // ------------------------------------------------------------------ what Go reads

  // The expression regexp/syntax reads from the text of g: without concatenations and
  // alternations of one expression.
  function N(g: Go): Go
    decreases g, 0
  {
    match g
    case GSeq(rs) => Concat(Ns(rs))
    case GAlt(rs) => Alternate(Ns(rs))
    case GRepeat(x, min, max) => GRepeat(N(x), min, max)
    case _ => g
  }

  function Ns(rs: seq<Go>): (ns: seq<Go>)
    ensures |ns| == |rs| && forall i | 0 <= i < |rs| :: ns[i] == N(rs[i])
    decreases rs, 1
  {
    if |rs| == 0 then [] else [N(rs[0])] + Ns(rs[1..])
  }

  // Every count is one regexp/syntax reads.
  predicate CountsFit(g: Go) {
    match g
    case GSeq(rs) => forall i | 0 <= i < |rs| :: CountsFit(rs[i])
    case GAlt(rs) => forall i | 0 <= i < |rs| :: CountsFit(rs[i])
    case GRepeat(x, min, max) => min <= MaxRepeat && (max.Some? ==> min <= max.value <= MaxRepeat) && CountsFit(x)
    case _ => true
  }

  predicate Ok(g: Go) { GoSyntax(g) && CountsFit(g) }

  lemma FitsCounts(g: Go, n: nat)
    requires GoSyntax(g) && RepeatFits(g, n) && n <= MaxRepeat
    ensures CountsFit(g)
  {
    match g
    case GSeq(rs) => forall i | 0 <= i < |rs| ensures CountsFit(rs[i]) { FitsCounts(rs[i], n); }
    case GAlt(rs) => forall i | 0 <= i < |rs| ensures CountsFit(rs[i]) { FitsCounts(rs[i], n); }
    case GRepeat(x, min, max) =>
      var m := if max.Some? then max.value else min;
      FitsCounts(x, if m > 1 then n / m else n);
    case _ =>
  }

  // ------------------------------------------------------------------ numbers

  function Fold(acc: nat, h: string): nat
    requires forall i | 0 <= i < |h| :: HexValue(h[i]).Some?
    decreases |h|
  {
    if |h| == 0 then acc else Fold(acc * 16 + HexValue(h[0]).value, h[1..])
  }

  lemma HexDigits(n: nat)
    ensures |Hex(n)| > 0 && forall i | 0 <= i < |Hex(n)| :: HexValue(Hex(n)[i]).Some?
    decreases n
  {
    if n >= 16 { HexDigits(n / 16); }
  }

  lemma FoldAppend(acc: nat, a: string, b: string)
    requires forall i | 0 <= i < |a| :: HexValue(a[i]).Some?
    requires forall i | 0 <= i < |b| :: HexValue(b[i]).Some?
    ensures forall i | 0 <= i < |a + b| :: HexValue((a + b)[i]).Some?
    ensures Fold(acc, a + b) == Fold(Fold(acc, a), b)
    decreases |a|
  {
    if |a| > 0 {
      assert (a + b)[1..] == a[1..] + b;
      FoldAppend(acc * 16 + HexValue(a[0]).value, a[1..], b);
    } else {
      assert a + b == b;
    }
  }

  lemma FoldHex(n: nat)
    ensures forall i | 0 <= i < |Hex(n)| :: HexValue(Hex(n)[i]).Some?
    ensures Fold(0, Hex(n)) == n
    decreases n
  {
    HexDigits(n);
    if n >= 16 {
      FoldHex(n / 16);
      assert HexValue(LowerHex(n % 16)) == Spec.Some(n % 16);
      FoldAppend(0, Hex(n / 16), [LowerHex(n % 16)]);
    } else {
      assert HexValue(LowerHex(n)) == Spec.Some(n);
    }
  }

  lemma ReadHexDigits(h: string, t: string, acc: nat, digits: nat)
    requires forall i | 0 <= i < |h| :: HexValue(h[i]).Some?
    requires digits + |h| > 0 && Fold(acc, h) <= MaxCodePoint
    ensures ReadHex(h + "}" + t, acc, digits) == Spec.Some(Read(Fold(acc, h), t))
  {
    var s := h + "}" + t;
    if |h| == 0 {
      assert s == "}" + t && s[1..] == t;
    } else {
      assert s[0] == h[0] && s[1..] == h[1..] + "}" + t;
      ReadHexDigits(h[1..], t, acc * 16 + HexValue(h[0]).value, digits + 1);
    }
  }

  lemma ReadRuneOf(c: nat, t: string)
    requires c <= MaxCodePoint
    ensures ReadRune(Rune(c) + t) == Spec.Some(Read(c, t))
  {
    FoldHex(c);
    var s := Rune(c) + t;
    assert s[..3] == "\\x{" && s[3..] == Hex(c) + "}" + t;
    ReadHexDigits(Hex(c), t, 0, 0);
  }

  lemma DecimalDigits(n: nat)
    ensures |Decimal(n)| > 0 && forall i | 0 <= i < |Decimal(n)| :: DecDigit(Decimal(n)[i])
    ensures n > 0 ==> Decimal(n)[0] != '0'
    ensures |Decimal(n)| > 1 ==> n > 0
    decreases n
  {
    if n >= 10 { DecimalDigits(n / 10); }
  }

  lemma DecimalValue(n: nat)
    ensures DecValue(Decimal(n)) == n
    decreases n
  {
    if n >= 10 {
      DecimalValue(n / 10);
      var d := Decimal(n);
      assert d[..|d| - 1] == Decimal(n / 10);
    }
  }

  lemma CountDigits(ds: string, t: string)
    requires forall i | 0 <= i < |ds| :: DecDigit(ds[i])
    requires |t| == 0 || !DecDigit(t[0])
    ensures DigitCount(ds + t) == |ds|
  {
    if |ds| > 0 { assert (ds + t)[1..] == ds[1..] + t; CountDigits(ds[1..], t); } else { assert ds + t == t; }
  }

  lemma ReadDecimal(n: nat, t: string)
    requires |t| == 0 || !DecDigit(t[0])
    ensures ReadDec(Decimal(n) + t) == Spec.Some(Read(n, t))
  {
    DecimalDigits(n);
    DecimalValue(n);
    CountDigits(Decimal(n), t);
    var s := Decimal(n) + t;
    assert s[..|Decimal(n)|] == Decimal(n) && s[|Decimal(n)|..] == t;
  }

  lemma ReadCountOf(min: nat, max: Spec.Option<nat>, t: string)
    requires min <= MaxRepeat && (max.Some? ==> min <= max.value <= MaxRepeat)
    ensures |PrintCount(min, max)| > 0 && CountStart(PrintCount(min, max)[0])
    ensures ReadCount(PrintCount(min, max) + t) == Spec.Some(Read((min, max), t))
  {
    var p := PrintCount(min, max);
    var s := p + t;
    if p == "*" || p == "+" || p == "?" {
      assert s[1..] == t;
      return;
    }
    assert s[0] == '{';
    if max.None? {
      assert s[1..] == Decimal(min) + (",}" + t);
      ReadDecimal(min, ",}" + t);
      assert (",}" + t)[2..] == t;
    } else if min == max.value {
      assert s[1..] == Decimal(min) + ("}" + t);
      ReadDecimal(min, "}" + t);
      assert ("}" + t)[1..] == t;
    } else {
      var rest := "," + Decimal(max.value) + "}" + t;
      assert s[1..] == Decimal(min) + rest;
      ReadDecimal(min, rest);
      DecimalDigits(max.value);
      assert rest[1..] == Decimal(max.value) + ("}" + t);
      ReadDecimal(max.value, "}" + t);
      assert ("}" + t)[1..] == t;
    }
  }

  // ------------------------------------------------------------------ classes

  lemma ReadItems(rs: seq<Range>, t: string)
    requires forall i | 0 <= i < |rs| :: rs[i].lo <= rs[i].hi <= MaxCodePoint
    ensures ReadRanges(ClassItems(rs) + "]" + t) == Spec.Some(Read(rs, t))
  {
    var s := ClassItems(rs) + "]" + t;
    if |rs| == 0 {
      assert s == "]" + t && s[1..] == t;
    } else {
      var lo, hi := rs[0].lo, rs[0].hi;
      var more := ClassItems(rs[1..]) + "]" + t;
      ReadItems(rs[1..], t);
      if lo == hi {
        assert s == Rune(lo) + more;
        ReadRuneOf(lo, more);
        // The next item starts with a backslash, or the class ends: no range.
        if |rs| > 1 { assert more[0] == '\\'; } else { assert more[0] == ']'; }
      } else {
        assert s == Rune(lo) + ("-" + Rune(hi) + more);
        ReadRuneOf(lo, "-" + Rune(hi) + more);
        assert ("-" + Rune(hi) + more)[1..] == Rune(hi) + more;
        ReadRuneOf(hi, more);
      }
      assert rs == [Range(lo, hi)] + rs[1..];
    }
  }

  // ------------------------------------------------------------------ reading the printed text

  // The text of an item starts with what starts an atom.
  lemma ItemStart(g: Go)
    ensures |PrintItem(g)| > 0
    ensures var c := PrintItem(g)[0]; !CountStart(c) && c != '|' && c != ')'
    ensures Single(g) ==> Repeatable(PrintItem(g))
  {
    match g
    case GChar(c) => if !LiteralCode(c) { assert PrintItem(g)[0] == '\\' && PrintItem(g)[1] == 'x'; }
    case GRepeat(x, _, _) => if Single(x) { ItemStart(x); }
    case _ =>
  }

  lemma ItemsStart(rs: seq<Go>, t: string)
    requires |t| == 0 || t[0] == '|' || t[0] == ')'
    ensures var s := Items(rs) + t; |s| == 0 || (!CountStart(s[0]) && (|rs| > 0 ==> s[0] != '|' && s[0] != ')'))
  {
    if |rs| > 0 { ItemStart(rs[0]); }
  }

  // An atom other than a count, with any text after it.
  lemma {:isolate_assertions} AtomRead(g: Go, t: string)
    requires Ok(g) && !g.GRepeat?
    ensures ReadAtom(PrintItem(g) + t) == Spec.Some(Read(N(g), t))
    decreases g, 3
  {
    var s := PrintItem(g) + t;
    match g
    case GChar(c) =>
      if LiteralCode(c) {
        assert s[0] == c as char && s[1..] == t;
      } else {
        assert s[0] == '\\' && s[1] == 'x';
        assert s == Rune(c) + t;
        ReadRuneOf(c, t);
      }
    case GDigit(_) => assert s[2..] == t;
    case GWord(_) => assert s[2..] == t;
    case GBoundary(_) => assert s[2..] == t;
    case GStart => assert s[1..] == t;
    case GEnd => assert s[1..] == t;
    case GClass(rs, neg) =>
      assert s[0] == '[';
      if neg {
        assert s[1] == '^' && s[2..] == ClassItems(rs) + "]" + t;
      } else {
        if |rs| > 0 { assert s[1] == '\\'; }
        assert s[1..] == ClassItems(rs) + "]" + t;
      }
      ReadItems(rs, t);
    case GSeq(rs) =>
      assert s[..3] == "(?:" && s[3..] == Items(rs) + (")" + t);
      forall i | 0 <= i < |rs| ensures Ok(rs[i]) { assert rs[i] in rs; }
      ItemsRead(rs, ")" + t);
      assert ReadSeq(s[3..]) == Spec.Some(Read(Ns(rs), ")" + t));
      assert ReadBranches(s[3..]) == Spec.Some(Read([Concat(Ns(rs))], ")" + t));
      assert (")" + t)[1..] == t;
    case GAlt(rs) =>
      assert s[..3] == "(?:" && s[3..] == Branches(rs) + (")" + t);
      forall i | 0 <= i < |rs| ensures Ok(rs[i]) { assert rs[i] in rs; }
      BranchesRead(rs, ")" + t);
      assert (")" + t)[1..] == t;
  }

  // An item, before text that starts no count.
  lemma {:isolate_assertions} PieceRead(g: Go, t: string)
    requires Ok(g) && (|t| == 0 || !CountStart(t[0]))
    ensures ReadPiece(PrintItem(g) + t) == Spec.Some(Read(N(g), t))
    decreases g, 4
  {
    var s := PrintItem(g) + t;
    ItemStart(g);
    if !g.GRepeat? {
      AtomRead(g, t);
      return;
    }
    var x, min, max := g.r, g.min, g.max;
    var count := PrintCount(min, max);
    ReadCountOf(min, max, t);
    if Single(x) {
      ItemStart(x);
      assert s == PrintItem(x) + (count + t);
      AtomRead(x, count + t);
      assert Repeatable(s) by { assert s[..|PrintItem(x)|] == PrintItem(x); assert s[0] == PrintItem(x)[0]; if |PrintItem(x)| > 1 { assert s[1] == PrintItem(x)[1]; } }
      assert N(x) == x;
    } else {
      var inner := Print(x);
      assert s == "(?:" + inner + ")" + (count + t);
      assert s[..3] == "(?:" && s[3..] == inner + (")" + count + t);
      AltRead(x, ")" + count + t);
      assert (")" + count + t)[1..] == count + t;
      assert ReadAtom(s) == Spec.Some(Read(N(x), count + t));
    }
  }

  lemma ItemsRead(rs: seq<Go>, t: string)
    requires forall i | 0 <= i < |rs| :: Ok(rs[i])
    requires |t| == 0 || t[0] == '|' || t[0] == ')'
    ensures ReadSeq(Items(rs) + t) == Spec.Some(Read(Ns(rs), t))
    decreases rs, 4
  {
    if |rs| == 0 {
      assert Items(rs) + t == t;
    } else {
      var rest := Items(rs[1..]) + t;
      ItemsStart(rs[1..], t);
      ItemStart(rs[0]);
      assert Items(rs) + t == PrintItem(rs[0]) + rest;
      PieceRead(rs[0], rest);
      ItemsRead(rs[1..], t);
      assert Ns(rs) == [N(rs[0])] + Ns(rs[1..]);
    }
  }

  lemma SeqRead(g: Go, t: string)
    requires Ok(g) && (|t| == 0 || t[0] == '|' || t[0] == ')')
    ensures var r := ReadSeq(PrintSeq(g) + t); r.Some? && r.value.rest == t && Concat(r.value.value) == N(g)
    decreases g, 5
  {
    if g.GSeq? {
      forall i | 0 <= i < |g.rs| ensures Ok(g.rs[i]) { assert g.rs[i] in g.rs; }
      ItemsRead(g.rs, t);
    } else {
      ItemStart(g);
      PieceRead(g, t);
      assert ReadSeq(t) == Spec.Some(Read([], t));
      assert [N(g)] + [] == [N(g)];
    }
  }

  lemma BranchesRead(rs: seq<Go>, t: string)
    requires |rs| > 0 && forall i | 0 <= i < |rs| :: Ok(rs[i])
    requires |t| == 0 || t[0] == ')'
    ensures ReadBranches(Branches(rs) + t) == Spec.Some(Read(Ns(rs), t))
    decreases rs, 6
  {
    if |rs| == 1 {
      SeqRead(rs[0], t);
      assert Ns(rs) == [N(rs[0])];
    } else {
      var rest := "|" + Branches(rs[1..]) + t;
      assert Branches(rs) + t == PrintSeq(rs[0]) + rest;
      SeqRead(rs[0], rest);
      assert rest[1..] == Branches(rs[1..]) + t;
      BranchesRead(rs[1..], t);
      assert Ns(rs) == [N(rs[0])] + Ns(rs[1..]);
    }
  }

  lemma AltRead(g: Go, t: string)
    requires Ok(g) && (|t| == 0 || t[0] == ')')
    ensures ReadAlt(Print(g) + t) == Spec.Some(Read(N(g), t))
    decreases g, 7
  {
    if g.GAlt? {
      forall i | 0 <= i < |g.rs| ensures Ok(g.rs[i]) { assert g.rs[i] in g.rs; }
      BranchesRead(g.rs, t);
    } else {
      SeqRead(g, t);
    }
  }

  // ------------------------------------------------------------------ the same expression

  // a and b match the same spans of every text.
  ghost predicate Equiv(a: Go, b: Go) {
    forall s: Text, i: nat, j: nat | i <= j <= |s| :: GoMatch(a, s, i, j) == GoMatch(b, s, i, j)
  }

  lemma SeqCong(xs: seq<Go>, ys: seq<Go>, s: Text, i: nat, j: nat)
    requires |xs| == |ys| && i <= |s| && j <= |s| && forall a | 0 <= a < |xs| :: Equiv(xs[a], ys[a])
    ensures GoSeq(xs, s, i, j) == GoSeq(ys, s, i, j)
    decreases |xs|
  {
    if |xs| > 0 {
      assert Equiv(xs[0], ys[0]);
      forall k | i <= k <= |s| ensures GoSeq(xs[1..], s, k, j) == GoSeq(ys[1..], s, k, j) {
        SeqCong(xs[1..], ys[1..], s, k, j);
      }
    }
  }

  lemma PowerCong(x: Go, y: Go, n: nat, s: Text, i: nat, j: nat)
    requires Equiv(x, y) && i <= |s| && j <= |s|
    ensures GoPower(x, n, s, i, j) == GoPower(y, n, s, i, j)
    decreases n
  {
    if n > 0 {
      var m := n - 1;
      forall k | i <= k <= |s| ensures GoPower(x, m, s, k, j) == GoPower(y, m, s, k, j) { PowerCong(x, y, m, s, k, j); }
    }
  }

  lemma RepeatCong(x: Go, y: Go, min: nat, max: Spec.Option<nat>, s: Text, i: nat, j: nat)
    requires Equiv(x, y) && i <= j <= |s|
    ensures GoMatch(GRepeat(x, min, max), s, i, j) == GoMatch(GRepeat(y, min, max), s, i, j)
  {
    if GoMatch(GRepeat(x, min, max), s, i, j) {
      assert GoRepeat(x, min, max, s, i, j);
      var n: nat :| min <= n && (max.Some? ==> n <= max.value) && GoPower(x, n, s, i, j);
      PowerCong(x, y, n, s, i, j);
      assert GoRepeat(y, min, max, s, i, j);
    }
    if GoMatch(GRepeat(y, min, max), s, i, j) {
      assert GoRepeat(y, min, max, s, i, j);
      var n: nat :| min <= n && (max.Some? ==> n <= max.value) && GoPower(y, n, s, i, j);
      PowerCong(x, y, n, s, i, j);
      assert GoRepeat(x, min, max, s, i, j);
    }
  }

  lemma OneSeq(x: Go, s: Text, i: nat, j: nat)
    requires i <= j <= |s|
    ensures GoMatch(GSeq([x]), s, i, j) == GoMatch(x, s, i, j)
  {
    var xs := [x];
    assert GoMatch(GSeq(xs), s, i, j) == GoSeq(xs, s, i, j);
    assert xs[0] == x && xs[1..] == [];
    assert forall k | 0 <= k <= |s| :: GoSeq(xs[1..], s, k, j) == (k == j);
    if GoMatch(x, s, i, j) { assert GoMatch(xs[0], s, i, j) && GoSeq(xs[1..], s, j, j); }
  }

  lemma OneAlt(x: Go, s: Text, i: nat, j: nat)
    requires i <= j <= |s|
    ensures GoMatch(GAlt([x]), s, i, j) == GoMatch(x, s, i, j)
  {
    var xs := [x];
    assert xs[0] == x;
    if GoMatch(x, s, i, j) { assert GoMatch(xs[0], s, i, j); }
  }

  lemma {:isolate_assertions} NSame(g: Go)
    ensures Equiv(N(g), g)
  {
    match g
    case GSeq(rs) =>
      forall a | 0 <= a < |rs| ensures Equiv(Ns(rs)[a], rs[a]) { NSame(rs[a]); }
      forall s: Text, i: nat, j: nat | i <= j <= |s| ensures GoMatch(N(g), s, i, j) == GoMatch(g, s, i, j) {
        if |rs| == 1 { OneSeq(rs[0], s, i, j); assert rs == [rs[0]] && N(g) == N(rs[0]) && Equiv(N(rs[0]), rs[0]); } else { SeqCong(Ns(rs), rs, s, i, j); }
      }
    case GAlt(rs) =>
      forall a | 0 <= a < |rs| ensures Equiv(Ns(rs)[a], rs[a]) { NSame(rs[a]); }
      forall s: Text, i: nat, j: nat | i <= j <= |s| ensures GoMatch(N(g), s, i, j) == GoMatch(g, s, i, j) {
        if |rs| == 1 { OneAlt(rs[0], s, i, j); assert rs == [rs[0]] && N(g) == N(rs[0]) && Equiv(N(rs[0]), rs[0]); }
        else {
          assert N(g) == GAlt(Ns(rs));
          if GoMatch(g, s, i, j) { var a :| 0 <= a < |rs| && GoMatch(rs[a], s, i, j); assert GoMatch(Ns(rs)[a], s, i, j); }
          if GoMatch(N(g), s, i, j) { var a :| 0 <= a < |rs| && GoMatch(Ns(rs)[a], s, i, j); assert GoMatch(rs[a], s, i, j); }
        }
      }
    case GRepeat(x, min, max) =>
      NSame(x);
      forall s: Text, i: nat, j: nat | i <= j <= |s| ensures GoMatch(N(g), s, i, j) == GoMatch(g, s, i, j) {
        assert N(g) == GRepeat(N(x), min, max);
        RepeatCong(N(x), x, min, max, s, i, j);
      }
    case _ =>
  }

  // ------------------------------------------------------------------ what Go compiles

  lemma HeightMono(g: Go, h: nat)
    requires HeightFits(g, h)
    ensures HeightFits(g, h + 1)
  {
    match g
    case GSeq(rs) => forall i | 0 <= i < |rs| ensures HeightFits(rs[i], h) { HeightMono(rs[i], h - 1); }
    case GAlt(rs) => forall i | 0 <= i < |rs| ensures HeightFits(rs[i], h) { HeightMono(rs[i], h - 1); }
    case GRepeat(x, _, _) => HeightMono(x, h - 1);
    case _ =>
  }

  lemma MulLe(a: nat, b: nat, c: nat)
    requires b <= c
    ensures a * b <= a * c
  {}

  lemma SizesLe(rs: seq<Go>)
    requires forall i | 0 <= i < |rs| :: Size(N(rs[i])) <= Size(rs[i])
    ensures SizeAll(Ns(rs)) <= SizeAll(rs)
  {
    if |rs| > 0 {
      SizesLe(rs[1..]);
      assert Ns(rs)[1..] == Ns(rs[1..]);
    }
  }

  lemma NCompiles(g: Go, n: nat, h: nat)
    ensures GoSyntax(g) ==> GoSyntax(N(g))
    ensures RepeatFits(g, n) ==> RepeatFits(N(g), n)
    ensures HeightFits(g, h) ==> HeightFits(N(g), h)
    ensures Size(N(g)) <= Size(g)
  {
    match g
    case GSeq(rs) =>
      forall i | 0 <= i < |rs| ensures (GoSyntax(rs[i]) ==> GoSyntax(N(rs[i]))) && (RepeatFits(rs[i], n) ==> RepeatFits(N(rs[i]), n))
                                       && (h > 0 && HeightFits(rs[i], h - 1) ==> HeightFits(N(rs[i]), h - 1)) && Size(N(rs[i])) <= Size(rs[i]) {
        NCompiles(rs[i], n, if h > 0 then h - 1 else 0);
      }
      SizesLe(rs);
      if |rs| == 1 {
        assert SizeAll(rs) == Size(rs[0]);
        if HeightFits(g, h) { HeightMono(N(rs[0]), h - 1); }
      }
    case GAlt(rs) =>
      forall i | 0 <= i < |rs| ensures (GoSyntax(rs[i]) ==> GoSyntax(N(rs[i]))) && (RepeatFits(rs[i], n) ==> RepeatFits(N(rs[i]), n))
                                       && (h > 0 && HeightFits(rs[i], h - 1) ==> HeightFits(N(rs[i]), h - 1)) && Size(N(rs[i])) <= Size(rs[i]) {
        NCompiles(rs[i], n, if h > 0 then h - 1 else 0);
      }
      SizesLe(rs);
      if |rs| == 1 {
        assert SizeAll(rs) == Size(rs[0]);
        if HeightFits(g, h) { HeightMono(N(rs[0]), h - 1); }
      }
    case GRepeat(x, min, max) =>
      var m := if max.Some? then max.value else min;
      NCompiles(x, if m > 1 then n / m else n, if h > 0 then h - 1 else 0);
      if max.Some? { MulLe(max.value, Size(N(x)), Size(x)); } else { MulLe(min, Size(N(x)), Size(x)); }
    case _ =>
  }

  // ------------------------------------------------------------------ theorems

  // regexp/syntax reads the text of an expression that compiles as an expression that compiles
  // too and matches the same strings.
  lemma PrintCorrect(g: Go)
    requires GoCompiles(g)
    ensures GoReads(Print(g)) == Spec.Some(N(g))
    ensures GoCompiles(N(g)) && Equiv(N(g), g)
  {
    FitsCounts(g, MaxRepeat);
    AltRead(g, "");
    assert Print(g) + "" == Print(g);
    NCompiles(g, MaxRepeat, MaxHeight);
    NSame(g);
  }

  // The printed translation of a pattern: regexp.MustCompile accepts it, and it matches exactly
  // the strings the pattern matches.
  lemma TranslatedText(r: Ecma, s: Text)
    requires Regex.Translate(r).Ok?
    ensures var g := GoReads(Print(Regex.Translate(r).re));
            g.Some? && GoCompiles(g.value) && (GoTest(g.value, s) <==> EcmaTest(r, s))
  {
    var re := Regex.Translate(r).re;
    Regex.TranslateCompiles(r);
    PrintCorrect(re);
    Regex.TranslateCorrect(r, s);
    forall i: nat | i <= |s| ensures GoMatchAt(N(re), s, i) == GoMatchAt(re, s, i) {
      if GoMatchAt(re, s, i) { var j :| i <= j <= |s| && GoMatch(re, s, i, j); assert GoMatch(N(re), s, i, j); }
      if GoMatchAt(N(re), s, i) { var j :| i <= j <= |s| && GoMatch(N(re), s, i, j); assert GoMatch(re, s, i, j); }
    }
    if GoTest(re, s) { var i :| 0 <= i <= |s| && GoMatchAt(re, s, i); assert GoMatchAt(N(re), s, i); }
    if GoTest(N(re), s) { var i :| 0 <= i <= |s| && GoMatchAt(N(re), s, i); assert GoMatchAt(re, s, i); }
  }
}
