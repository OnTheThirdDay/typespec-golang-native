// The steps of a generated HTTP handler (Plan), and the proof that they do what HandlerSpec
// demands (HandlerCorrect). What follows from it in plain words: ProtectedFirst, OnlyGoodRequests,
// GoodRequestsAreServed, OneAnswer, ResponsesAreValidated.
module Handler {
  import Spec
  import opened HandlerSpec

  function Binds(n: nat, from: nat): seq<Step>
    requires from <= n
    ensures |Binds(n, from)| == n - from
    decreases n - from
  {
    if from == n then [] else [Bind(from)] + Binds(n, from + 1)
  }

  function Reading(op: Op): seq<Step> {
    [Authenticate, LimitBody]
    + (if Expansion in op.params then [MatchPath] else [])
    + (if Query in op.params then [ParseQuery] else [])
    + (if op.body != NoBody then [Negotiate] else [])
  }

  function Calling(op: Op): seq<Step> { [Call] + (if op.body.Stream? then [FinishStream] else []) }

  function Reply(op: Op): seq<Step> { Calling(op) + Checks + Writing(op) }

  function ReadBody(op: Op): seq<Step> {
    match op.body
    case NoBody => []
    case Whole => [DecodeBody]
    case Stream => [OpenStream]
  }

  // ContentType parameters depend on the negotiation of a body.
  predicate WellFormed(op: Op) { ContentType in op.params ==> op.body != NoBody }

  function Plan(op: Op): seq<Step> {
    Reading(op) + Binds(|op.params|, 0) + ReadBody(op) + [ApplyDefaults, Report, Validate] + Reply(op)
  }

  // ------------------------------------------------------------------ the proof

  lemma RunConcat(a: seq<Step>, b: seq<Step>, op: Op, w: World, st: State)
    requires |op.params| == |w.inputs|
    ensures Run(a + b, op, w, st) == Run(b, op, w, Run(a, op, w, st))
    decreases |a|
  {
    if |a| == 0 { assert a + b == b; }
    else if st.done {}
    else {
      assert (a + b)[0] == a[0] && (a + b)[1..] == a[1..] + b;
      RunConcat(a[1..], b, op, w, Do(a[0], op, w, st));
    }
  }

  lemma Run1(a: Step, op: Op, w: World, st: State)
    requires |op.params| == |w.inputs|
    ensures Run([a], op, w, st) == if st.done then st else Do(a, op, w, st)
  {
    if !st.done { assert [a][1..] == []; assert Run([], op, w, Do(a, op, w, st)) == Do(a, op, w, st); }
  }

  // st after some inputs were read, with failures fs so far.
  ghost predicate After(st: State, w: World, fs: seq<Failure>) {
    if fs == [] then !st.done && st.events == [] && st.failures == []
    else if w.collect then !st.done && st.events == [] && st.failures == fs
    else st.done && st.events == [BadRequest([fs[0]])]
  }

  ghost predicate Ready(st: State, op: Op) {
    st.authenticated && st.limited && !st.called
    && (Expansion in op.params ==> st.matched) && (Query in op.params ==> st.parsed) && (op.body != NoBody ==> st.negotiated)
  }

  // One more input: it failed with f, or (None) did not.
  lemma FailAfter(st: State, w: World, fs: seq<Failure>, f: Failure)
    requires After(st, w, fs)
    ensures !st.done ==> After(Fail(st, w, f), w, fs + [f])
    ensures st.done ==> After(st, w, fs + [f])
  {
    if fs != [] { assert (fs + [f])[0] == fs[0]; }
  }

  // Before the parameters.
  function Early(op: Op, w: World): seq<Failure> {
    (if Query in op.params && !w.queryParses then [BadQuery] else [])
    + (if op.body != NoBody && !w.contentTypeAllowed then [BadContentType] else [])
  }

  lemma ReadingCorrect(op: Op, w: World)
    requires |op.params| == |w.inputs|
    ensures var st := Run(Reading(op), op, w, Start());
      if !Authorized(w.auth) then st.done && st.events == [Unauthenticated]
      else if Expansion in op.params && !w.pathMatches then st.done && st.events == [NotFound]
      else After(st, w, Early(op, w)) && (!st.done ==> Ready(st, op) && st.request == Request({}, false, false, false))
  {
    var a, b, c, d := [Authenticate, LimitBody], if Expansion in op.params then [MatchPath] else [],
      if Query in op.params then [ParseQuery] else [], if op.body != NoBody then [Negotiate] else [];
    var s0 := Start();
    assert a == [Authenticate] + [LimitBody];
    RunConcat([Authenticate], [LimitBody], op, w, s0);
    Run1(Authenticate, op, w, s0);
    var s1 := Run([Authenticate], op, w, s0);
    Run1(LimitBody, op, w, s1);
    var s2 := Run(a, op, w, s0);
    RunConcat(a, b, op, w, s0);
    Run1(MatchPath, op, w, s2);
    var s3 := Run(b, op, w, s2);
    RunConcat(a + b, c, op, w, s0);
    Run1(ParseQuery, op, w, s3);
    var s4 := Run(c, op, w, s3);
    RunConcat(a + b + c, d, op, w, s0);
    Run1(Negotiate, op, w, s4);
  }

  lemma BindsCorrect(op: Op, w: World, i: nat, st: State, fs: seq<Failure>)
    requires |op.params| == |w.inputs| && i <= |op.params| && WellFormed(op)
    requires After(st, w, fs)
    requires Query in op.params && !w.queryParses ==> fs != []
    requires op.body != NoBody && !w.contentTypeAllowed ==> fs != []
    requires !st.done ==> Ready(st, op) && !st.request.body && !st.request.defaults && !st.request.validated
    requires fs == [] ==> st.request.params == UpTo(i)
    ensures var r := Run(Binds(|op.params|, i), op, w, st);
      && After(r, w, fs + ParamFailures(op, w, i))
      && (!r.done ==> Ready(r, op) && !r.request.body && !r.request.defaults && !r.request.validated)
      && (fs + ParamFailures(op, w, i) == [] ==> r.request.params == UpTo(|op.params|))
    decreases |op.params| - i
  {
    var more := ParamFailures(op, w, i);
    if i == |op.params| { assert fs + more == fs; return; }
    assert op.params[i] in op.params;
    var f := if Depends(op.params[i], w) && !w.inputs[i] then [BadParam(i)] else [];
    var rest := ParamFailures(op, w, i + 1);
    assert fs + more == (fs + f) + rest;
    if st.done {
      assert (fs + more)[0] == fs[0];
      return;
    }
    var next := Do(Bind(i), op, w, st);
    assert Binds(|op.params|, i)[1..] == Binds(|op.params|, i + 1);
    if f != [] { FailAfter(st, w, fs, BadParam(i)); } else { assert fs + f == fs; }
    BindsCorrect(op, w, i + 1, next, fs + f);
  }

  lemma BodyCorrect(op: Op, w: World, st: State, fs: seq<Failure>)
    requires |op.params| == |w.inputs|
    requires After(st, w, fs)
    requires op.body != NoBody && !w.contentTypeAllowed ==> fs != []
    requires !st.done ==> Ready(st, op) && !st.request.body && !st.request.defaults && !st.request.validated
    ensures var r := Run(ReadBody(op), op, w, st);
      var all := fs + (if op.body.Whole? && w.contentTypeAllowed && !w.bodyDecodes then [BadBody] else []);
      && After(r, w, all)
      && (!r.done ==> Ready(r, op) && !r.request.defaults && !r.request.validated)
      && (all == [] ==> r.request == st.request.(body := op.body != NoBody))
  {
    Run1(DecodeBody, op, w, st);
    Run1(OpenStream, op, w, st);
    FailAfter(st, w, fs, BadBody);
    assert fs + [] == fs;
  }

  const Checks: seq<Step> := [CheckError, CheckResponse, ValidateResponse]

  // What the checks of the application's reply answer (None: the response can be written).
  function CheckAnswer(w: World): Option<Event> {
    if !w.reply.Response? then Spec.Some(Failed)
    else if w.validateResponses && !w.reply.valid then Spec.Some(InvalidResponse)
    else Spec.None
  }

  lemma ChecksCorrect(op: Op, w: World, st: State)
    requires |op.params| == |w.inputs| && !st.done && st.called
    ensures var r := Run(Checks, op, w, st);
      if CheckAnswer(w).Some? then r.done && r.events == st.events + [CheckAnswer(w).value]
      else !r.done && r.typed && r.events == st.events
  {
    assert Checks == [CheckError] + ([CheckResponse] + [ValidateResponse]);
    RunConcat([CheckError], [CheckResponse] + [ValidateResponse], op, w, st);
    Run1(CheckError, op, w, st);
    var s1 := Run([CheckError], op, w, st);
    RunConcat([CheckResponse], [ValidateResponse], op, w, s1);
    Run1(CheckResponse, op, w, s1);
    Run1(ValidateResponse, op, w, Run([CheckResponse], op, w, s1));
  }

  function Writing(op: Op): seq<Step> { (if op.streamsResponse then [StreamResponse] else []) + [WriteResponse] }

  lemma WritingCorrect(op: Op, w: World, st: State)
    requires |op.params| == |w.inputs| && !st.done && st.typed && w.reply.Response?
    ensures Run(Writing(op), op, w, st).events
      == st.events + [if op.streamsResponse && w.reply.stream then Streamed(w.validateResponses) else if !w.reply.encodes then Failed else Written]
  {
    var a := if op.streamsResponse then [StreamResponse] else [];
    RunConcat(a, [WriteResponse], op, w, st);
    Run1(StreamResponse, op, w, st);
    Run1(WriteResponse, op, w, Run(a, op, w, st));
  }

  lemma CallCorrect(op: Op, w: World, st: State)
    requires |op.params| == |w.inputs| && !st.done
    ensures var r := Run(Calling(op), op, w, st);
      if op.body.Stream? && !w.streamDecodes then r.done && r.events == st.events + [Called(st.request), BadStream]
      else !r.done && r.called && r.events == st.events + [Called(st.request)]
  {
    var a := if op.body.Stream? then [FinishStream] else [];
    RunConcat([Call], a, op, w, st);
    Run1(Call, op, w, st);
    var s1 := Run([Call], op, w, st);
    assert s1.called && !s1.done;
    Run1(FinishStream, op, w, s1);
    assert st.events + [Called(st.request)] + [BadStream] == st.events + [Called(st.request), BadStream];
  }

  lemma ReplyCorrect(op: Op, w: World, st: State)
    requires |op.params| == |w.inputs| && !st.done
    ensures Run(Reply(op), op, w, st).events == st.events + [Called(st.request), Answer(op, w)]
  {
    var s1 := Run(Calling(op), op, w, st);
    RunConcat(Calling(op), Checks, op, w, st);
    RunConcat(Calling(op) + Checks, Writing(op), op, w, st);
    CallCorrect(op, w, st);
    if !s1.done {
      ChecksCorrect(op, w, s1);
      var s2 := Run(Checks, op, w, s1);
      if !s2.done { WritingCorrect(op, w, s2); }
    }
  }

  // For every operation and every request, the handler does exactly what HandlerSpec.Expected says.
  lemma HandlerCorrect(op: Op, w: World)
    requires |op.params| == |w.inputs| && WellFormed(op)
    ensures Run(Plan(op), op, w, Start()).events == Expected(op, w)
  {
    var a, b, c, d, e := Reading(op), Binds(|op.params|, 0), ReadBody(op), [ApplyDefaults, Report, Validate], Reply(op);
    var s0 := Start();
    var s1 := Run(a, op, w, s0);
    ReadingCorrect(op, w);
    RunConcat(a, b, op, w, s0);
    RunConcat(a + b, c, op, w, s0);
    RunConcat(a + b + c, d, op, w, s0);
    RunConcat(a + b + c + d, e, op, w, s0);
    assert Plan(op) == a + b + c + d + e;
    if !Authorized(w.auth) || (Expansion in op.params && !w.pathMatches) { return; }
    var early := Early(op, w);
    BindsCorrect(op, w, 0, s1, early);
    var s2 := Run(b, op, w, s1);
    var mid := early + ParamFailures(op, w, 0);
    BodyCorrect(op, w, s2, mid);
    var s3 := Run(c, op, w, s2);
    var all := Failures(op, w);
    assert all == mid + (if op.body.Whole? && w.contentTypeAllowed && !w.bodyDecodes then [BadBody] else []);
    assert d == [ApplyDefaults] + [Report] + [Validate];
    RunConcat([ApplyDefaults] + [Report], [Validate], op, w, s3);
    RunConcat([ApplyDefaults], [Report], op, w, s3);
    Run1(ApplyDefaults, op, w, s3);
    var s4 := Run([ApplyDefaults], op, w, s3);
    Run1(Report, op, w, s4);
    var s5 := Run([Report], op, w, s4);
    Run1(Validate, op, w, s5);
    var s6 := Run(d, op, w, s3);
    if all == [] {
      assert mid == [] && early == [];
      if w.valid {
        assert s6.request == Complete(op);
        ReplyCorrect(op, w, s6);
        assert [] + [Called(s6.request), Answer(op, w)] == Expected(op, w);
      }
    }
  }

  // ------------------------------------------------------------------ in plain words

  ghost function Events(op: Op, w: World): seq<Event>
    requires |op.params| == |w.inputs|
  {
    Run(Plan(op), op, w, Start()).events
  }

  // Without authentication nothing else happens: no input is reported, the application never runs.
  lemma ProtectedFirst(op: Op, w: World)
    requires |op.params| == |w.inputs| && WellFormed(op)
    requires w.auth.required && w.auth.hook != Spec.Some(true) && !(w.auth.hook.None? && w.auth.anonymous)
    ensures Events(op, w) == [Unauthenticated]
  {
    HandlerCorrect(op, w);
  }

  // The application only gets authorized requests whose inputs all decoded, with their defaults
  // applied before they were found valid.
  lemma OnlyGoodRequests(op: Op, w: World, i: nat)
    requires |op.params| == |w.inputs| && WellFormed(op)
    requires i < |Events(op, w)| && Events(op, w)[i].Called?
    ensures Authorized(w.auth) && w.valid && Failures(op, w) == []
    ensures Events(op, w)[i].request == Complete(op)
  {
    HandlerCorrect(op, w);
  }

  lemma GoodRequestsAreServed(op: Op, w: World)
    requires |op.params| == |w.inputs| && WellFormed(op)
    requires Authorized(w.auth) && w.valid && Failures(op, w) == [] && w.pathMatches
    ensures |Events(op, w)| == 2 && Events(op, w)[0] == Called(Complete(op))
  {
    HandlerCorrect(op, w);
  }

  // Every request gets exactly one answer, and it comes last.
  lemma OneAnswer(op: Op, w: World)
    requires |op.params| == |w.inputs| && WellFormed(op)
    ensures |Events(op, w)| > 0 && forall i | 0 <= i < |Events(op, w)| ::
      Events(op, w)[i] != Broken && (Events(op, w)[i].Called? <==> i < |Events(op, w)| - 1)
  {
    HandlerCorrect(op, w);
  }

  // With ValidateResponses, an invalid response is not written, and a stream checks its items.
  lemma ResponsesAreValidated(op: Op, w: World)
    requires |op.params| == |w.inputs| && WellFormed(op)
    requires w.validateResponses
    ensures Written in Events(op, w) ==> w.reply.Response? && w.reply.valid
    ensures Streamed(false) !in Events(op, w)
  {
    HandlerCorrect(op, w);
  }

  // A response whose body cannot be encoded is never written: once the application has run, the
  // request ends at an error handler (Failed, or before it InvalidResponse or BadStream).
  lemma EncodingFailuresHandled(op: Op, w: World)
    requires |op.params| == |w.inputs| && WellFormed(op)
    requires w.reply.Response? && !w.reply.encodes && !(op.streamsResponse && w.reply.stream)
    ensures Written !in Events(op, w)
    ensures |Events(op, w)| > 0
    ensures (exists i | 0 <= i < |Events(op, w)| :: Events(op, w)[i].Called?) ==>
              Events(op, w)[|Events(op, w)| - 1] in {Failed, InvalidResponse, BadStream}
  {
    HandlerCorrect(op, w);
  }
}
