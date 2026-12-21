// What routing means: which operation must answer a request, and how net/http's ServeMux picks
// among registered patterns.
//
// Trusted: this is the specification of Routes.dfy, with the model of http.ServeMux. The model
// follows the documentation of net/http (Patterns, Precedence, Conflicts) and is compared with
// ServeMux itself by test/routes.test.ts.
module RouteSpec {
  import Spec

  // ------------------------------------------------------------------ paths and patterns

  // A request path: its segments, unescaped. "/a/b" is ["a", "b"], "/a/" is ["a", ""] and "/"
  // is [""]. No segment is "/": ServeMux reads a segment "%2F" as a trailing slash, and the
  // generated server answers 404 for such a path before any operation (tsgo.Routable;
  // TemplateSpec.MuxSegment).
  type Path = seq<string>

  // A segment of a ServeMux pattern: literal text ("{$}", the end of a path with a trailing
  // slash, is Lit("")), {x}, or a final {x...}.
  datatype Seg = Lit(s: string) | Wild | Rest

  type Pattern = seq<Seg>

  predicate WfPattern(p: Pattern) {
    forall i | 0 <= i < |p| :: p[i].Rest? ==> i == |p| - 1
  }

  // {x} matches one non-empty segment; {x...} matches the rest of the path, a lone trailing
  // slash included.
  predicate Matches(p: Pattern, path: Path) {
    if |p| == 0 then |path| == 0
    else if |path| == 0 then false
    else match p[0]
      case Rest => true
      case Wild => path[0] != "" && Matches(p[1..], path[1..])
      case Lit(s) => path[0] == s && Matches(p[1..], path[1..])
  }

  // ------------------------------------------------------------------ operations

  datatype Verb = Get | Head | Other(name: string)

  // A segment of an operation's URI template.
  datatype TSeg =
    | TLit(s: string)                    // literal text
    | TVar                               // {x}: one non-empty segment
    | TRest                              // a final {+x}: the rest of the path
    | TMixed(literals: nat, spans: bool) // anything else ({x}.json, {/x*}, an optional {x}):
                                         // the length of its literal text, and whether it can
                                         // match several segments

  type Template = seq<TSeg>

  // template: the path of the URI template. conditions: the number of further conditions the
  // operation puts on requests (literal query parameters, the Accept and Content-Type that tell
  // operations sharing a route apart); 0 when every request matching the path is accepted.
  datatype Op = Op(verb: Verb, template: Template, conditions: nat)

  // The most specific ServeMux pattern that matches every path of a template: up to the first
  // segment that ServeMux cannot express.
  function PatternOf(t: Template): Pattern {
    if |t| == 0 then []
    else match t[0]
      case TLit(s) => [Lit(s)] + PatternOf(t[1..])
      case TVar => [Wild] + PatternOf(t[1..])
      case TRest => [Rest]
      case TMixed(_, _) => [Rest]
  }

  predicate IsPlain(t: Template) {
    forall i | 0 <= i < |t| :: !t[i].TMixed?
  }

  // The operation accepts exactly the requests matching its pattern.
  predicate Exact(o: Op) { IsPlain(o.template) && o.conditions == 0 }

  // ------------------------------------------------------------------ which operation answers

  // Precedence between the operations of one verb whose templates match the same path. At the
  // first segment where they differ, in this order: literal text; partly literal text (more
  // text first); a variable; an expression without text; the rest of the path. (OpenAPI:
  // concrete paths before templated ones.) Then the operation with more conditions, then the
  // one declared first.
  function SegKey(s: TSeg): (int, int) {
    match s
    case TLit(_) => (0, 0)
    case TMixed(n, spans) => if n > 0 then (1, (if spans then 1 else 0) - 2 * n) else (3, if spans then 1 else 0)
    case TVar => (2, 0)
    case TRest => (4, 0)
  }

  predicate PairLess(a: (int, int), b: (int, int)) { a.0 < b.0 || (a.0 == b.0 && a.1 < b.1) }

  predicate TemplateLess(a: Template, b: Template) {
    if |b| == 0 then false
    else if |a| == 0 then true
    else if SegKey(a[0]) == SegKey(b[0]) then TemplateLess(a[1..], b[1..])
    else PairLess(SegKey(a[0]), SegKey(b[0]))
  }

  predicate Precedes(ops: seq<Op>, i: nat, j: nat)
    requires i < |ops| && j < |ops|
  {
    var a := ops[i];
    var b := ops[j];
    if TemplateLess(a.template, b.template) then true
    else if TemplateLess(b.template, a.template) then false
    else if a.conditions != b.conditions then a.conditions > b.conditions
    else i < j
  }

  datatype Request = Request(verb: Verb, path: Path)

  // A verb answers requests of the same method; GET also answers HEAD, as in net/http.
  predicate VerbAnswers(verb: Verb, requested: Verb) {
    verb == requested || (verb.Get? && requested.Head?)
  }

  // Which operations accept a given request, besides its method: their template matches its
  // path and their conditions hold.
  type Acceptance = nat -> bool

  // What is assumed of the acceptance tests of generated code (tsgo.MatchesRoute for plain
  // templates, the compiled template regex for others): they accept only paths matching the
  // pattern, and an exact operation's test accepts all of them.
  ghost predicate Consistent(ops: seq<Op>, req: Request, acc: Acceptance) {
    forall i: nat | i < |ops| ::
      && (acc(i) ==> Matches(PatternOf(ops[i].template), req.path))
      && (Exact(ops[i]) && Matches(PatternOf(ops[i].template), req.path) ==> acc(i))
  }

  predicate Candidate(ops: seq<Op>, req: Request, acc: Acceptance, i: nat) {
    i < |ops| && VerbAnswers(ops[i].verb, req.verb) && acc(i)
  }

  // i answers req rather than j: an operation declared with the request's method before a GET
  // answering HEAD, then by precedence.
  predicate Preferred(ops: seq<Op>, req: Request, i: nat, j: nat)
    requires i < |ops| && j < |ops|
  {
    if ops[i].verb != ops[j].verb then ops[i].verb == req.verb else Precedes(ops, i, j)
  }

  // The specification of routing: r is the preferred operation that accepts the request, or
  // None when none does.
  ghost predicate MustAnswer(ops: seq<Op>, req: Request, acc: Acceptance, r: Spec.Option<nat>) {
    match r
    case None => forall i: nat | i < |ops| :: !Candidate(ops, req, acc, i)
    case Some(k) =>
      && Candidate(ops, req, acc, k)
      && forall i: nat | i < |ops| && i != k && Candidate(ops, req, acc, i) :: Preferred(ops, req, k, i)
  }

  // ------------------------------------------------------------------ http.ServeMux

  // A registered pattern "VERB /pattern", whose handler tries the operations ops in order and
  // runs the first that accepts the request.
  datatype Route = Route(verb: Verb, pattern: Pattern, ops: seq<nat>)

  predicate Answers(r: Route, req: Request) {
    VerbAnswers(r.verb, req.verb) && Matches(r.pattern, req.path)
  }

  // Every request r answers, q answers too.
  ghost predicate Subsumes(q: Route, r: Route) {
    forall req: Request :: Answers(r, req) ==> Answers(q, req)
  }

  // ServeMux panics when two patterns match a common request and neither is more specific
  // (equal patterns included).
  ghost predicate Conflict(q: Route, r: Route) {
    (exists req: Request :: Answers(q, req) && Answers(r, req)) && (Subsumes(q, r) <==> Subsumes(r, q))
  }

  // ServeMux runs the most specific pattern that matches the request.
  ghost predicate Picks(routes: seq<Route>, req: Request, k: nat) {
    && k < |routes| && Answers(routes[k], req)
    && forall j: nat | j < |routes| && j != k && Answers(routes[j], req) :: Subsumes(routes[j], routes[k])
  }

  predicate EndsInRest(p: Pattern) { |p| > 0 && p[|p| - 1].Rest? }

  // ServeMux redirects a path without a trailing slash to the path with one when only a {x...}
  // pattern (or none) matches the first and the second has an exact match: a pattern ending in
  // {$}, or one whose {x...} matches nothing but the slash.
  ghost predicate Redirects(routes: seq<Route>, req: Request) {
    && |req.path| > 0 && req.path[|req.path| - 1] != ""
    && (forall k: nat | Picks(routes, req, k) :: EndsInRest(routes[k].pattern))
    && exists k: nat :: Picks(routes, WithSlash(req), k) && (EndsInRest(routes[k].pattern) ==> |routes[k].pattern| == |req.path| + 1)
  }

  function WithSlash(req: Request): Request { Request(req.verb, req.path + [""]) }

  function FirstAccepted(l: seq<nat>, acc: Acceptance): Spec.Option<nat> {
    if |l| == 0 then Spec.None else if acc(l[0]) then Spec.Some(l[0]) else FirstAccepted(l[1..], acc)
  }
}
