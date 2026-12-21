// How Go's regexp package reads the text of a pattern: a model of the part of regexp/syntax
// (flags Perl, as regexp.Compile uses) that the emitter prints.
//
// Trusted: a model of Go's parser, compared with it by test/regex-text.test.ts. It reads less
// than Go does: Spec.None is "outside the model", also for text that Go accepts. Where it reads a
// text, regexp.Compile reads the same expression: it matches as RegexSpec.GoMatch says, and
// compiles when the expression satisfies RegexSpec.GoCompiles.
module RegexTextSpec {
  import Spec
  import opened RegexSpec

  datatype Read<T> = Read(value: T, rest: string)

  // Characters that stand for themselves.
  predicate Literal(c: char) { 'a' <= c <= 'z' || 'A' <= c <= 'Z' || '0' <= c <= '9' || c == ' ' || c == '_' }

  function HexValue(c: char): Spec.Option<nat> {
    if '0' <= c <= '9' then Spec.Some(c as nat - '0' as nat)
    else if 'a' <= c <= 'f' then Spec.Some(c as nat - 'a' as nat + 10)
    else if 'A' <= c <= 'F' then Spec.Some(c as nat - 'A' as nat + 10)
    else Spec.None
  }

  predicate DecDigit(c: char) { '0' <= c <= '9' }

  // The hexadecimal digits of \x{...} up to '}', after acc (digits read so far). Spec.None: no digit,
  // or more than the largest code point.
  function ReadHex(s: string, acc: nat, digits: nat): (r: Spec.Option<Read<nat>>)
    ensures r.Some? ==> |r.value.rest| < |s|
    decreases |s|
  {
    if |s| == 0 then Spec.None
    else if s[0] == '}' then (if digits > 0 && acc <= MaxCodePoint then Spec.Some(Read(acc, s[1..])) else Spec.None)
    else if HexValue(s[0]).Some? then ReadHex(s[1..], acc * 16 + HexValue(s[0]).value, digits + 1)
    else Spec.None
  }

  // \x{h}: a code point.
  function ReadRune(s: string): (r: Spec.Option<Read<nat>>)
    ensures r.Some? ==> |r.value.rest| < |s|
  {
    if |s| >= 3 && s[..3] == "\\x{" then ReadHex(s[3..], 0, 0) else Spec.None
  }

  function DigitCount(s: string): (n: nat)
    ensures n <= |s|
  {
    if |s| > 0 && DecDigit(s[0]) then 1 + DigitCount(s[1..]) else 0
  }

  function DecValue(ds: string): nat {
    if |ds| == 0 then 0 else DecValue(ds[..|ds| - 1]) * 10 + (if DecDigit(ds[|ds| - 1]) then ds[|ds| - 1] as nat - '0' as nat else 0)
  }

  // A decimal number of a count. regexp/syntax reads a number with a leading zero ({01}) as
  // literal text: outside the model.
  function ReadDec(s: string): (r: Spec.Option<Read<nat>>)
    ensures r.Some? ==> |r.value.rest| < |s|
  {
    var n := DigitCount(s);
    if n == 0 || (n > 1 && s[0] == '0') then Spec.None else Spec.Some(Read(DecValue(s[..n]), s[n..]))
  }

  predicate CountStart(c: char) { c == '*' || c == '+' || c == '?' || c == '{' }

  // * + ? {n} {n,} {n,m}. regexp/syntax refuses counts above 1000 and {n,m} with n > m; it reads
  // a '{' that starts no count as literal text: outside the model.
  function ReadCount(s: string): (r: Spec.Option<Read<(nat, Spec.Option<nat>)>>)
    requires |s| > 0
    ensures r.Some? ==> |r.value.rest| < |s|
  {
    if s[0] == '*' then Spec.Some(Read((0, Spec.None), s[1..]))
    else if s[0] == '+' then Spec.Some(Read((1, Spec.None), s[1..]))
    else if s[0] == '?' then Spec.Some(Read((0, Spec.Some(1)), s[1..]))
    else if s[0] != '{' then Spec.None
    else
      var a := ReadDec(s[1..]);
      if a.None? || a.value.value > MaxRepeat || |a.value.rest| == 0 then Spec.None
      else if a.value.rest[0] == '}' then Spec.Some(Read((a.value.value, Spec.Some(a.value.value)), a.value.rest[1..]))
      else if a.value.rest[0] != ',' then Spec.None
      else if |a.value.rest| > 1 && a.value.rest[1] == '}' then Spec.Some(Read((a.value.value, Spec.None), a.value.rest[2..]))
      else
        var b := ReadDec(a.value.rest[1..]);
        if b.None? || b.value.value > MaxRepeat || b.value.value < a.value.value || |b.value.rest| == 0 || b.value.rest[0] != '}' then Spec.None
        else Spec.Some(Read((a.value.value, Spec.Some(b.value.value)), b.value.rest[1..]))
  }

  // The items of a class up to ']': \x{a} or \x{a}-\x{b}.
  function ReadRanges(s: string): (r: Spec.Option<Read<seq<Range>>>)
    ensures r.Some? ==> |r.value.rest| < |s|
    decreases |s|
  {
    if |s| > 0 && s[0] == ']' then Spec.Some(Read([], s[1..]))
    else
      var lo := ReadRune(s);
      if lo.None? then Spec.None
      else
        var r1 := lo.value.rest;
        var hi := if |r1| > 0 && r1[0] == '-' then ReadRune(r1[1..]) else Spec.Some(Read(lo.value.value, r1));
        if hi.None? || hi.value.value < lo.value.value then Spec.None
        else
          var more := ReadRanges(hi.value.rest);
          if more.None? then Spec.None else Spec.Some(Read([Range(lo.value.value, hi.value.value)] + more.value.value, more.value.rest))
  }

  // [items] or [^items]. regexp/syntax reads a ']' first in a class as a character: a class of
  // no items is outside the model.
  function ReadClass(s: string): (r: Spec.Option<Read<Go>>)
    requires |s| > 0 && s[0] == '['
    ensures r.Some? ==> |r.value.rest| < |s|
  {
    var negate := |s| > 1 && s[1] == '^';
    var items := ReadRanges(if negate then s[2..] else s[1..]);
    if items.None? || |items.value.value| == 0 then Spec.None else Spec.Some(Read(GClass(items.value.value, negate), items.value.rest))
  }

  // An atom: a character, \x{h}, \d \D \w \W \b \B, ^, $, a class, or a group (?:...).
  function ReadAtom(s: string): (r: Spec.Option<Read<Go>>)
    requires |s| > 0
    ensures r.Some? ==> |r.value.rest| < |s|
    decreases |s|, 0
  {
    if Literal(s[0]) then Spec.Some(Read(GChar(s[0] as nat), s[1..]))
    else if s[0] == '^' then Spec.Some(Read(GStart, s[1..]))
    else if s[0] == '$' then Spec.Some(Read(GEnd, s[1..]))
    else if s[0] == '[' then ReadClass(s)
    else if s[0] == '\\' then
      if |s| < 2 then Spec.None
      else if s[1] == 'd' then Spec.Some(Read(GDigit(false), s[2..]))
      else if s[1] == 'D' then Spec.Some(Read(GDigit(true), s[2..]))
      else if s[1] == 'w' then Spec.Some(Read(GWord(false), s[2..]))
      else if s[1] == 'W' then Spec.Some(Read(GWord(true), s[2..]))
      else if s[1] == 'b' then Spec.Some(Read(GBoundary(false), s[2..]))
      else if s[1] == 'B' then Spec.Some(Read(GBoundary(true), s[2..]))
      else if s[1] == 'x' then (var c := ReadRune(s); if c.Some? then Spec.Some(Read(GChar(c.value.value), c.value.rest)) else Spec.None)
      else Spec.None
    else if |s| >= 3 && s[..3] == "(?:" then
      var inner := ReadAlt(s[3..]);
      if inner.Some? && |inner.value.rest| > 0 && inner.value.rest[0] == ')' then Spec.Some(Read(inner.value.value, inner.value.rest[1..])) else Spec.None
    else Spec.None
  }

  // A count after ^, $, \b or \B is outside the model.
  predicate Repeatable(s: string) {
    |s| > 0 && s[0] != '^' && s[0] != '$' && !(|s| > 1 && s[0] == '\\' && (s[1] == 'b' || s[1] == 'B'))
  }

  // An atom and the count after it. regexp/syntax refuses a count after a count ("a**") and
  // reads "*?" as a lazy count: outside the model.
  function ReadPiece(s: string): (r: Spec.Option<Read<Go>>)
    requires |s| > 0
    ensures r.Some? ==> |r.value.rest| < |s|
    decreases |s|, 1
  {
    var a := ReadAtom(s);
    if a.None? then Spec.None
    else
      var r := a.value.rest;
      if |r| == 0 || !CountStart(r[0]) then a
      else if !Repeatable(s) then Spec.None
      else
        var c := ReadCount(r);
        if c.None? || (|c.value.rest| > 0 && CountStart(c.value.rest[0])) then Spec.None
        else Spec.Some(Read(GRepeat(a.value.value, c.value.value.0, c.value.value.1), c.value.rest))
  }

  // Pieces up to '|', ')' or the end.
  function ReadSeq(s: string): (r: Spec.Option<Read<seq<Go>>>)
    ensures r.Some? ==> |r.value.rest| <= |s|
    decreases |s|, 2
  {
    if |s| == 0 || s[0] == '|' || s[0] == ')' then Spec.Some(Read([], s))
    else
      var p := ReadPiece(s);
      if p.None? then Spec.None
      else
        var more := ReadSeq(p.value.rest);
        if more.None? then Spec.None else Spec.Some(Read([p.value.value] + more.value.value, more.value.rest))
  }

  // regexp/syntax makes no concatenation of one expression, and no alternation of one.
  function Concat(rs: seq<Go>): Go { if |rs| == 1 then rs[0] else GSeq(rs) }

  function Alternate(rs: seq<Go>): Go { if |rs| == 1 then rs[0] else GAlt(rs) }

  // Concatenations separated by '|'.
  function ReadBranches(s: string): (r: Spec.Option<Read<seq<Go>>>)
    ensures r.Some? ==> |r.value.rest| <= |s|
    decreases |s|, 3
  {
    var b := ReadSeq(s);
    if b.None? then Spec.None
    else if |b.value.rest| > 0 && b.value.rest[0] == '|' then
      var more := ReadBranches(b.value.rest[1..]);
      if more.None? then Spec.None else Spec.Some(Read([Concat(b.value.value)] + more.value.value, more.value.rest))
    else Spec.Some(Read([Concat(b.value.value)], b.value.rest))
  }

  function ReadAlt(s: string): (r: Spec.Option<Read<Go>>)
    ensures r.Some? ==> |r.value.rest| <= |s|
    decreases |s|, 4
  {
    var b := ReadBranches(s);
    if b.None? then Spec.None else Spec.Some(Read(Alternate(b.value.value), b.value.rest))
  }

  // regexp.Compile(text) reads the expression GoReads(text): all of the text.
  function GoReads(text: string): Spec.Option<Go> {
    var r := ReadAlt(text);
    if r.Some? && r.value.rest == "" then Spec.Some(r.value.value) else Spec.None
  }
}
