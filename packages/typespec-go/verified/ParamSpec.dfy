// What headers, cookies and form bodies mean, and what the runtime and the generated code do with
// them.
//
// Trusted: the meaning comes from RFC 9110 (field values, field lines, lists) and from the form
// style that OpenAPI uses for cookies and form bodies (RFC 6570). The readers and writers model
// runtime/server.go and the statements generated for form bodies; net/http's own parsing is
// stated where it is used. test/params.test.ts runs the Go code on the same cases.
module ParamSpec {
  import opened Spec

  // ------------------------------------------------------------------ text

  // strings.Split(s, string(sep)): always at least one piece.
  function Split(s: string, sep: char): seq<string> {
    if |s| == 0 then [""]
    else
      var rest := Split(s[1..], sep);
      if s[0] == sep then [""] + rest else [[s[0]] + rest[0]] + rest[1..]
  }

  // strings.Join(xs, sep).
  function Join(xs: seq<string>, sep: string): string {
    if |xs| == 0 then "" else if |xs| == 1 then xs[0] else xs[0] + sep + Join(xs[1..], sep)
  }

  // ------------------------------------------------------------------ HTTP (RFC 9110)

  // Optional whitespace, around field values and list elements.
  predicate Ows(c: char) { c == ' ' || c == '\t' }

  function TrimLeft(s: string): string { if |s| > 0 && Ows(s[0]) then TrimLeft(s[1..]) else s }
  function TrimRight(s: string): string { if |s| > 0 && Ows(s[|s| - 1]) then TrimRight(s[..|s| - 1]) else s }

  // strings.Trim(s, " \t"); also what net/http does to a received field line.
  function Trim(s: string): string { TrimRight(TrimLeft(s)) }

  // A character a field value can hold: no control character but the tab (obs-text allowed).
  predicate FieldChar(c: char) { c == '\t' || (' ' <= c && c != '\U{7F}') }
  predicate FieldValue(s: string) { forall c <- s :: FieldChar(c) }

  // Field lines with the same name mean their values joined with ", " (§5.3): a proxy may
  // combine them.
  function Combine(lines: seq<string>): string { Join(lines, ", ") }

  function Trims(xs: seq<string>): seq<string> { seq(|xs|, i requires 0 <= i < |xs| => Trim(xs[i])) }

  function NonEmpty(xs: seq<string>): seq<string> {
    if |xs| == 0 then [] else (if xs[0] == "" then [] else [xs[0]]) + NonEmpty(xs[1..])
  }

  // The elements of a list-based field value (§5.6.1): split at commas, without the whitespace
  // around them; empty elements are not elements.
  function Elements(v: string): seq<string> { NonEmpty(Trims(Split(v, ','))) }

  // The items of an array header: the elements of its lines, combined.
  function ListMeaning(lines: seq<string>): seq<string> { Elements(Combine(lines)) }

  // ------------------------------------------------------------------ the runtime: headers

  // tsgo.DecodeHeaderArray, on the received lines: for each line and each piece between commas,
  // the piece without spaces and tabs around it, skipping empty ones.
  function GoReadArray(lines: seq<string>): seq<string> {
    if |lines| == 0 then [] else GoPieces(lines[0]) + GoReadArray(lines[1..])
  }

  // for _, s := range strings.Split(line, ",") { s = strings.Trim(s, " \t"); if s == "" { continue } … }
  function GoPieces(line: string): seq<string> { NonEmpty(Trims(Split(line, ','))) }

  // tsgo.FormatHeaderArray, then tsgo.SetResponseHeader: refused unless every item is a nonempty
  // field value without a comma or spaces and tabs at its ends; the items joined with commas.
  predicate Carried(s: string) { s != "" && ',' !in s && Trim(s) == s && FieldValue(s) }

  function GoSendArray(xs: seq<string>): Option<string> {
    if forall x <- xs :: Carried(x) then Some(Join(xs, ",")) else None
  }

  // tsgo.SetResponseHeader for a single value: refused unless it is a field value without spaces
  // and tabs at its ends (net/http's reader would remove them).
  function GoSendValue(s: string): Option<string> {
    if FieldValue(s) && Trim(s) == s then Some(s) else None
  }

  // What net/http gives for a sent field line.
  function Received(line: string): string { Trim(line) }

  // tsgo.DecodeHeaderValue: absent without lines, an error with more than one.
  datatype Read<T> = Absent | Value(v: T) | Error

  function GoReadValue(lines: seq<string>): Read<string> {
    if |lines| == 0 then Absent else if |lines| > 1 then Error else Value(lines[0])
  }

  // ------------------------------------------------------------------ cookies

  // A character of a cookie value (RFC 6265 cookie-octet). net/http accepts more (spaces,
  // commas), but no client of the form style needs them.
  predicate CookieOctet(c: char) {
    c == '!' || ('#' <= c <= '+') || ('-' <= c <= ':') || ('<' <= c <= '[') || (']' <= c <= '~')
  }

  // An array in a cookie, form style without explode: the items joined with commas. An empty
  // array is undefined in RFC 6570: the cookie is not sent.
  function CookieArray(xs: seq<string>): string { Join(xs, ",") }

  // tsgo.DecodeCookieArray on the value net/http found for the cookie.
  function GoReadCookieArray(value: string): seq<string> { Split(value, ',') }

  // ------------------------------------------------------------------ form bodies

  // A field of a form body: a single value, or an array written as repeated pairs (explode).
  datatype Kind = Single | Many
  datatype Field = Field(name: string, kind: Kind, optional: bool)

  // A value of a field: absent (optional), one text, or the texts of an array.
  datatype FieldVal = FAbsent | FOne(s: string) | FMany(xs: seq<string>)

  // The pairs of a body, in order; url.Values.Encode and url.ParseQuery keep every pair and the
  // order of the values of a name (net/url).
  type Pairs = seq<(string, string)>

  function Pair(name: string, ss: seq<string>): Pairs { seq(|ss|, i requires 0 <= i < |ss| => (name, ss[i])) }

  // The generated writer: absent fields write nothing, a single value one pair, an array one
  // pair per item. An empty array is refused: no pair would carry it.
  function GoWriteField(f: Field, v: FieldVal): Option<Pairs> {
    match v
    case FAbsent => if f.optional then Some([]) else None
    case FOne(s) => if f.kind == Single then Some([(f.name, s)]) else None
    case FMany(xs) => if f.kind == Many && |xs| > 0 then Some(Pair(f.name, xs)) else None
  }

  function GoWrite(fs: seq<Field>, vs: seq<FieldVal>): Option<Pairs>
    requires |fs| == |vs|
  {
    if |fs| == 0 then Some([])
    else
      var a := GoWriteField(fs[0], vs[0]);
      var b := GoWrite(fs[1..], vs[1..]);
      if a.Some? && b.Some? then Some(a.value + b.value) else None
  }

  function ValuesOf(ps: Pairs, name: string): seq<string> {
    if |ps| == 0 then [] else (if ps[0].0 == name then [ps[0].1] else []) + ValuesOf(ps[1..], name)
  }

  // The generated reader of one field (tsgo.DecodeQueryValue, tsgo.DecodeQueryArray with form
  // style and explode): the values of its name; a missing required field and a single value
  // given twice are errors.
  function GoReadField(f: Field, ps: Pairs): Read<FieldVal> {
    var ss := ValuesOf(ps, f.name);
    if |ss| == 0 then (if f.optional then Value(FAbsent) else Error)
    else if f.kind == Single then (if |ss| == 1 then Value(FOne(ss[0])) else Error)
    else Value(FMany(ss))
  }
}
