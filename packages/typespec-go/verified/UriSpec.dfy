// How parameters are written in URIs (RFC 6570), and how the generated server reads them.
//
// Trusted: this is the specification of Uris.dfy, with a model of the regular expressions
// src/uris.ts prints and of the readers in runtime/uritemplate.go. test/uris.test.ts compares
// both with generated servers.
module UriSpec {
  import Spec

  type Option<T> = Spec.Option<T>

  // ------------------------------------------------------------------ percent-encoding

  // A Go string: its bytes, as characters below 256.
  predicate Bytes(s: string) { forall i | 0 <= i < |s| :: s[i] as int < 256 }

  predicate Unreserved(c: char) {
    'a' <= c <= 'z' || 'A' <= c <= 'Z' || '0' <= c <= '9' || c == '-' || c == '.' || c == '_' || c == '~'
  }

  predicate ReservedChar(c: char) { c in ":/?#[]@!$&'()*+,;=" }

  function HexDigit(n: nat): char
    requires n < 16
  {
    "0123456789ABCDEF"[n]
  }

  function FromHex(c: char): Option<nat> {
    if '0' <= c <= '9' then Spec.Some(c as int - '0' as int)
    else if 'A' <= c <= 'F' then Spec.Some(c as int - 'A' as int + 10)
    else if 'a' <= c <= 'f' then Spec.Some(c as int - 'a' as int + 10)
    else Spec.None
  }

  // {x} {+x} {.x} {/x} {;x}
  datatype Op = Simple | Reserved | Label | Segment | Matrix

  // A character that an expansion writes as it is.
  predicate Passes(op: Op, c: char) { Unreserved(c) || (op.Reserved? && ReservedChar(c)) }

  predicate Triplet(s: string) { |s| >= 3 && s[0] == '%' && FromHex(s[1]).Some? && FromHex(s[2]).Some? }

  // A text in a URI. {+x} also keeps reserved characters and what is already percent-encoded.
  function Enc(op: Op, s: string): string
    requires Bytes(s)
  {
    if |s| == 0 then ""
    else if op.Reserved? && Triplet(s) then s[..3] + Enc(op, s[3..])
    else (if Passes(op, s[0]) then [s[0]] else ['%', HexDigit(s[0] as int / 16), HexDigit(s[0] as int % 16)]) + Enc(op, s[1..])
  }

  // url.PathUnescape. None: a % without two hexadecimal digits.
  function Dec(s: string): Option<string> {
    if |s| == 0 then Spec.Some("")
    else if s[0] != '%' then (var r := Dec(s[1..]); if r.Some? then Spec.Some([s[0]] + r.value) else Spec.None)
    else if !Triplet(s) then Spec.None
    else (var r := Dec(s[3..]); if r.Some? then Spec.Some([(FromHex(s[1]).value * 16 + FromHex(s[2]).value) as char] + r.value) else Spec.None)
  }

  // ------------------------------------------------------------------ variables and their values

  datatype Shape = One | Items | Fields

  // chars: the characters that the texts of the values (the items of an array, the values of an
  // object) are made of; None: any.
  datatype Var = Var(op: Op, name: string, explode: bool, optional: bool, shape: Shape, chars: Option<set<char>>)

  datatype Value = Scalar(s: string) | Many(items: seq<string>) | Pairs(pairs: seq<(string, string)>)

  // A text that {op x} can carry. {+x} writes a question mark or a number sign as it is, which
  // ends the path, and does not tell "%41" from "A".
  predicate Carries(op: Op, s: string) {
    Bytes(s) && (op.Reserved? ==> forall i | 0 <= i < |s| :: s[i] != '?' && s[i] != '#' && !Triplet(s[i..]))
  }

  predicate TextOf(v: Var, s: string) {
    Carries(v.op, s) && (v.chars.Some? ==> forall i | 0 <= i < |s| :: s[i] in v.chars.value)
  }

  // Arrays and objects are never empty: RFC 6570 writes an empty one as an undefined variable.
  predicate HasValue(v: Var, x: Value) {
    match x
    case Scalar(s) => v.shape.One? && TextOf(v, s)
    case Many(xs) => v.shape.Items? && |xs| > 0 && forall i | 0 <= i < |xs| :: TextOf(v, xs[i])
    case Pairs(ps) => v.shape.Fields? && |ps| > 0 && forall i | 0 <= i < |ps| :: Carries(v.op, ps[i].0) && TextOf(v, ps[i].1)
  }

  // ------------------------------------------------------------------ expansion (RFC 6570)

  function First(op: Op): string {
    match op case Simple => "" case Reserved => "" case Label => "." case Segment => "/" case Matrix => ";"
  }

  function Separator(op: Op): char {
    match op case Simple => ',' case Reserved => ',' case Label => '.' case Segment => '/' case Matrix => ';'
  }

  function Join(parts: seq<string>, sep: char): string {
    if |parts| == 0 then "" else if |parts| == 1 then parts[0] else parts[0] + [sep] + Join(parts[1..], sep)
  }

  // name=text, or only the name before an empty text.
  function Assigned(name: string, text: string): string { if text == "" then name else name + "=" + text }

  // The items of a list, each as name=item when named.
  function Listed(op: Op, name: Option<string>, xs: seq<string>): seq<string>
    requires forall i | 0 <= i < |xs| :: Bytes(xs[i])
  {
    if |xs| == 0 then []
    else [if name.Some? then Assigned(name.value, Enc(op, xs[0])) else Enc(op, xs[0])] + Listed(op, name, xs[1..])
  }

  function Assignments(op: Op, ps: seq<(string, string)>): seq<string>
    requires forall i | 0 <= i < |ps| :: Bytes(ps[i].0) && Bytes(ps[i].1)
  {
    if |ps| == 0 then []
    else [if op.Matrix? then Assigned(Enc(op, ps[0].0), Enc(op, ps[0].1)) else Enc(op, ps[0].0) + "=" + Enc(op, ps[0].1)]
         + Assignments(op, ps[1..])
  }

  function Flat(ps: seq<(string, string)>): seq<string>
    ensures |Flat(ps)| == 2 * |ps|
    ensures (forall i | 0 <= i < |ps| :: Bytes(ps[i].0) && Bytes(ps[i].1)) ==> forall i | 0 <= i < |Flat(ps)| :: Bytes(Flat(ps)[i])
  {
    if |ps| == 0 then [] else [ps[0].0, ps[0].1] + Flat(ps[1..])
  }

  // The expansion of a variable that is defined.
  function Expand(v: Var, x: Value): string
    requires HasValue(v, x)
  {
    First(v.op)
    + match x
      case Scalar(s) => if v.op.Matrix? then Assigned(v.name, Enc(v.op, s)) else Enc(v.op, s)
      case Many(xs) =>
        if v.explode then Join(Listed(v.op, if v.op.Matrix? then Spec.Some(v.name) else Spec.None, xs), Separator(v.op))
        else (var list := Join(Listed(v.op, Spec.None, xs), ','); if v.op.Matrix? then Assigned(v.name, list) else list)
      case Pairs(ps) =>
        if v.explode then Join(Assignments(v.op, ps), Separator(v.op))
        else (var list := Join(Listed(v.op, Spec.None, Flat(ps)), ','); if v.op.Matrix? then Assigned(v.name, list) else list)
  }

  // ------------------------------------------------------------------ the path of a template

  datatype Elem = Lit(text: string) | Hole(v: Var)

  // The values of the variables of a template, in order; None: undefined. An expansion that is
  // empty reads as an undefined variable, so only an optional variable may have one.
  predicate HasValues(es: seq<Elem>, xs: seq<Option<Value>>) {
    if |es| == 0 then |xs| == 0
    else if es[0].Lit? then HasValues(es[1..], xs)
    else |xs| > 0
         && (if xs[0].Some? then HasValue(es[0].v, xs[0].value) && Expand(es[0].v, xs[0].value) != "" else es[0].v.optional)
         && HasValues(es[1..], xs[1..])
  }

  function Expansion(v: Var, x: Option<Value>): string
    requires x.Some? ==> HasValue(v, x.value)
  {
    if x.Some? then Expand(v, x.value) else ""
  }

  function Path(es: seq<Elem>, xs: seq<Option<Value>>): string
    requires HasValues(es, xs)
  {
    if |es| == 0 then ""
    else if es[0].Lit? then es[0].text + Path(es[1..], xs)
    else Expansion(es[0].v, xs[0]) + Path(es[1..], xs[1..])
  }

  // ------------------------------------------------------------------ the printed expression

  // A part of the regular expression of a path:
  //   Text(t)                       t, escaped
  //   Plain(prefix, without, ...)   (prefix[^without]*), or ([^without]+) without a prefix
  //   Named(name, without, ...)     ((?:;name(?:=[^without]*)?)+), without the + unless repeated
  // An optional group is also matched by nothing.
  datatype Part =
    | Text(text: string)
    | Plain(prefix: string, without: set<char>, optional: bool)
    | Named(name: string, without: set<char>, repeated: bool, optional: bool)

  predicate Free(s: string, without: set<char>) { forall i | 0 <= i < |s| :: s[i] !in without }

  predicate NamedItems(s: string, name: string, without: set<char>, repeated: bool)
    decreases |s|, 0
  {
    |s| > 0 && s[0] == ';' && name <= s[1..] && AfterName(s[1 + |name|..], name, without, repeated)
  }

  predicate AfterName(s: string, name: string, without: set<char>, repeated: bool)
    decreases |s|, 1
  {
    |s| == 0 || (s[0] == '=' && AfterEquals(s[1..], name, without, repeated)) || (repeated && NamedItems(s, name, without, repeated))
  }

  predicate AfterEquals(s: string, name: string, without: set<char>, repeated: bool)
    decreases |s|, 1
  {
    |s| == 0 || (s[0] !in without && AfterEquals(s[1..], name, without, repeated)) || (repeated && NamedItems(s, name, without, repeated))
  }

  predicate Captures(p: Part, s: string)
    requires !p.Text?
  {
    if s == "" then p.optional
    else match p
      case Plain(prefix, without, _) => prefix <= s && Free(s[|prefix|..], without)
      case Named(name, without, repeated, _) => NamedItems(s, name, without, repeated)
  }

  predicate Fits(parts: seq<Part>, texts: seq<string>) {
    if |parts| == 0 then |texts| == 0
    else if parts[0].Text? then Fits(parts[1..], texts)
    else |texts| > 0 && Captures(parts[0], texts[0]) && Fits(parts[1..], texts[1..])
  }

  function Written(parts: seq<Part>, texts: seq<string>): string
    requires Fits(parts, texts)
  {
    if |parts| == 0 then ""
    else if parts[0].Text? then parts[0].text + Written(parts[1..], texts)
    else texts[0] + Written(parts[1..], texts[1..])
  }

  // Go's regexp matches a path if and only if there are such texts, and its groups are one of
  // these choices. Nothing is assumed about which one.
  predicate Reads(parts: seq<Part>, path: string, texts: seq<string>) {
    Fits(parts, texts) && Written(parts, texts) == path
  }

  // ------------------------------------------------------------------ reading one expansion

  // strings.Split with a separator of one character.
  function Split(s: string, sep: char): seq<string>
    ensures |Split(s, sep)| > 0
  {
    if |s| == 0 then [""]
    else
      var rest := Split(s[1..], sep);
      if s[0] == sep then [""] + rest else [[s[0]] + rest[0]] + rest[1..]
  }

  function CutPrefix(s: string, prefix: string): Option<string> {
    if prefix <= s then Spec.Some(s[|prefix|..]) else Spec.None
  }

  // cutNamed: the text after name=, or "" for the name alone.
  function CutNamed(s: string, name: string): Option<string> {
    if s == name then Spec.Some("") else CutPrefix(s, name + "=")
  }

  // strings.Cut at the first '='. Without one: everything, "" and false.
  function CutEquals(s: string): (string, string, bool) {
    if |s| == 0 then ("", "", false)
    else if s[0] == '=' then ("", s[1..], true)
    else var r := CutEquals(s[1..]); ([s[0]] + r.0, r.1, r.2)
  }

  function DecAll(parts: seq<string>): Option<seq<string>> {
    if |parts| == 0 then Spec.Some([])
    else
      var x, rest := Dec(parts[0]), DecAll(parts[1..]);
      if x.Some? && rest.Some? then Spec.Some([x.value] + rest.value) else Spec.None
  }

  function CutAll(parts: seq<string>, name: string): Option<seq<string>> {
    if |parts| == 0 then Spec.Some([])
    else
      var x, rest := CutNamed(parts[0], name), CutAll(parts[1..], name);
      if x.Some? && rest.Some? then Spec.Some([x.value] + rest.value) else Spec.None
  }

  // The text after the prefix, and after the name of a matrix expansion.
  function Body(v: Var, raw: string, named: bool): Option<string> {
    var body := CutPrefix(raw, First(v.op));
    if body.Some? && named then CutNamed(body.value, v.name) else body
  }

  function PairUp(xs: seq<string>): Option<seq<(string, string)>> {
    if |xs| == 0 then Spec.Some([])
    else if |xs| == 1 then Spec.None
    else var rest := PairUp(xs[2..]); if rest.Some? then Spec.Some([(xs[0], xs[1])] + rest.value) else Spec.None
  }

  function DecPairs(parts: seq<string>, named: bool): Option<seq<(string, string)>> {
    if |parts| == 0 then Spec.Some([])
    else
      var cut := CutEquals(parts[0]);
      var key, value, rest := Dec(cut.0), Dec(cut.1), DecPairs(parts[1..], named);
      if (cut.2 || named) && key.Some? && value.Some? && rest.Some? then Spec.Some([(key.value, value.value)] + rest.value) else Spec.None
  }

  // tsgo.ParseExpansionValue, SplitExpansion and SplitExpansionPairs. None: an error.
  function Receive(v: Var, raw: string): Option<Value> {
    match v.shape
    case One =>
      var body := Body(v, raw, v.op.Matrix?);
      if body.None? then Spec.None else (var s := Dec(body.value); if s.Some? then Spec.Some(Scalar(s.value)) else Spec.None)
    case Items =>
      var body := Body(v, raw, v.op.Matrix? && !v.explode);
      if body.None? then Spec.None
      else
        var parts := Split(body.value, if v.explode then Separator(v.op) else ',');
        var cut := if v.op.Matrix? && v.explode then CutAll(parts, v.name) else Spec.Some(parts);
        var items := if cut.Some? then DecAll(cut.value) else Spec.None;
        if items.Some? then Spec.Some(Many(items.value)) else Spec.None
    case Fields =>
      var body := Body(v, raw, v.op.Matrix? && !v.explode);
      if body.None? then Spec.None
      else if v.explode then
        var pairs := DecPairs(Split(body.value, Separator(v.op)), v.op.Matrix?);
        if pairs.Some? then Spec.Some(Pairs(pairs.value)) else Spec.None
      else
        var items := DecAll(Split(body.value, ','));
        var pairs := if items.Some? then PairUp(items.value) else Spec.None;
        if pairs.Some? then Spec.Some(Pairs(pairs.value)) else Spec.None
  }

  // The generated code: a group that matched nothing is an undefined variable, an error unless
  // the variable is optional. None: an error.
  function Bind(es: seq<Elem>, texts: seq<string>): Option<seq<Option<Value>>> {
    if |es| == 0 then Spec.Some([])
    else if es[0].Lit? then Bind(es[1..], texts)
    else if |texts| == 0 then Spec.None
    else
      var v, rest := es[0].v, Bind(es[1..], texts[1..]);
      if rest.None? || (texts[0] == "" && !v.optional) then Spec.None
      else if texts[0] == "" then Spec.Some([Spec.None] + rest.value)
      else var x := Receive(v, texts[0]); if x.Some? then Spec.Some([x] + rest.value) else Spec.None
  }

  // tsgo.PathSegment of the segments after the leading slash: segment i, or all from i.
  function SegmentAt(path: string, i: nat, rest: bool): string {
    var segments := Split(if "/" <= path then path[1..] else path, '/');
    if i >= |segments| then "" else if rest then Join(segments[i..], '/') else segments[i]
  }

  // ------------------------------------------------------------------ query parameters

  // Names that no parameter declares: an exploded object with additional properties keeps them,
  // a closed one refuses them, any other ignores them.
  datatype Rest = Kept | Refused | Ignored

  // What a query parameter reads: its own name, or for an exploded object its properties.
  datatype Reader = Single(name: string) | Exploded(fields: seq<string>, rest: Rest)

  predicate Declares(r: Reader, key: string) {
    match r case Single(n) => key == n case Exploded(fs, _) => key in fs
  }

  predicate Declared(rs: seq<Reader>, literals: seq<string>, key: string) {
    key in literals || exists k | 0 <= k < |rs| :: Declares(rs[k], key)
  }

  predicate KeepsRest(r: Reader) { r.Exploded? && r.rest.Kept? }

  // literals: the names the route or its authentication uses.
  predicate Owns(rs: seq<Reader>, literals: seq<string>, i: nat, key: string)
    requires i < |rs|
  {
    Declares(rs[i], key) || (KeepsRest(rs[i]) && !Declared(rs, literals, key))
  }

  predicate Refuses(rs: seq<Reader>, literals: seq<string>, i: nat, key: string)
    requires i < |rs|
  {
    rs[i].Exploded? && rs[i].rest.Refused? && !Declared(rs, literals, key) && forall k | 0 <= k < |rs| :: !KeepsRest(rs[k])
  }

  // tsgo.QueryObject: the names to skip, or the only ones to read.
  datatype Names = Except(names: seq<string>) | Only(names: seq<string>)

  predicate Takes(n: Names, key: string) {
    match n case Except(ns) => key !in ns case Only(ns) => key in ns
  }

  // ------------------------------------------------------------------ query lists that are not exploded

  // url.QueryUnescape: + is a space, %XY the byte XY. None: a % without two hexadecimal digits.
  function QueryDec(s: string): Option<string> {
    if |s| == 0 then Spec.Some("")
    else if s[0] == '+' then (var r := QueryDec(s[1..]); if r.Some? then Spec.Some([' '] + r.value) else Spec.None)
    else if s[0] != '%' then (var r := QueryDec(s[1..]); if r.Some? then Spec.Some([s[0]] + r.value) else Spec.None)
    else if !Triplet(s) then Spec.None
    else (var r := QueryDec(s[3..]); if r.Some? then Spec.Some([(FromHex(s[1]).value * 16 + FromHex(s[2]).value) as char] + r.value) else Spec.None)
  }

  // strings.Cut(field, "="): the text before the first =, and after it ("" without one).
  function CutAt(s: string, sep: char): (string, string) {
    if |s| == 0 then ("", "")
    else if s[0] == sep then ("", s[1..])
    else var r := CutAt(s[1..], sep); ([s[0]] + r.0, r.1)
  }

  // Each item unescaped. None: one has a bad escape.
  function QueryItems(raw: seq<string>): Option<seq<string>> {
    if |raw| == 0 then Spec.Some([])
    else
      var x := QueryDec(raw[0]);
      var rest := QueryItems(raw[1..]);
      if x.Some? && rest.Some? then Spec.Some([x.value] + rest.value) else Spec.None
  }

  datatype ListRead = LAbsent | LItems(items: seq<string>) | LError

  // tsgo.DecodeQueryList on the fields of the raw query, in order: a key with a bad escape is an
  // error; the field whose key is the name gives the items, its value split at literal commas,
  // each unescaped; a second such field is an error.
  function GoQueryList(fields: seq<string>, name: string, found: Option<seq<string>>): ListRead
    decreases |fields|
  {
    if |fields| == 0 then (if found.Some? then LItems(found.value) else LAbsent)
    else
      var kv := CutAt(fields[0], '=');
      var key := QueryDec(kv.0);
      if key.None? then LError
      else if key.value != name then GoQueryList(fields[1..], name, found)
      else if found.Some? then LError
      else
        var items := QueryItems(Split(kv.1, ','));
        if items.None? then LError else GoQueryList(fields[1..], name, items)
  }

  function GoReadQueryList(raw: string, name: string): ListRead { GoQueryList(Split(raw, '&'), name, Spec.None) }

  // How a client writes a list that is not exploded ({?name}, RFC 6570 3.2.8): the name, =, and
  // the items joined with commas, each with every character but the unreserved ones
  // percent-encoded. An empty list is undefined: nothing is written.
  function QueryListField(name: string, xs: seq<string>): string
    requires Bytes(name) && forall x <- xs :: Bytes(x)
  {
    Enc(Simple, name) + "=" + Join(seq(|xs|, i requires 0 <= i < |xs| => Enc(Simple, xs[i])), ',')
  }
}
