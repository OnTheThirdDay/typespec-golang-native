// The routing of a whole generated server, from the URI templates of its operations to the
// operation that answers a request.
//
// Routes.PlanCorrect assumes that the test of each operation is consistent with its ServeMux
// pattern (RouteSpec.Consistent). Here the tests are the ones the server generator prints
// (GoServerGenerator.routeTest in src/server.ts): tsgo.MatchesRoute with the pattern for a plain
// template, the regular expression of the template for the others. ServerRoutes proves the
// assumption for them, so it states routing with no assumption about the tests.
//
// Trusted: the definition of PathTest, which must match routeTest, and the models it uses
// (TemplateSpec.MuxPath for ServeMux, UriSpec.Reads for the regular expression).
module Server {
  import Spec
  import opened RouteSpec
  import Routes
  import Uris
  import UriSpec
  import Templates
  import TemplateSpec

  // An operation as the generator sees it: its method, the path of its URI template, the
  // variables with a prefix modifier, and the number of its further conditions (literal query
  // values, and the Accept and Content-Type that tell operations sharing a route apart).
  datatype OpDecl = OpDecl(verb: Verb, es: seq<UriSpec.Elem>, prefixed: set<nat>, conditions: nat)

  // The generator refuses, with a diagnostic, an operation that does not meet this.
  predicate Planned(d: OpDecl) {
    Templates.NoEmptyLit(d.es) && Uris.Plan(d.es).Some? && Templates.TemplateOf(d.es, d.prefixed).Some?
  }

  function OpOf(d: OpDecl): Op
    requires Planned(d)
  {
    Op(d.verb, Templates.TemplateOf(d.es, d.prefixed).value, d.conditions)
  }

  function OpsOf(ds: seq<OpDecl>): seq<Op>
    requires forall d <- ds :: Planned(d)
  {
    seq(|ds|, i requires 0 <= i < |ds| => OpOf(ds[i]))
  }

  // The test of the path of an operation in the generated dispatcher, on the escaped path raw,
  // which ServeMux reads as path.
  ghost predicate PathTest(d: OpDecl, raw: string, path: Path)
    requires Planned(d)
  {
    var t := Templates.TemplateOf(d.es, d.prefixed).value;
    if IsPlain(t) then Matches(PatternOf(t), path)
    else exists texts :: UriSpec.Reads(Uris.Plan(d.es).value, raw, texts)
  }

  // Which operations the dispatcher accepts. ok(i): the request meets the further conditions of
  // operation i, which the dispatcher tests only when it has some.
  ghost predicate Accepts(ds: seq<OpDecl>, raw: string, path: Path, ok: nat -> bool, i: nat)
    requires forall d <- ds :: Planned(d)
  {
    i < |ds| && (assert ds[i] in ds; PathTest(ds[i], raw, path)) && (ds[i].conditions == 0 || ok(i))
  }

  ghost function Acc(ds: seq<OpDecl>, raw: string, path: Path, ok: nat -> bool): Acceptance
    requires forall d <- ds :: Planned(d)
  {
    (i: nat) => Accepts(ds, raw, path, ok, i)
  }

  // What the handler of route k runs: the only operation of a direct route, untested; else the
  // first operation that accepts the request.
  ghost function Runs(ops: seq<Op>, r: Route, acc: Acceptance): Spec.Option<nat> {
    if Routes.Direct(ops, r) then Spec.Some(r.ops[0]) else FirstAccepted(r.ops, acc)
  }

  lemma TestsConsistent(ds: seq<OpDecl>, raw: string, path: Path, ok: nat -> bool, verb: Verb)
    requires forall d <- ds :: Planned(d)
    requires TemplateSpec.MuxPath(raw) == Spec.Some(path) && TemplateSpec.NoSlashSegment(raw)
    ensures Consistent(OpsOf(ds), Request(verb, path), Acc(ds, raw, path, ok))
  {
    var ops := OpsOf(ds);
    var acc := Acc(ds, raw, path, ok);
    forall i: nat | i < |ops|
      ensures acc(i) ==> Matches(PatternOf(ops[i].template), path)
      ensures Exact(ops[i]) && Matches(PatternOf(ops[i].template), path) ==> acc(i)
    {
      assert ds[i] in ds;
      var d := ds[i];
      var t := Templates.TemplateOf(d.es, d.prefixed).value;
      assert ops[i].template == t;
      assert acc(i) == Accepts(ds, raw, path, ok, i);
      if Accepts(ds, raw, path, ok, i) {
        assert PathTest(d, raw, path);
        if !IsPlain(t) {
          assert exists texts :: UriSpec.Reads(Uris.Plan(d.es).value, raw, texts);
          var texts :| UriSpec.Reads(Uris.Plan(d.es).value, raw, texts);
          Templates.AcceptsOnlyPattern(d.es, d.prefixed, raw, texts, path);
        }
      }
      if Exact(ops[i]) && Matches(PatternOf(t), path) {
        assert IsPlain(t) && d.conditions == 0;
        assert PathTest(d, raw, path);
        assert Accepts(ds, raw, path, ok, i);
      }
    }
  }

  // For every server the generator plans and every request that reaches routing (ServeMux read
  // its path, and tsgo.Routable let it through):
  //  - the handler of the route ServeMux picks runs the operation that must answer: the preferred
  //    one of those that accept the request, or none;
  //  - a request that some operation accepts reaches a route, and is not redirected.
  lemma ServerRoutes(ds: seq<OpDecl>, verb: Verb, raw: string, path: Path, ok: nat -> bool)
    requires forall d <- ds :: Planned(d)
    requires Routes.Plan(OpsOf(ds)).Some?
    requires TemplateSpec.MuxPath(raw) == Spec.Some(path) && TemplateSpec.NoSlashSegment(raw)
    ensures var ops := OpsOf(ds);
            var routes := Routes.Plan(ops).value;
            var req := Request(verb, path);
            var acc := Acc(ds, raw, path, ok);
            && (forall k: nat | Picks(routes, req, k) :: MustAnswer(ops, req, acc, Runs(ops, routes[k], acc)))
            && ((exists i: nat :: Candidate(ops, req, acc, i)) ==> (exists k: nat :: Picks(routes, req, k)) && !Redirects(routes, req))
  {
    var ops := OpsOf(ds);
    var routes := Routes.Plan(ops).value;
    var req := Request(verb, path);
    var acc := Acc(ds, raw, path, ok);
    TestsConsistent(ds, raw, path, ok, verb);
    Routes.PlanCorrect(ops, req, acc);
    forall k: nat | Picks(routes, req, k) ensures MustAnswer(ops, req, acc, Runs(ops, routes[k], acc)) {
      RunsFirst(ops, routes[k], req, acc);
    }
  }

  // The handler runs what a dispatcher that tests every operation would run.
  lemma RunsFirst(ops: seq<Op>, r: Route, req: Request, acc: Acceptance)
    requires Answers(r, req) && Consistent(ops, req, acc)
    ensures Runs(ops, r, acc) == FirstAccepted(r.ops, acc)
  {
    if Routes.Direct(ops, r) {
      Routes.DirectCorrect(ops, r, req, acc);
    }
  }
}
