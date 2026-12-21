// The whole of an operation, from the raw request to the answer (OperationCorrect): the code the
// proven generators emit for an operation (Emit), run in the steps of the generated handler, does
// exactly what OperationSpec.Expected says, with the values. It joins Handler.HandlerCorrect with
// the proofs of each step: Params.ListCorrect (list headers), Objects.DecodeCorrect (the body),
// Defaults.MemberCorrect (defaults), Validate.MembersCorrect and Validate.ValueCorrect with
// Checks.PrintedFaithful (the checks of the request and of a response, with the patterns as
// declared), and Objects.ResponseCorrect (what a client reads from a response).
//
// What follows from it in plain words: ApplicationGetsMeanings, RefusedForEveryViolation,
// ClientReadsReply.
module Operation {
  import Spec
  import GoModel
  import RegexSpec
  import H = HandlerSpec
  import Handler
  import P = ParamSpec
  import Params
  import O = ObjectSpec
  import Objects
  import D = DefaultsSpec
  import Defaults
  import V = ValidateSpec
  import Validate
  import Regex
  import Checks
  import opened OperationSpec

  // ------------------------------------------------------------------ the generated code

  function FieldStmts(need: seq<bool>, fs: seq<D.Field>): (r: seq<D.FieldStmt>)
    ensures |r| == |fs| && forall i | 0 <= i < |fs| :: r[i] == Defaults.GenField(need, fs[i])
  {
    seq(|fs|, i requires 0 <= i < |fs| => Defaults.GenField(need, fs[i]))
  }

  // What the emitter generates for an operation: the steps of its handler, and every method and
  // statement, come from a proven generator, and every check from Lower, with the patterns
  // printed by RegexText.
  ghost function Emit(ds: Decls, d: OpDecl): Code {
    var dneed := Defaults.Needed(ds.defaults);
    var vneed := Validate.Needed(ds.sites, ds.checks);
    Code(
      Handler.Plan(d.op),
      Objects.Gen(ds.objects, false), Objects.Gen(ds.objects, true),
      Defaults.GenMethods(dneed, ds.defaults), FieldStmts(dneed, d.fields), FieldStmts(dneed, [D.Field(false, Spec.None, d.itemDefaults)]),
      Validate.GenMethods(vneed, ds.checks), Validate.GenFields(vneed, d.members, 0), Validate.Gen(vneed, d.responseShape), Validate.Gen(vneed, d.itemChecks),
      Validate.Generated(ds.sites, ds.view, Checks.Printed(ds.parse), ds.open))
  }

  // What the theorem assumes about the declarations. The emitter checks the first part; the
  // second is taken as given (verified/README.md, "What the theorems assume").
  ghost predicate Assumed(ds: Decls, d: OpDecl) {
    && |d.op.params| == |d.params| && Handler.WellFormed(d.op)
    && |d.fields| == |d.members| == |d.params| + (if d.op.body.Whole? then 1 else 0)
    && |ds.patterns| == |ds.shapes| && Defaults.Rank(ds.defaults, ds.patterns, ds.shapes).Some?
    && Validate.Lowered(ds.sites) && Objects.AllWritable(ds.objects)
    // taken as given
    && (forall n: nat | n < |ds.patterns| :: D.Matches(ds.dec(n), ds.patterns[n]))
    && O.Lawful(ds.env) && Validate.Typed(ds.sites, ds.view)
  }

  // ------------------------------------------------------------------ parameters and the body

  lemma ParamAgrees(ds: Decls, p: ParamDecl, r: Request)
    ensures GoParam(ds, p, r) == ParamMeaning(ds, p, r)
  {
    if p.source.HeaderList? { Params.ListCorrect(r.headers(p.source.name)); }
  }

  lemma ParamsAgree(ds: Decls, d: OpDecl, r: Request)
    ensures GoParamFields(ds, d, r) == ParamFields(ds, d, r)
  {
    forall i | 0 <= i < |d.params| ensures GoParamFields(ds, d, r)[i] == ParamFields(ds, d, r)[i] {
      ParamAgrees(ds, d.params[i], r);
    }
  }

  lemma BodyAgrees(ds: Decls, d: OpDecl, r: Request)
    ensures GoBody(ds, Emit(ds, d), d, r) == BodyMeaning(ds, d, r)
  {
    if r.body.Text? && r.body.json.Some? { Objects.DecodeCorrect(ds.objects, false, ds.env, d.body, r.body.json.value); }
  }

  // ------------------------------------------------------------------ defaults

  ghost predicate DefaultsReady(ds: Decls) {
    && |ds.patterns| == |ds.shapes| && Defaults.Rank(ds.defaults, ds.patterns, ds.shapes).Some?
    && (forall n: nat | n < |ds.patterns| :: D.Matches(ds.dec(n), ds.patterns[n]))
  }

  // The generated statements fill in the defaults of every field, and end.
  lemma AppliedFields(ds: Decls, fs: seq<D.Field>, xs: seq<V.Val>) returns (fuel: nat, ys: seq<V.Val>)
    requires |fs| == |xs| && DefaultsReady(ds)
    ensures var need := Defaults.Needed(ds.defaults);
      D.RunFields(Defaults.GenMethods(need, ds.defaults), ds.dec, FieldStmts(need, fs), xs, fuel) == Spec.Some(ys)
    ensures FilledAll(ds, fs, xs, ys)
    decreases |fs|
  {
    var need := Defaults.Needed(ds.defaults);
    var ms := Defaults.GenMethods(need, ds.defaults);
    if |fs| == 0 { return 0, xs; }
    var f0, y0 := Defaults.MemberCorrect(ds.defaults, ds.patterns, ds.shapes, ds.dec, fs[0], xs[0]);
    var f1, ys1 := AppliedFields(ds, fs[1..], xs[1..]);
    fuel := if f0 < f1 then f1 else f0;
    Defaults.MoreField(ms, ds.dec, Defaults.GenField(need, fs[0]), xs[0], f0, fuel);
    Defaults.MoreFields(ms, ds.dec, FieldStmts(need, fs[1..]), xs[1..], f1, fuel);
    assert FieldStmts(need, fs)[1..] == FieldStmts(need, fs[1..]);
    ys := [y0] + ys1;
    forall i | 0 <= i < |xs| ensures D.FilledField(ds.defaults, ds.dec, fs[i], xs[i], ys[i]) {
      if i > 0 { assert fs[i] == fs[1..][i - 1] && xs[i] == xs[1..][i - 1] && ys[i] == ys1[i - 1]; }
    }
  }

  // Filling in defaults has one result.
  lemma FilledUnique(ds: seq<D.Body>, dec: D.Decoded, s: D.Shape, v: V.Val, a: V.Val, b: V.Val)
    requires D.Filled(ds, dec, s, v, a) && D.Filled(ds, dec, s, v, b)
    ensures a == b
    decreases a, 1, s
  {
    match s
    case Plain =>
    case Named(d) => if d < |ds| && v.Of? { FilledDeclUnique(ds, dec, ds[d], v.d, a.d, b.d); }
    case Items(e) =>
      if v.Array? {
        forall i | 0 <= i < |a.items| ensures a.items[i] == b.items[i] { FilledUnique(ds, dec, e, v.items[i], a.items[i], b.items[i]); }
      }
    case Entries(e) => if v.Dict? { FilledEntriesUnique(ds, dec, e, v.entries, a.entries, b.entries); }
    case OrNull(i) => if v.Present? { FilledUnique(ds, dec, i, v.v, a.v, b.v); }
  }

  lemma FilledEntriesUnique(ds: seq<D.Body>, dec: D.Decoded, e: D.Shape, v: seq<(string, V.Val)>, a: seq<(string, V.Val)>, b: seq<(string, V.Val)>)
    requires D.FilledEntries(ds, dec, e, v, a) && D.FilledEntries(ds, dec, e, v, b)
    ensures a == b
    decreases a, 0
  {
    forall i | 0 <= i < |a| ensures a[i] == b[i] {
      assert a[i].1 < a[i];
      FilledUnique(ds, dec, e, v[i].1, a[i].1, b[i].1);
    }
  }

  lemma FilledDeclUnique(ds: seq<D.Body>, dec: D.Decoded, body: D.Body, v: V.Val, a: V.Val, b: V.Val)
    requires D.FilledDecl(ds, dec, body, v, a) && D.FilledDecl(ds, dec, body, v, b)
    ensures a == b
    decreases a, 2
  {
    match body
    case Alias(s) => FilledUnique(ds, dec, s, v, a, b);
    case Object(fs, additional) =>
      if v.Struct? {
        forall i | 0 <= i < |a.fields| ensures a.fields[i] == b.fields[i] {
          if i < |fs| { FilledFieldUnique(ds, dec, fs[i], v.fields[i], a.fields[i], b.fields[i]); }
        }
        if additional.Some? { FilledEntriesUnique(ds, dec, additional.value, v.extra, a.extra, b.extra); }
      }
    case Union(vs) => if v.Case? && 0 < v.k <= |vs| { FilledUnique(ds, dec, vs[v.k - 1], v.held, a.held, b.held); }
  }

  lemma FilledFieldUnique(ds: seq<D.Body>, dec: D.Decoded, f: D.Field, x: V.Val, a: V.Val, b: V.Val)
    requires D.FilledField(ds, dec, f, x, a) && D.FilledField(ds, dec, f, x, b)
    ensures a == b
    decreases a, 3
  {
    if !f.optional { FilledUnique(ds, dec, f.shape, x, a, b); }
    else if x.Present? { FilledUnique(ds, dec, f.shape, x.v, a.v, b.v); }
    else if x.Absent? && f.default.Some? { FilledUnique(ds, dec, f.shape, dec(f.default.value), a.v, b.v); }
  }

  lemma FilledAllUnique(ds: Decls, fs: seq<D.Field>, xs: seq<V.Val>, a: seq<V.Val>, b: seq<V.Val>)
    requires FilledAll(ds, fs, xs, a) && FilledAll(ds, fs, xs, b)
    ensures a == b
  {
    forall i | 0 <= i < |xs| ensures a[i] == b[i] { FilledFieldUnique(ds.defaults, ds.dec, fs[i], xs[i], a[i], b[i]); }
  }

  // The generated statements for fields fs end, with exactly the specified values.
  lemma DefaultsAgree(ds: Decls, fs: seq<D.Field>, xs: seq<V.Val>)
    requires DefaultsReady(ds) && |xs| == |fs|
    ensures Filled(ds, fs, xs).Some? && FilledAll(ds, fs, xs, Filled(ds, fs, xs).value)
    ensures var need := Defaults.Needed(ds.defaults);
      GoApplied(ds, Defaults.GenMethods(need, ds.defaults), FieldStmts(need, fs), xs) == Filled(ds, fs, xs)
  {
    var need := Defaults.Needed(ds.defaults);
    var ms, stmts := Defaults.GenMethods(need, ds.defaults), FieldStmts(need, fs);
    var fuel, ys := AppliedFields(ds, fs, xs);
    assert FilledAll(ds, fs, xs, ys);
    FilledAllUnique(ds, fs, xs, Filled(ds, fs, xs).value, ys);
    assert Ends(ds, ms, stmts, xs, ys);
    var go := GoApplied(ds, ms, stmts, xs).value;
    assert Ends(ds, ms, stmts, xs, go);
    var g: nat :| D.RunFields(ms, ds.dec, stmts, xs, g) == Spec.Some(go);
    if g <= fuel { Defaults.MoreFields(ms, ds.dec, stmts, xs, g, fuel); }
    else { Defaults.MoreFields(ms, ds.dec, stmts, xs, fuel, g); }
  }

  // ------------------------------------------------------------------ checks and responses

  lemma FieldChecksAgree(ds: Decls, d: OpDecl, values: seq<V.Val>)
    requires Assumed(ds, d)
    ensures var c := Emit(ds, d);
      V.RunFields(c.validators, c.checks, c.fieldChecks, values, []) == V.MemberFindings(ds.checks, DeclaredChecks(ds), d.members, values, [])
  {
    Checks.PrintedFaithful(ds.parse);
    Validate.TypedSameValues(ds.sites, ds.view);
    Validate.MembersCorrect(ds.sites, ds.checks, ds.view, V.JsonView(ds.sites, ds.view), Checks.Printed(ds.parse), Regex.Declared(ds.parse), ds.open, d.members, values, []);
  }

  // The generated checks of a value of any shape report exactly its violations.
  lemma ValueChecksAgree(ds: Decls, s: V.Shape, v: V.Val)
    requires Validate.Lowered(ds.sites) && Validate.Typed(ds.sites, ds.view)
    ensures var need := Validate.Needed(ds.sites, ds.checks);
      V.Run(Validate.GenMethods(need, ds.checks), Validate.Generated(ds.sites, ds.view, Checks.Printed(ds.parse), ds.open), Validate.Gen(need, s), v, [])
      == V.Findings(ds.checks, DeclaredChecks(ds), s, v, [])
  {
    Checks.PrintedFaithful(ds.parse);
    Validate.TypedSameValues(ds.sites, ds.view);
    Validate.ValueCorrect(ds.sites, ds.checks, ds.view, V.JsonView(ds.sites, ds.view), Checks.Printed(ds.parse), Regex.Declared(ds.parse), ds.open, s, v, []);
  }

  lemma ResponseAgrees(ds: Decls, d: OpDecl, v: O.Val)
    requires Assumed(ds, d) && O.Proper(ds.objects, ds.env, d.response, v)
    ensures var c := Emit(ds, d);
      && V.Run(c.validators, c.checks, c.responseChecks, View(ds.leaf, v), [])
         == V.Findings(ds.checks, DeclaredChecks(ds), d.responseShape, View(ds.leaf, v), [])
      && O.Encode(c.encoders, ds.env, d.response, v).Some?
      && O.Meaning(ds.objects, ds.env, d.response, O.Encode(c.encoders, ds.env, d.response, v).value)
         == Spec.Some(O.Sent(ds.objects, true, d.response, v))
  {
    assert Emit(ds, d).responseChecks == Validate.Gen(Validate.Needed(ds.sites, ds.checks), d.responseShape);
    ValueChecksAgree(ds, d.responseShape, View(ds.leaf, v));
    var j := Objects.ResponseCorrect(ds.objects, ds.env, d.response, v);
  }

  // ------------------------------------------------------------------ the fields, step by step

  lemma HoldConcat(ds: Decls, c: Code, d: OpDecl, r: Request, a: seq<H.Step>, b: seq<H.Step>, f: seq<V.Val>)
    ensures Hold(ds, c, d, r, a + b, f) == Hold(ds, c, d, r, b, Hold(ds, c, d, r, a, f))
    decreases |a|
  {
    if |a| > 0 {
      assert (a + b)[0] == a[0] && (a + b)[1..] == a[1..] + b;
      HoldConcat(ds, c, d, r, a[1..], b, Put(ds, c, d, r, a[0], f));
    } else {
      assert a + b == b;
    }
  }

  lemma BeforeConcat(a: seq<H.Step>, b: seq<H.Step>, s: H.Step)
    requires s !in a
    ensures Before(a + b, s) == a + Before(b, s)
  {
    if |a| > 0 {
      assert (a + b)[0] == a[0] && (a + b)[1..] == a[1..] + b;
      assert a[0] in a;
      BeforeConcat(a[1..], b, s);
      assert [a[0]] + (a[1..] + Before(b, s)) == a + Before(b, s);
    } else {
      assert a + b == b;
    }
  }

  // Steps that leave the fields as they are.
  predicate Idle(s: H.Step) { !s.Bind? && !s.DecodeBody? && !s.ApplyDefaults? }

  lemma HoldIdle(ds: Decls, c: Code, d: OpDecl, r: Request, steps: seq<H.Step>, f: seq<V.Val>)
    requires forall s <- steps :: Idle(s)
    ensures Hold(ds, c, d, r, steps, f) == f
    decreases |steps|
  {
    if |steps| > 0 { assert steps[0] in steps; assert forall s <- steps[1..] :: s in steps; HoldIdle(ds, c, d, r, steps[1..], f); }
  }

  lemma BindsSteps(n: nat, k: nat, s: H.Step)
    requires k <= n && !s.Bind?
    ensures s !in Handler.Binds(n, k)
    decreases n - k
  {
    if k < n { BindsSteps(n, k + 1, s); }
  }

  // The binds put the value of each parameter in its field.
  lemma BindsHold(ds: Decls, c: Code, d: OpDecl, r: Request, k: nat, f: seq<V.Val>)
    requires k <= |d.params| && |f| == |Zero(d)|
    requires forall i | 0 <= i < k :: f[i] == Or(GoParamFields(ds, d, r)[i])
    requires forall i | k <= i < |f| :: f[i] == V.Absent
    ensures Hold(ds, c, d, r, Handler.Binds(|d.params|, k), f) == Inputs(GoParamFields(ds, d, r), Spec.None, d.op.body.Whole?)
    decreases |d.params| - k
  {
    var n := |d.params|;
    var params := GoParamFields(ds, d, r);
    if k == n {
      var want := Inputs(params, Spec.None, d.op.body.Whole?);
      assert |want| == |f|;
      forall i | 0 <= i < |f| ensures f[i] == want[i] {}
      return;
    }
    assert Handler.Binds(n, k) == [H.Bind(k)] + Handler.Binds(n, k + 1);
    var g := Put(ds, c, d, r, H.Bind(k), f);
    assert g[k] == Or(params[k]);
    assert forall i | 0 <= i < |f| && i != k :: g[i] == f[i];
    BindsHold(ds, c, d, r, k + 1, g);
  }

  // The steps before Validate leave the fields as read, with their defaults filled in; Validate
  // checks them, and the application gets them.
  lemma FieldsHeld(ds: Decls, d: OpDecl, r: Request)
    requires Assumed(ds, d)
    ensures var c := Emit(ds, d);
      var filled := Filled(ds, d.fields, SpecInputs(ds, d, r));
      && filled.Some?
      && Hold(ds, c, d, r, Before(c.steps, H.Validate), Zero(d)) == filled.value
      && Hold(ds, c, d, r, Before(c.steps, H.Call), Zero(d)) == filled.value
  {
    var c := Emit(ds, d);
    var op := d.op;
    var a, b, rb, e := Handler.Reading(op), Handler.Binds(|op.params|, 0), Handler.ReadBody(op), Handler.Reply(op);
    var mid: seq<H.Step> := [H.ApplyDefaults, H.Report];
    assert c.steps == ((a + b + rb) + mid) + ([H.Validate] + e);
    assert c.steps == ((a + b + rb) + (mid + [H.Validate])) + e;
    BindsSteps(|op.params|, 0, H.Validate);
    BindsSteps(|op.params|, 0, H.Call);
    assert H.Validate !in (a + b + rb) + mid;
    assert H.Call !in (a + b + rb) + (mid + [H.Validate]);
    BeforeConcat((a + b + rb) + mid, [H.Validate] + e, H.Validate);
    assert Before([H.Validate] + e, H.Validate) == [];
    assert Before(c.steps, H.Validate) == (a + b + rb) + mid;
    BeforeConcat((a + b + rb) + (mid + [H.Validate]), e, H.Call);
    assert e[0] == H.Call;
    assert Before(c.steps, H.Call) == (a + b + rb) + (mid + [H.Validate]);

    ParamsAgree(ds, d, r);
    BodyAgrees(ds, d, r);
    var xs := SpecInputs(ds, d, r);
    DefaultsAgree(ds, d.fields, xs);
    var z := Zero(d);
    HoldIdle(ds, c, d, r, a, z);
    BindsHold(ds, c, d, r, 0, z);
    var bound := Inputs(GoParamFields(ds, d, r), Spec.None, op.body.Whole?);
    HoldConcat(ds, c, d, r, a, b, z);
    HoldConcat(ds, c, d, r, a + b, rb, z);
    assert Hold(ds, c, d, r, rb, bound) == xs by {
      if op.body.Whole? {
        assert rb == [H.DecodeBody];
        var put := Put(ds, c, d, r, H.DecodeBody, bound);
        assert put == xs;
      } else {
        HoldIdle(ds, c, d, r, rb, bound);
      }
    }
    var filled := Filled(ds, d.fields, xs).value;
    HoldConcat(ds, c, d, r, a + b + rb, mid, z);
    assert Hold(ds, c, d, r, mid, xs) == filled by {
      assert mid == [H.ApplyDefaults] + [H.Report];
      HoldConcat(ds, c, d, r, [H.ApplyDefaults], [H.Report], xs);
      HoldIdle(ds, c, d, r, [H.Report], filled);
    }
    HoldConcat(ds, c, d, r, (a + b + rb) + mid, [H.Validate], z);
    HoldIdle(ds, c, d, r, [H.Validate], filled);
    assert (a + b + rb) + (mid + [H.Validate]) == ((a + b + rb) + mid) + [H.Validate];
  }

  // ------------------------------------------------------------------ the items of a stream

  // The prepare function gives exactly the specified item.
  lemma ItemAgrees(ds: Decls, d: OpDecl, j: O.Json)
    requires Assumed(ds, d)
    ensures GoItem(ds, Emit(ds, d), d, j) == ItemMeaning(ds, d, j)
  {
    var c := Emit(ds, d);
    Objects.DecodeCorrect(ds.objects, false, ds.env, d.item, j);
    var x := O.Meaning(ds.objects, ds.env, d.item, j);
    if x.Some? {
      var fs := [D.Field(false, Spec.None, d.itemDefaults)];
      DefaultsAgree(ds, fs, [View(ds.leaf, x.value)]);
      var f := Filled(ds, fs, [View(ds.leaf, x.value)]).value;
      ValueChecksAgree(ds, d.itemChecks, f[0]);
    }
  }

  lemma ItemsAgree(ds: Decls, d: OpDecl, lines: seq<Line>, n: nat)
    requires Assumed(ds, d)
    ensures GoItems(ds, Emit(ds, d), d, lines, n) == SpecItems(ds, d, lines, n)
    decreases |lines|
  {
    if |lines| > 0 {
      if lines[0].Line? && lines[0].json.Some? { ItemAgrees(ds, d, lines[0].json.value); }
      ItemsAgree(ds, d, lines[1..], n + 1);
    }
  }

  // What the specification gives a stream: every item is the meaning of a line, with its defaults
  // filled in, and has no violations; a failure comes last.
  lemma SpecItemsSafe(ds: Decls, d: OpDecl, lines: seq<Line>, n: nat, k: nat)
    requires k < |SpecItems(ds, d, lines, n)|
    ensures var y := SpecItems(ds, d, lines, n)[k];
      && (y.Item? ==> exists j: O.Json, x: O.Val ::
            && O.Meaning(ds.objects, ds.env, d.item, j) == Spec.Some(x)
            && D.Filled(ds.defaults, ds.dec, d.itemDefaults, View(ds.leaf, x), y.v)
            && V.Findings(ds.checks, DeclaredChecks(ds), d.itemChecks, y.v, []) == [])
      && (y.Fail? ==> k == |SpecItems(ds, d, lines, n)| - 1)
    decreases |lines|
  {
    var items := SpecItems(ds, d, lines, n);
    match lines[0]
    case Unread =>
    case Line(text, json) =>
      if text == "" { SpecItemsSafe(ds, d, lines[1..], n + 1, k); }
      else {
        var v := if json.Some? then ItemMeaning(ds, d, json.value) else Spec.None;
        if v.Some? {
          var rest := SpecItems(ds, d, lines[1..], n + 1);
          assert items == [Item(v.value)] + rest;
          if k == 0 {
            var j := json.value;
            var x := O.Meaning(ds.objects, ds.env, d.item, j).value;
            var f := Filled(ds, [D.Field(false, Spec.None, d.itemDefaults)], [View(ds.leaf, x)]).value;
            assert D.FilledField(ds.defaults, ds.dec, D.Field(false, Spec.None, d.itemDefaults), View(ds.leaf, x), f[0]);
            assert f[0] == v.value;
          } else {
            SpecItemsSafe(ds, d, lines[1..], n + 1, k - 1);
            assert items[k] == rest[k - 1];
          }
        }
      }
  }

  // An item of a JSON Lines body reaches the application without an error only when its line
  // decodes, and it arrives with its defaults filled in and without violations. After a failure
  // (a line that cannot be read, decoded, or has violations) the application gets nothing more;
  // finishRequest() reports it however much the application read (HandlerSpec.FinishStream).
  lemma StreamItemsSafe(ds: Decls, d: OpDecl, lines: seq<Line>, k: nat)
    requires Assumed(ds, d)
    requires k < |GoItems(ds, Emit(ds, d), d, lines, 0)|
    ensures var items := GoItems(ds, Emit(ds, d), d, lines, 0);
      && (items[k].Item? ==> exists j: O.Json, x: O.Val ::
            && O.Meaning(ds.objects, ds.env, d.item, j) == Spec.Some(x)
            && D.Filled(ds.defaults, ds.dec, d.itemDefaults, View(ds.leaf, x), items[k].v)
            && V.Findings(ds.checks, DeclaredChecks(ds), d.itemChecks, items[k].v, []) == [])
      && (items[k].Fail? ==> k == |items| - 1)
  {
    ItemsAgree(ds, d, lines, 0);
    SpecItemsSafe(ds, d, lines, 0, k);
  }

  // ------------------------------------------------------------------ the theorem

  // The fields of the request as the specification reads them.
  ghost function SpecInputs(ds: Decls, d: OpDecl, r: Request): seq<V.Val> {
    Inputs(ParamFields(ds, d, r), BodyMeaning(ds, d, r), d.op.body.Whole?)
  }

  // For every operation and every request: every step of the generated handler has the outcome
  // the specification gives it, hands on the specified values, and so the handler does exactly
  // what OperationSpec.Expected says.
  lemma OperationCorrect(ds: Decls, d: OpDecl, r: Request)
    requires Assumed(ds, d)
    requires r.reply.Response? ==> O.Proper(ds.objects, ds.env, d.response, r.reply.value)
    ensures Filled(ds, d.fields, SpecInputs(ds, d, r)).Some?
    ensures GoWorld(ds, Emit(ds, d), d, r) == SpecWorld(ds, d, r)
    ensures GoData(ds, Emit(ds, d), d, r) == SpecData(ds, d, r)
    ensures LiftAll(H.Run(Handler.Plan(d.op), d.op, GoWorld(ds, Emit(ds, d), d, r), H.Start()).events, GoData(ds, Emit(ds, d), d, r))
            == Expected(ds, d, r)
  {
    var c := Emit(ds, d);
    ParamsAgree(ds, d, r);
    BodyAgrees(ds, d, r);
    var xs := SpecInputs(ds, d, r);
    DefaultsAgree(ds, d.fields, xs);
    FieldsHeld(ds, d, r);
    ItemsAgree(ds, d, r.stream, 0);
    FieldChecksAgree(ds, d, Filled(ds, d.fields, xs).value);
    if r.reply.Response? { ResponseAgrees(ds, d, r.reply.value); }
    assert GoData(ds, c, d, r) == SpecData(ds, d, r);
    assert GoWorld(ds, c, d, r) == SpecWorld(ds, d, r);
    Handler.HandlerCorrect(d.op, SpecWorld(ds, d, r));
  }

  // ------------------------------------------------------------------ in plain words

  // What the generated handler does, with the values.
  ghost function GoEvents(ds: Decls, d: OpDecl, r: Request): seq<Event>
    requires |d.op.params| == |d.params|
  {
    LiftAll(H.Run(Handler.Plan(d.op), d.op, GoWorld(ds, Emit(ds, d), d, r), H.Start()).events, GoData(ds, Emit(ds, d), d, r))
  }

  ghost predicate Answerable(ds: Decls, d: OpDecl, r: Request) {
    Assumed(ds, d) && (r.reply.Response? ==> O.Proper(ds.objects, ds.env, d.response, r.reply.value))
  }

  lemma NoParamFailures(op: H.Op, w: H.World, i: nat)
    requires i <= |op.params| == |w.inputs| && H.ParamFailures(op, w, i) == []
    ensures forall k | i <= k < |op.params| :: H.Depends(op.params[k], w) ==> w.inputs[k]
    decreases |op.params| - i
  {
    if i < |op.params| { NoParamFailures(op, w, i + 1); }
  }

  // Without failures, every input was read.
  lemma NoFailures(op: H.Op, w: H.World)
    requires |op.params| == |w.inputs| && Handler.WellFormed(op) && H.Failures(op, w) == []
    ensures forall k | 0 <= k < |op.params| :: w.inputs[k]
    ensures op.body.Whole? ==> w.contentTypeAllowed && w.bodyDecodes
  {
    NoParamFailures(op, w, 0);
    forall k | 0 <= k < |op.params| ensures H.Depends(op.params[k], w) { assert op.params[k] in op.params; }
  }

  lemma ParamsRead(ds: Decls, d: OpDecl, r: Request, w: H.World)
    requires w == SpecWorld(ds, d, r) && |w.inputs| == |d.params|
    requires forall k | 0 <= k < |d.params| :: w.inputs[k]
    ensures forall k | 0 <= k < |d.params| :: FieldOf(ParamMeaning(ds, d.params[k], r), d.params[k].optional).Some?
  {
    forall k | 0 <= k < |d.params| ensures FieldOf(ParamMeaning(ds, d.params[k], r), d.params[k].optional).Some? {
      assert w.inputs[k] == ParamFields(ds, d, r)[k].Some?;
    }
  }

  // Where the events with values come from in HandlerSpec.Expected.
  lemma ExpectedShape(op: H.Op, w: H.World, data: Data, i: nat)
    requires |op.params| == |w.inputs|
    requires i < |LiftAll(H.Expected(op, w), data)|
    ensures var e := LiftAll(H.Expected(op, w), data)[i];
      && ((e.Called? || e.Invalid? || e.Written?) ==> H.Authorized(w.auth) && H.Failures(op, w) == [])
      && (e.Called? ==> w.valid && e.values == data.values)
      && (e.Invalid? ==> H.Expected(op, w) == [H.Invalid] && !w.valid && e.findings == data.findings)
      && (e.Written? ==> w.reply.Response? && !(w.validateResponses && !w.reply.valid) && e.read == data.read)
  {
    var es := H.Expected(op, w);
    assert LiftAll(es, data)[i] == Lift(es[i], data);
  }

  // The specification's world, field by field.
  lemma SpecWorldIs(ds: Decls, d: OpDecl, r: Request)
    requires Answerable(ds, d, r)
    ensures Filled(ds, d.fields, SpecInputs(ds, d, r)).Some?
    ensures var w := SpecWorld(ds, d, r);
      var values := Filled(ds, d.fields, SpecInputs(ds, d, r)).value;
      && FilledAll(ds, d.fields, SpecInputs(ds, d, r), values)
      && SpecData(ds, d, r).values == values
      && SpecData(ds, d, r).findings == V.MemberFindings(ds.checks, DeclaredChecks(ds), d.members, values, [])
      && w.auth == r.auth && w.validateResponses == r.validateResponses
      && |w.inputs| == |d.params| && (forall k | 0 <= k < |d.params| :: w.inputs[k] == ParamFields(ds, d, r)[k].Some?)
      && w.bodyDecodes == BodyMeaning(ds, d, r).Some?
      && (w.valid <==> SpecData(ds, d, r).findings == [])
      && (w.reply.Response? <==> r.reply.Response?)
      && (r.reply.Response? ==> (w.reply.valid <==> SpecData(ds, d, r).responseFindings == []))
      && (r.reply.Response? ==> SpecData(ds, d, r).read == Spec.Some(O.Sent(ds.objects, true, d.response, r.reply.value)))
      && (r.reply.Response? ==>
            SpecData(ds, d, r).responseFindings == V.Findings(ds.checks, DeclaredChecks(ds), d.responseShape, View(ds.leaf, r.reply.value), []))
  {
    DefaultsAgree(ds, d.fields, SpecInputs(ds, d, r));
  }

  // The application only gets requests whose parameters and body all have a meaning, and it
  // gets exactly those values with their defaults filled in, which have no violations.
  lemma ApplicationGetsMeanings(ds: Decls, d: OpDecl, r: Request, i: nat)
    requires Answerable(ds, d, r)
    requires i < |GoEvents(ds, d, r)| && GoEvents(ds, d, r)[i].Called?
    ensures H.Authorized(r.auth)
    ensures forall k | 0 <= k < |d.params| :: FieldOf(ParamMeaning(ds, d.params[k], r), d.params[k].optional).Some?
    ensures d.op.body.Whole? ==> BodyMeaning(ds, d, r).Some?
    ensures FilledAll(ds, d.fields, SpecInputs(ds, d, r), GoEvents(ds, d, r)[i].values)
    ensures V.MemberFindings(ds.checks, DeclaredChecks(ds), d.members, GoEvents(ds, d, r)[i].values, []) == []
  {
    OperationCorrect(ds, d, r);
    var w := SpecWorld(ds, d, r);
    SpecWorldIs(ds, d, r);
    ExpectedShape(d.op, w, SpecData(ds, d, r), i);
    NoFailures(d.op, w);
    ParamsRead(ds, d, r, w);
  }

  // A request that is read but has violations is refused with exactly its violations, every
  // one, in order, and nothing else happens.
  lemma RefusedForEveryViolation(ds: Decls, d: OpDecl, r: Request, i: nat)
    requires Answerable(ds, d, r)
    requires i < |GoEvents(ds, d, r)| && GoEvents(ds, d, r)[i].Invalid?
    ensures GoEvents(ds, d, r) == [GoEvents(ds, d, r)[i]]
    ensures forall k | 0 <= k < |d.params| :: FieldOf(ParamMeaning(ds, d.params[k], r), d.params[k].optional).Some?
    ensures d.op.body.Whole? ==> BodyMeaning(ds, d, r).Some?
    ensures Filled(ds, d.fields, SpecInputs(ds, d, r)).Some?
    ensures var vs := Filled(ds, d.fields, SpecInputs(ds, d, r)).value;
      && FilledAll(ds, d.fields, SpecInputs(ds, d, r), vs)
      && GoEvents(ds, d, r)[i].findings == V.MemberFindings(ds.checks, DeclaredChecks(ds), d.members, vs, []) != []
  {
    OperationCorrect(ds, d, r);
    var w := SpecWorld(ds, d, r);
    SpecWorldIs(ds, d, r);
    ExpectedShape(d.op, w, SpecData(ds, d, r), i);
    assert GoEvents(ds, d, r) == LiftAll([H.Invalid], SpecData(ds, d, r));
    NoFailures(d.op, w);
    ParamsRead(ds, d, r, w);
  }

  // A client reads a written response as the value the application returned (with the unset
  // properties that are written as null read as null), and with ValidateResponses the value has
  // no violations.
  lemma ClientReadsReply(ds: Decls, d: OpDecl, r: Request, i: nat)
    requires Answerable(ds, d, r)
    requires i < |GoEvents(ds, d, r)| && GoEvents(ds, d, r)[i].Written?
    ensures r.reply.Response?
    ensures GoEvents(ds, d, r)[i].read == Spec.Some(O.Sent(ds.objects, true, d.response, r.reply.value))
    ensures r.validateResponses ==> V.Findings(ds.checks, DeclaredChecks(ds), d.responseShape, View(ds.leaf, r.reply.value), []) == []
  {
    OperationCorrect(ds, d, r);
    SpecWorldIs(ds, d, r);
    ExpectedShape(d.op, SpecWorld(ds, d, r), SpecData(ds, d, r), i);
  }

  // Without the contract: a response whose body the generated MarshalJSON cannot encode is
  // reported to ResponseErrorHandler, and nothing of it is written.
  lemma EncodingFailureHandled(ds: Decls, d: OpDecl, r: Request)
    requires |d.op.params| == |d.params| && Handler.WellFormed(d.op)
    requires r.reply.Response? && !(d.op.streamsResponse && r.reply.stream)
    requires O.Encode(Emit(ds, d).encoders, ds.env, d.response, r.reply.value).None?
    ensures forall e <- GoEvents(ds, d, r) :: !e.Written?
  {
    var w := GoWorld(ds, Emit(ds, d), d, r);
    Handler.HandlerCorrect(d.op, w);
    var es := H.Expected(d.op, w);
    forall i | 0 <= i < |es| ensures !es[i].Written? {}
  }

  // ------------------------------------------------------------------ the assumptions can hold

  // An operation with a list header, an optional header with a default and a JSON body, for
  // which every assumption of OperationCorrect holds, also about the reply.
  lemma AssumedHolds() returns (ds: Decls, d: OpDecl, reply: O.Val)
    ensures Assumed(ds, d) && O.Proper(ds.objects, ds.env, d.response, reply)
    ensures |d.params| == 2 && d.op.body.Whole?
  {
    var env := Objects.LawsHold();
    var sites: seq<V.Site> := [];
    var view: (nat, V.Val) -> GoModel.GoValue := (n: nat, v: V.Val) => GoModel.GInt(0);
    assert Defaults.Rank([], [], []).Some?;
    ds := Decls(
      [], env, (id: int) => V.Atom(id), (n: nat, s: string) => Spec.Some(V.Atom(|s|)),
      [], (n: nat) => V.Atom(0), [], [],
      sites, [], view, (p: string) => RegexSpec.ESeq([]), (n: nat, v: V.Val) => []);
    d := OpDecl(
      H.Op([H.Simple, H.Simple], H.Whole, false),
      [ParamDecl(HeaderList("x-list"), false, 0), ParamDecl(HeaderValue("x-one"), true, 0)],
      O.Leaf(0), false,
      [D.Field(false, Spec.None, D.Plain), D.Field(true, Spec.Some(0), D.Plain), D.Field(false, Spec.None, D.Plain)],
      [V.Member(V.Key("x-list"), false, V.Unchecked), V.Member(V.Key("x-one"), true, V.Unchecked), V.Member(V.Key("body"), false, V.Unchecked)],
      O.Leaf(0), V.Unchecked,
      O.Leaf(0), D.Plain, V.Unchecked);
    reply := O.Array([O.Atom(97)]);
    assert H.ContentType !in d.op.params;
  }
}
