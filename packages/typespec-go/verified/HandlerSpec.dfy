// What the HTTP handler of an operation must do, and what each step of a generated handler does.
//
// Trusted: this is the specification of Handler.dfy, and a model of the Go code that
// GoServerGenerator prints for each step, with tsgo.RequestFailures.
module HandlerSpec {
  import Spec

  type Option<T> = Spec.Option<T>

  // ------------------------------------------------------------------ operations

  // Where a parameter is read from.
  datatype Param =
    | Simple          // a path segment, a header or a cookie
    | Expansion       // a variable in a path expression: needs the operation's path expression
    | Query           // needs the parsed query string
    | ContentType     // the Content-Type header of a body: needs its negotiation

  datatype Body = NoBody | Whole | Stream // Stream: JSON Lines, read by the application

  datatype Op = Op(params: seq<Param>, body: Body, streamsResponse: bool)

  // ------------------------------------------------------------------ requests

  // The authentication of a request: whether the operation has security requirements, whether one
  // of them is NoAuth, and what the application's hook says (None: there is no hook).
  datatype Auth = Auth(required: bool, anonymous: bool, hook: Option<bool>)

  // h.authenticate lets the request through.
  predicate Authorized(a: Auth) {
    !a.required || (if a.hook.Some? then a.hook.value else a.anonymous)
  }

  // What the application returns: an error, a value that is no response of the operation, or one.
  // encodes: its body can be encoded (the generated Visit method encodes it before it writes
  // anything).
  datatype Reply = Error | NoResponse | Response(valid: bool, stream: bool, encodes: bool)

  // Everything the outcome of a request depends on. inputs[i]: parameter i is present if it is
  // required, and decodes. valid: the request with its defaults meets its constraints.
  datatype World = World(
    collect: bool,            // ServerOptions.CollectErrors
    validateResponses: bool,  // ServerOptions.ValidateResponses
    auth: Auth,
    pathMatches: bool, queryParses: bool, contentTypeAllowed: bool,
    inputs: seq<bool>, bodyDecodes: bool, valid: bool,
    streamDecodes: bool,      // the items the application read from a Stream body are valid
    reply: Reply)

  // ------------------------------------------------------------------ what must happen

  datatype Failure = BadQuery | BadContentType | BadParam(i: nat) | BadBody

  // The request the application gets.
  datatype Request = Request(params: set<nat>, body: bool, defaults: bool, validated: bool)

  datatype Event =
    | NotFound
    | Unauthenticated                    // RequestErrorHandler, 401
    | BadRequest(failures: seq<Failure>) // RequestErrorHandler; with CollectErrors, also the
                                         // constraint violations of the values that decoded
    | Invalid                            // RequestErrorHandler: constraint violations
    | Called(request: Request)           // the middlewares and the application run
    | BadStream                          // RequestErrorHandler: an invalid item of a Stream body
    | Failed                             // ResponseErrorHandler, before anything is written
    | InvalidResponse                    // ResponseErrorHandler
    | Written                            // the response is written
    | Streamed(validated: bool)          // the response is written item by item
    | Broken                             // a step ran before what it needs

  predicate Depends(p: Param, w: World) {
    (p.Query? ==> w.queryParses) && (p.ContentType? ==> w.contentTypeAllowed)
  }

  // Parameters that cannot be decoded. One that depends on a failed input is not a failure itself.
  function ParamFailures(op: Op, w: World, i: nat): seq<Failure>
    requires i <= |op.params| == |w.inputs|
    decreases |op.params| - i
  {
    if i == |op.params| then []
    else (if Depends(op.params[i], w) && !w.inputs[i] then [BadParam(i)] else []) + ParamFailures(op, w, i + 1)
  }

  // Every input that cannot be decoded, in the order they are read.
  function Failures(op: Op, w: World): seq<Failure>
    requires |op.params| == |w.inputs|
  {
    (if Query in op.params && !w.queryParses then [BadQuery] else [])
    + (if op.body != NoBody && !w.contentTypeAllowed then [BadContentType] else [])
    + ParamFailures(op, w, 0)
    + (if op.body.Whole? && w.contentTypeAllowed && !w.bodyDecodes then [BadBody] else [])
  }

  // {0, ..., n - 1}
  function UpTo(n: nat): set<nat> { if n == 0 then {} else UpTo(n - 1) + {n - 1} }

  function Complete(op: Op): Request { Request(UpTo(|op.params|), op.body != NoBody, true, true) }

  // What happens for a request, in order. Every case has exactly one answer.
  function Expected(op: Op, w: World): seq<Event>
    requires |op.params| == |w.inputs|
  {
    if !Authorized(w.auth) then [Unauthenticated]
    else if Expansion in op.params && !w.pathMatches then [NotFound]
    else if Failures(op, w) != [] then [BadRequest(if w.collect then Failures(op, w) else [Failures(op, w)[0]])]
    else if !w.valid then [Invalid]
    else [Called(Complete(op)), Answer(op, w)]
  }

  function Answer(op: Op, w: World): Event {
    if op.body.Stream? && !w.streamDecodes then BadStream
    else if !w.reply.Response? then Failed
    else if w.validateResponses && !w.reply.valid then InvalidResponse
    else if op.streamsResponse && w.reply.stream then Streamed(w.validateResponses)
    else if !w.reply.encodes then Failed
    else Written
  }

  // ------------------------------------------------------------------ the steps of a handler

  datatype Step =
    | Authenticate
    | LimitBody        // tsgo.LimitBody
    | MatchPath        // m := route.FindStringSubmatch(...)
    | ParseQuery       // q, queryErr := url.ParseQuery(...)
    | Negotiate        // ct, contentErr := tsgo.RequestContentType(...)
    | Bind(param: nat) // skipped, as a failed position, when the input it depends on failed
    | DecodeBody       // skipped when the negotiation failed
    | OpenStream       // tsgo.RequestJSONL: reads nothing yet
    | ApplyDefaults
    | Report           // if failures.Failed()
    | Validate
    | Call             // the handler, wrapped in the middlewares
    | FinishStream     // finishRequest()
    | CheckError
    | CheckResponse    // the result is a response of the operation
    | ValidateResponse // if ValidateResponses
    | StreamResponse   // visitStream, for responses that have it
    | WriteResponse

  datatype State = State(
    events: seq<Event>, done: bool,
    authenticated: bool, limited: bool, matched: bool, parsed: bool, negotiated: bool,
    failures: seq<Failure>, request: Request, called: bool, finished: bool, checked: bool, typed: bool)

  function Start(): State {
    State([], false, false, false, false, false, false, [], Request({}, false, false, false), false, false, false, false)
  }

  function Stop(st: State, e: Event): State { st.(events := st.events + [e], done := true) }

  // failures.Stop(err, ..., CollectErrors): the first failure ends the request, or is recorded.
  function Fail(st: State, w: World, f: Failure): State {
    if w.collect then st.(failures := st.failures + [f]) else Stop(st, BadRequest([f]))
  }

  // The Go code of a step. Broken: the code would not compile, or would panic, or would run
  // without the step that protects it.
  function Do(step: Step, op: Op, w: World, st: State): State
    requires |op.params| == |w.inputs|
  {
    match step
    case Authenticate => if Authorized(w.auth) then st.(authenticated := true) else Stop(st, Unauthenticated)
    case LimitBody => st.(limited := true)
    case MatchPath => if w.pathMatches then st.(matched := true) else Stop(st, NotFound)
    case ParseQuery => var s := st.(parsed := true); if w.queryParses then s else Fail(s, w, BadQuery)
    case Negotiate =>
      if !st.limited then Stop(st, Broken)
      else var s := st.(negotiated := true); if w.contentTypeAllowed then s else Fail(s, w, BadContentType)
    case Bind(i) =>
      if i >= |op.params| || !st.authenticated then Stop(st, Broken)
      else
        var p := op.params[i];
        if (p.Expansion? && !st.matched) || (p.Query? && !st.parsed) || (p.ContentType? && !st.negotiated) then Stop(st, Broken)
        else if !Depends(p, w) then st
        else if w.inputs[i] then st.(request := st.request.(params := st.request.params + {i}))
        else Fail(st, w, BadParam(i))
    case DecodeBody =>
      if !st.authenticated || !st.limited || !st.negotiated then Stop(st, Broken)
      else if !w.contentTypeAllowed then st
      else if w.bodyDecodes then st.(request := st.request.(body := true))
      else Fail(st, w, BadBody)
    case OpenStream =>
      if !st.authenticated || !st.limited || !st.negotiated then Stop(st, Broken)
      else st.(request := st.request.(body := true))
    case ApplyDefaults => st.(request := st.request.(defaults := true))
    case Report => if st.failures != [] then Stop(st, BadRequest(st.failures)) else st
    case Validate =>
      if !st.request.defaults then Stop(st, Broken)
      else if w.valid then st.(request := st.request.(validated := true))
      else Stop(st, Invalid)
    case Call => st.(events := st.events + [Called(st.request)], called := true)
    case FinishStream => if !st.called then Stop(st, Broken) else if w.streamDecodes then st.(finished := true) else Stop(st, BadStream)
    case CheckError => if !st.called then Stop(st, Broken) else if w.reply.Error? then Stop(st, Failed) else st.(checked := true)
    case CheckResponse => if !st.checked then Stop(st, Broken) else if w.reply.Response? then st.(typed := true) else Stop(st, Failed)
    case ValidateResponse =>
      if !st.typed then Stop(st, Broken)
      else if w.validateResponses && w.reply.Response? && !w.reply.valid then Stop(st, InvalidResponse)
      else st
    case StreamResponse =>
      if !st.typed then Stop(st, Broken)
      else if w.reply.Response? && w.reply.stream then Stop(st, Streamed(w.validateResponses))
      else st
    case WriteResponse =>
      if !st.typed then Stop(st, Broken)
      else if w.reply.Response? && !w.reply.encodes then Stop(st, Failed)
      else Stop(st, Written)
  }

  function Run(steps: seq<Step>, op: Op, w: World, st: State): State
    requires |op.params| == |w.inputs|
    decreases |steps|
  {
    if st.done || |steps| == 0 then st else Run(steps[1..], op, w, Do(steps[0], op, w, st))
  }
}
