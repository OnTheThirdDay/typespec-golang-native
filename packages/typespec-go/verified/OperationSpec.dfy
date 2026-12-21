// What an operation does with a request, from the raw request to the answer, with the values:
// the values the application gets, the violations a request is refused for, and what a client
// reads from the response.
//
// HandlerSpec says in which order a handler reads, checks, calls and answers, with the outcome of
// each step taken as given (HandlerSpec.World). Here each outcome is the meaning of the request:
// the meaning of each parameter, ObjectSpec.Meaning for the body, DefaultsSpec.FilledField for the
// defaults, ValidateSpec.MemberFindings for the constraints (with the patterns as declared), and
// ObjectSpec.Meaning again for the response a client reads (Expected). Next to it, the model of
// the generated handler: the same steps run the generated code (GoWorld, GoData).
//
// Trusted: this is the specification of Operation.dfy, and a model of how the generated handler
// passes values between its steps. The descriptions of the types (Decls) come from the
// emitter's plain conversions of TypeSpec types; the codecs of leaves and of parameter texts are
// given, as in ObjectSpec.
module OperationSpec {
  import Spec
  import GoModel
  import H = HandlerSpec
  import P = ParamSpec
  import O = ObjectSpec
  import D = DefaultsSpec
  import V = ValidateSpec
  import RegexSpec
  import Regex

  type Option<T> = Spec.Option<T>
  type Json = O.Json

  // ------------------------------------------------------------------ one Go value, two views

  // ObjectSpec and ValidateSpec describe the same Go values: View is what validation and
  // defaults see of a value that was read. leaf: what they see of the value of a leaf codec (an
  // atom, or a union that holds a variant).
  function View(leaf: int -> V.Val, v: O.Val): V.Val
    decreases v, 1
  {
    match v
    case Atom(id) => leaf(id)
    case Nil => V.Absent
    case Set(x) => V.Present(View(leaf, x))
    case Null => V.Absent
    case Value(x) => V.Present(View(leaf, x))
    case Array(xs) => V.Array(ViewItems(leaf, xs))
    case Dict(es) => V.Dict(ViewEntries(leaf, es))
    case Struct(fs, es) => V.Struct(ViewItems(leaf, fs), ViewEntries(leaf, es))
    case Of(x) => V.Of(View(leaf, x))
  }

  function ViewItems(leaf: int -> V.Val, xs: seq<O.Val>): (r: seq<V.Val>)
    ensures |r| == |xs|
    decreases xs, 0
  {
    if |xs| == 0 then [] else [View(leaf, xs[0])] + ViewItems(leaf, xs[1..])
  }

  function ViewEntries(leaf: int -> V.Val, es: O.Entries): (r: seq<(string, V.Val)>)
    ensures |r| == |es|
    decreases es, 0
  {
    if |es| == 0 then [] else assert es[0].1 < es[0]; [(es[0].0, View(leaf, es[0].1))] + ViewEntries(leaf, es[1..])
  }

  // ------------------------------------------------------------------ declarations

  // The types of a service, as each proof describes them, and what the proofs take as given
  // about them: the codecs of leaves (env, leaf), the codecs of parameter texts (text), the
  // values the defaults decode to (dec), the Go value at each site of a check (view), the parser
  // of patterns (parse), and the checks whose meaning is left open (open).
  datatype Decls = Decls(
    objects: seq<O.Decl>, env: O.Env, leaf: int -> V.Val, text: (nat, string) -> Option<V.Val>,
    defaults: seq<D.Body>, dec: D.Decoded, patterns: seq<D.Pattern>, shapes: seq<D.Shape>,
    sites: seq<V.Site>, checks: seq<V.Decl>,
    view: (nat, V.Val) -> GoModel.GoValue,
    parse: string -> RegexSpec.Ecma, open: V.Checks)

  // Where the text of a parameter is: a header with one value, a header with a list of values
  // (tsgo.DecodeHeaderArray), or a reader the proofs do not describe (path, query and cookie
  // readers: Elsewhere gives what it reads).
  datatype Source = HeaderValue(name: string) | HeaderList(name: string) | Elsewhere(reader: nat)

  datatype ParamDecl = ParamDecl(source: Source, optional: bool, codec: nat)

  // An operation. fields and members: the defaults and the checks of each parameter, then of a
  // Whole body (the fields of the generated request type, ApplyDefaults and ValidateWith). item,
  // itemDefaults, itemChecks: the type of the items of a Stream body, their defaults and checks.
  datatype OpDecl = OpDecl(
    op: H.Op, params: seq<ParamDecl>, body: O.Type, bodyOptional: bool,
    fields: seq<D.Field>, members: seq<V.Member>,
    response: O.Type, responseShape: V.Shape,
    item: O.Type, itemDefaults: D.Shape, itemChecks: V.Shape)

  // ------------------------------------------------------------------ requests

  // What the application returns: an error, a value that is no response of the operation, or a
  // response with its body.
  datatype Reply = Failure | NoResponse | Response(value: O.Val, stream: bool)

  // The Content-Type header of a request: none, a media type the operation allows, or another.
  datatype ContentType = Untyped | Allowed | NotAllowed

  // The body of a request: no bytes, or bytes with their JSON value (None: they are no JSON
  // text, as encoding/json reads them).
  datatype Payload = Empty | Text(json: Option<Json>)

  // A line of a JSON Lines body, as bufio.Reader.ReadBytes('\n') gives it, without the spaces,
  // tabs and line ends around it: its text and its JSON value (None: no JSON text). Unread: the
  // body could not be read further.
  datatype Line = Line(text: string, json: Option<Json>) | Unread

  // What the application reads from a JSON Lines body: an item, or the failure (at a line) that
  // ends the items.
  datatype Yield = Item(v: V.Val) | Fail(line: nat)

  // Everything about a request (and the application's reply to it) that the answer depends on.
  // headers: the field lines of each header, as net/http received them. stream: the lines of a
  // JSON Lines body.
  datatype Request = Request(
    collect: bool, validateResponses: bool, auth: H.Auth,
    pathMatches: bool, queryParses: bool, contentType: ContentType,
    headers: string -> seq<string>, elsewhere: nat -> P.Read<V.Val>, body: Payload,
    stream: seq<Line>, reply: Reply)

  // ------------------------------------------------------------------ what must happen

  // The values of a list of texts (None: one of them has none).
  function Items(text: (nat, string) -> Option<V.Val>, codec: nat, ss: seq<string>): Option<seq<V.Val>> {
    if |ss| == 0 then Spec.Some([])
    else
      var x := text(codec, ss[0]);
      var rest := Items(text, codec, ss[1..]);
      if x.Some? && rest.Some? then Spec.Some([x.value] + rest.value) else Spec.None
  }

  function Decoded(x: Option<V.Val>): P.Read<V.Val> { if x.Some? then P.Value(x.value) else P.Error }

  // What a parameter means. A header with one value has one field line; a list header means the
  // elements of its lines combined (RFC 9110, 5.3 and 5.6.1).
  function ParamMeaning(ds: Decls, p: ParamDecl, r: Request): P.Read<V.Val> {
    match p.source
    case HeaderValue(name) =>
      var ls := r.headers(name);
      if |ls| == 0 then P.Absent else if |ls| > 1 then P.Error else Decoded(ds.text(p.codec, ls[0]))
    case HeaderList(name) =>
      var ls := r.headers(name);
      if |ls| == 0 then P.Absent
      else var xs := Items(ds.text, p.codec, P.ListMeaning(ls)); if xs.Some? then P.Value(V.Array(xs.value)) else P.Error
    case Elsewhere(k) => r.elsewhere(k)
  }

  // The value of a request field that holds a parameter. None: it is missing or does not decode.
  function FieldOf(read: P.Read<V.Val>, optional: bool): Option<V.Val> {
    match read
    case Absent => if optional then Spec.Some(V.Absent) else Spec.None
    case Value(x) => Spec.Some(if optional then V.Present(x) else x)
    case Error => Spec.None
  }

  // An optional body is absent when the request has neither a Content-Type nor any bytes.
  predicate BodyAbsent(d: OpDecl, r: Request) { d.bodyOptional && r.contentType.Untyped? && r.body.Empty? }

  // A body needs a media type the operation allows, unless it is absent.
  predicate Negotiated(d: OpDecl, r: Request) { r.contentType.Allowed? || BodyAbsent(d, r) }

  // The value of the body field. None: the request is refused for its body, which has a media
  // type but no bytes, is no JSON text, or is not a value of its type (JSON null included,
  // unless the type allows null). An absent optional body is unset.
  function BodyMeaning(ds: Decls, d: OpDecl, r: Request): Option<V.Val> {
    if BodyAbsent(d, r) then Spec.Some(V.Absent)
    else if r.body.Empty? || r.body.json.None? then Spec.None
    else
      var v := O.Meaning(ds.objects, ds.env, d.body, r.body.json.value);
      if v.None? then Spec.None
      else Spec.Some(if d.bodyOptional then V.Present(View(ds.leaf, v.value)) else View(ds.leaf, v.value))
  }

  function Or(x: Option<V.Val>): V.Val { if x.Some? then x.value else V.Absent }

  // The fields of the request as read, before defaults: each parameter, then a Whole body. (A
  // field that failed is never used: the request is refused.)
  function Inputs(params: seq<Option<V.Val>>, body: Option<V.Val>, whole: bool): seq<V.Val> {
    seq(|params|, i requires 0 <= i < |params| => Or(params[i])) + (if whole then [Or(body)] else [])
  }

  function ParamFields(ds: Decls, d: OpDecl, r: Request): seq<Option<V.Val>> {
    seq(|d.params|, i requires 0 <= i < |d.params| => FieldOf(ParamMeaning(ds, d.params[i], r), d.params[i].optional))
  }

  // ys: xs with their defaults filled in.
  ghost predicate FilledAll(ds: Decls, fs: seq<D.Field>, xs: seq<V.Val>, ys: seq<V.Val>) {
    |fs| == |xs| == |ys| && forall i | 0 <= i < |xs| :: D.FilledField(ds.defaults, ds.dec, fs[i], xs[i], ys[i])
  }

  ghost function Filled(ds: Decls, fs: seq<D.Field>, xs: seq<V.Val>): (r: Option<seq<V.Val>>)
    ensures r.Some? ==> FilledAll(ds, fs, xs, r.value)
  {
    if exists ys: seq<V.Val> :: FilledAll(ds, fs, xs, ys) then
      var ys: seq<V.Val> :| FilledAll(ds, fs, xs, ys); Spec.Some(ys)
    else Spec.None
  }

  // What the checks of each site must report: the declared constraints, with the patterns as
  // declared, on the JSON of the value (for a value that was read, the JSON that was sent has
  // the same violations: Checks.SentReports).
  ghost function DeclaredChecks(ds: Decls): V.Checks {
    V.Declared(ds.sites, V.JsonView(ds.sites, ds.view), Regex.Declared(ds.parse), ds.open)
  }

  // An item of a JSON Lines body: the value its JSON means, with its defaults filled in, when it
  // has no violations. None: it ends the items.
  ghost function ItemMeaning(ds: Decls, d: OpDecl, j: Json): Option<V.Val> {
    var x := O.Meaning(ds.objects, ds.env, d.item, j);
    if x.None? then Spec.None
    else
      var f := Filled(ds, [D.Field(false, Spec.None, d.itemDefaults)], [View(ds.leaf, x.value)]);
      if f.None? || V.Findings(ds.checks, DeclaredChecks(ds), d.itemChecks, f.value[0], []) != [] then Spec.None
      else Spec.Some(f.value[0])
  }

  // What the application reads from a JSON Lines body, in order: the item of each line (an empty
  // line has none), up to the first line that has none or cannot be read, which ends them. n:
  // the lines before.
  ghost function SpecItems(ds: Decls, d: OpDecl, lines: seq<Line>, n: nat): seq<Yield>
    decreases |lines|
  {
    if |lines| == 0 then []
    else match lines[0]
      case Unread => [Fail(n + 1)]
      case Line(text, json) =>
        if text == "" then SpecItems(ds, d, lines[1..], n + 1)
        else
          var v := if json.Some? then ItemMeaning(ds, d, json.value) else Spec.None;
          if v.Some? then [Item(v.value)] + SpecItems(ds, d, lines[1..], n + 1) else [Fail(n + 1)]
  }

  // What the handler hands on between its steps: the fields of the request the application
  // gets, its violations, the items of a JSON Lines body, and for a response, its violations and
  // what a client reads from its body (None: nothing can be read).
  datatype Data = Data(values: seq<V.Val>, findings: seq<V.Finding>, items: seq<Yield>, responseFindings: seq<V.Finding>, read: Option<O.Val>)

  ghost function SpecData(ds: Decls, d: OpDecl, r: Request): Data {
    var xs := Inputs(ParamFields(ds, d, r), BodyMeaning(ds, d, r), d.op.body.Whole?);
    var ys := Filled(ds, d.fields, xs);
    var values := if ys.Some? then ys.value else xs;
    Data(
      values,
      V.MemberFindings(ds.checks, DeclaredChecks(ds), d.members, values, []),
      if d.op.body.Stream? then SpecItems(ds, d, r.stream, 0) else [],
      if r.reply.Response? then V.Findings(ds.checks, DeclaredChecks(ds), d.responseShape, View(ds.leaf, r.reply.value), []) else [],
      if r.reply.Response? then Spec.Some(O.Sent(ds.objects, true, d.response, r.reply.value)) else Spec.None)
  }

  // The outcome of each step, as HandlerSpec takes it.
  ghost function SpecWorld(ds: Decls, d: OpDecl, r: Request): H.World {
    var params := ParamFields(ds, d, r);
    var data := SpecData(ds, d, r);
    H.World(
      r.collect, r.validateResponses, r.auth, r.pathMatches, r.queryParses, Negotiated(d, r),
      seq(|params|, i requires 0 <= i < |params| => params[i].Some?),
      BodyMeaning(ds, d, r).Some?,
      Filled(ds, d.fields, Inputs(params, BodyMeaning(ds, d, r), d.op.body.Whole?)).Some? && data.findings == [],
      forall y <- data.items :: y.Item?,
      // A response of the operation has JSON: the contract of the application (Operation.Answerable).
      match r.reply
      case Failure => H.Error
      case NoResponse => H.NoResponse
      case Response(_, stream) => H.Response(data.responseFindings == [], stream, true))
  }

  // What happens, with the values.
  datatype Event =
    | NotFound
    | Unauthenticated
    | BadRequest(failures: seq<H.Failure>)
    | Invalid(findings: seq<V.Finding>)          // the request's violations, every one, in order
    | Called(values: seq<V.Val>, items: seq<Yield>) // the fields of the request the application gets,
                                                    // and the items it can read from a JSON Lines body
    | BadStream
    | Failed
    | InvalidResponse(findings: seq<V.Finding>)  // the response's violations
    | Written(read: Option<O.Val>)               // what a client reading the body gets
    | Streamed(validated: bool)
    | Broken

  function Lift(e: H.Event, data: Data): Event {
    match e
    case NotFound => NotFound
    case Unauthenticated => Unauthenticated
    case BadRequest(fs) => BadRequest(fs)
    case Invalid => Invalid(data.findings)
    case Called(_) => Called(data.values, data.items)
    case BadStream => BadStream
    case Failed => Failed
    case InvalidResponse => InvalidResponse(data.responseFindings)
    case Written => Written(data.read)
    case Streamed(v) => Streamed(v)
    case Broken => Broken
  }

  function LiftAll(es: seq<H.Event>, data: Data): (r: seq<Event>)
    ensures |r| == |es| && forall i | 0 <= i < |es| :: r[i] == Lift(es[i], data)
  {
    if |es| == 0 then [] else [Lift(es[0], data)] + LiftAll(es[1..], data)
  }

  // What happens for a request, in order, with the values.
  ghost function Expected(ds: Decls, d: OpDecl, r: Request): seq<Event>
    requires |d.op.params| == |d.params|
  {
    LiftAll(H.Expected(d.op, SpecWorld(ds, d, r)), SpecData(ds, d, r))
  }

  // ------------------------------------------------------------------ the generated handler

  // The generated code of an operation: UnmarshalJSON and MarshalJSON methods, ApplyDefaults
  // methods and the statements for the request's fields, ValidateWith methods with the
  // statements for the request's fields and for a response, and what the checks of each site
  // report.
  // steps: the steps of its handler, in order.
  datatype Code = Code(
    steps: seq<H.Step>,
    decoders: seq<O.Method>, encoders: seq<O.Method>,
    defaults: seq<D.Method>, fieldDefaults: seq<D.FieldStmt>, itemDefaults: seq<D.FieldStmt>,
    validators: seq<V.Method>, fieldChecks: seq<V.FieldStmt>, responseChecks: seq<V.Stmt>, itemChecks: seq<V.Stmt>,
    checks: V.Checks)

  // tsgo.DecodeHeaderValue and tsgo.DecodeHeaderArray, then the parameter's text codec.
  function GoParam(ds: Decls, p: ParamDecl, r: Request): P.Read<V.Val> {
    match p.source
    case HeaderValue(name) =>
      (match P.GoReadValue(r.headers(name))
       case Absent => P.Absent
       case Value(s) => Decoded(ds.text(p.codec, s))
       case Error => P.Error)
    case HeaderList(name) =>
      var ls := r.headers(name);
      if |ls| == 0 then P.Absent
      else var xs := Items(ds.text, p.codec, P.GoReadArray(ls)); if xs.Some? then P.Value(V.Array(xs.value)) else P.Error
    case Elsewhere(k) => r.elsewhere(k)
  }

  function GoParamFields(ds: Decls, d: OpDecl, r: Request): seq<Option<V.Val>> {
    seq(|d.params|, i requires 0 <= i < |d.params| => FieldOf(GoParam(ds, d.params[i], r), d.params[i].optional))
  }

  // tsgo.RequestContentType: an empty Content-Type is allowed only for an optional body without
  // bytes (ct is then "").
  predicate GoNegotiated(d: OpDecl, r: Request) {
    r.contentType.Allowed? || (d.bodyOptional && r.contentType.Untyped? && r.body.Empty?)
  }

  // The body step: nothing when ct is "" (an absent optional body); else tsgo.ReadBody, an error
  // for no bytes ("request body is required"), then the codec's Decode with the generated
  // UnmarshalJSON methods, into request.Body (a pointer when optional).
  function GoBody(ds: Decls, c: Code, d: OpDecl, r: Request): Option<V.Val> {
    if d.bodyOptional && r.contentType.Untyped? && r.body.Empty? then Spec.Some(V.Absent)
    else if r.body.Empty? || r.body.json.None? then Spec.None
    else
      var v := O.Decode(c.decoders, ds.env, d.body, r.body.json.value);
      if v.None? then Spec.None
      else Spec.Some(if d.bodyOptional then V.Present(View(ds.leaf, v.value)) else View(ds.leaf, v.value))
  }

  // The statements fs (with the ApplyDefaults methods ms) end on xs, with ys.
  ghost predicate Ends(ds: Decls, ms: seq<D.Method>, fs: seq<D.FieldStmt>, xs: seq<V.Val>, ys: seq<V.Val>) {
    exists fuel: nat :: D.RunFields(ms, ds.dec, fs, xs, fuel) == Spec.Some(ys)
  }

  // Running them. None: they do not end.
  ghost function GoApplied(ds: Decls, ms: seq<D.Method>, fs: seq<D.FieldStmt>, xs: seq<V.Val>): Option<seq<V.Val>> {
    if exists ys: seq<V.Val> :: Ends(ds, ms, fs, xs, ys) then var ys: seq<V.Val> :| Ends(ds, ms, fs, xs, ys); Spec.Some(ys)
    else Spec.None
  }

  // The prepare function that tsgo.RequestJSONL calls on each item: the generated defaults, then
  // the generated checks (an error when they report anything). The item is the codec's Decode,
  // with the generated UnmarshalJSON methods.
  ghost function GoItem(ds: Decls, c: Code, d: OpDecl, j: Json): Option<V.Val> {
    var x := O.Decode(c.decoders, ds.env, d.item, j);
    if x.None? then Spec.None
    else
      var f := GoApplied(ds, c.defaults, c.itemDefaults, [View(ds.leaf, x.value)]);
      if f.None? || |f.value| != 1 || V.Run(c.validators, c.checks, c.itemChecks, f.value[0], []) != [] then Spec.None
      else Spec.Some(f.value[0])
  }

  // The iterator of tsgo.RequestJSONL: for each line, an empty one is skipped; an item is
  // decoded and prepared, and yielded; the first failure (to read, decode or prepare) is
  // yielded as an error, and ends the iteration. The application's reads and finishRequest()
  // share it.
  ghost function GoItems(ds: Decls, c: Code, d: OpDecl, lines: seq<Line>, n: nat): seq<Yield>
    decreases |lines|
  {
    if |lines| == 0 then []
    else match lines[0]
      case Unread => [Fail(n + 1)]
      case Line(text, json) =>
        if text == "" then GoItems(ds, c, d, lines[1..], n + 1)
        else
          var v := if json.Some? then GoItem(ds, c, d, json.value) else Spec.None;
          if v.Some? then [Item(v.value)] + GoItems(ds, c, d, lines[1..], n + 1) else [Fail(n + 1)]
  }

  // The fields of the generated request struct (each parameter, then a Whole body) before the
  // handler sets any: zero values, which are unset.
  function Zero(d: OpDecl): seq<V.Val> {
    seq(|d.params| + (if d.op.body.Whole? then 1 else 0), _ => V.Absent)
  }

  // What a step does to the fields of the request struct. Bind(i): request.X = v (or &v when
  // optional) when the parameter has a value. DecodeBody: request.Body = v when the body was
  // read. ApplyDefaults: request.ApplyDefaults(). The other steps leave the fields as they are.
  // (When a step stops the handler, the fields are never used.)
  ghost function Put(ds: Decls, c: Code, d: OpDecl, r: Request, step: H.Step, fields: seq<V.Val>): seq<V.Val> {
    match step
    case Bind(i) =>
      if i < |d.params| && i < |fields| then
        (match GoParam(ds, d.params[i], r)
         case Value(x) => fields[i := if d.params[i].optional then V.Present(x) else x]
         case _ => fields)
      else fields
    case DecodeBody =>
      var b := GoBody(ds, c, d, r);
      if b.Some? && |d.params| < |fields| then fields[|d.params| := b.value] else fields
    case ApplyDefaults => var ys := GoApplied(ds, c.defaults, c.fieldDefaults, fields); if ys.Some? then ys.value else fields
    case _ => fields
  }

  // The fields after the steps, in order.
  ghost function Hold(ds: Decls, c: Code, d: OpDecl, r: Request, steps: seq<H.Step>, fields: seq<V.Val>): seq<V.Val>
    decreases |steps|
  {
    if |steps| == 0 then fields else Hold(ds, c, d, r, steps[1..], Put(ds, c, d, r, steps[0], fields))
  }

  // The steps before the first step s.
  function Before(steps: seq<H.Step>, s: H.Step): seq<H.Step> {
    if |steps| == 0 || steps[0] == s then [] else [steps[0]] + Before(steps[1..], s)
  }

  // What the handler hands on: the fields that request.Validate() checks and that the
  // application gets, as the steps before them leave them; the response's validation; and the
  // response's body as MarshalJSON writes it, read by a client.
  ghost function GoData(ds: Decls, c: Code, d: OpDecl, r: Request): Data {
    var checked := Hold(ds, c, d, r, Before(c.steps, H.Validate), Zero(d));
    var values := Hold(ds, c, d, r, Before(c.steps, H.Call), Zero(d));
    var written := if r.reply.Response? then O.Encode(c.encoders, ds.env, d.response, r.reply.value) else Spec.None;
    Data(
      values,
      V.RunFields(c.validators, c.checks, c.fieldChecks, checked, []),
      if d.op.body.Stream? then GoItems(ds, c, d, r.stream, 0) else [],
      if r.reply.Response? then V.Run(c.validators, c.checks, c.responseChecks, View(ds.leaf, r.reply.value), []) else [],
      if written.Some? then O.Meaning(ds.objects, ds.env, d.response, written.value) else Spec.None)
  }

  ghost function GoWorld(ds: Decls, c: Code, d: OpDecl, r: Request): H.World {
    var params := GoParamFields(ds, d, r);
    var data := GoData(ds, c, d, r);
    H.World(
      r.collect, r.validateResponses, r.auth, r.pathMatches, r.queryParses, GoNegotiated(d, r),
      seq(|params|, i requires 0 <= i < |params| => params[i].Some?),
      GoBody(ds, c, d, r).Some?,
      data.findings == [],
      forall y <- data.items :: y.Item?,
      match r.reply
      case Failure => H.Error
      case NoResponse => H.NoResponse
      case Response(v, stream) => H.Response(data.responseFindings == [], stream, O.Encode(c.encoders, ds.env, d.response, v).Some?))
  }
}
