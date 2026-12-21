# Verified emitter core

This directory holds the parts of the Go emitter that are proven correct with
[Dafny](https://dafny.org). The proofs are checked in CI (the `proofs` job), and the compiled
code is what the emitter runs, so the code that is proven is the code that is used.

## What is proven

**Constraint lowering.** These are the checks that generated `ValidateWith` methods run for:

- `@minLength`, `@maxLength` and `@pattern`
- `@minItems` and `@maxItems`
- `@minValue`, `@maxValue`, `@minValueExclusive` and `@maxValueExclusive`

`Lower.LowerCorrect` states the following. Take:

- any Go type and declared constraints that `Lower` accepts,
- any Go value of that type, whether decoded or built by the application (a response, say),
- the JSON value that the Go value encodes to.

Then the generated checks report exactly `Spec.SpecReports` for that JSON value. That is the
exact list of reports, not only which constraints fail:

- one report per declared constraint the JSON value violates, and nothing else;
- each with the constraint's keyword (`exclusiveMinimum` stays `exclusiveMinimum`);
- each with its parameter as the limit (the declared length, pattern or bound);
- in a fixed order: `minLength`, `maxLength`, the patterns in declaration order, `minItems`,
  `maxItems`, `minimum`, `exclusiveMinimum`, `maximum`, `exclusiveMaximum`.

`Lower.LowerCorrectDecoded` is the same statement for values decoded from JSON. It is phrased
over the JSON value as received.

So a value passes validation exactly when it satisfies its constraints, and each violation is
reported against the constraint that was violated, with that constraint's parameter. This holds
for every schema, not only for the ones the tests compile.

`Lower.LowerWellFormed` proves that every check fits its Go type and that every constant it
prints is valid Go, so the generated code compiles:

- integer constants are in the range of their type;
- float constants are canonical decimal literals whose rounding is finite;
- lengths and item counts fit `int` on 32-bit platforms.

**Constraint merging.** `Merge.MergeConstraints` combines the constraints declared along a
scalar chain, and a property's constraints with its scalar's. `Merge.MergeCorrect` proves that,
at every precision, the merged constraints are violated exactly where one of the inputs is.
Combined with `LowerCorrect`, a custom scalar's checks are exactly the constraints declared on
it and on the scalars it extends.

**Patterns.** `Regex.Translate` turns an ECMAScript pattern into a Go regular expression.

- `TranslateCorrect`: for every string, the Go expression matches exactly when the pattern does.
  The two languages define repetition differently: in ECMAScript, an optional iteration that
  matches nothing fails. The proof shows that this does not change which strings match.
- `TranslateCompiles`: the result is within the limits of Go's `regexp` package, so
  `regexp.MustCompile` does not panic when the generated package starts.
- `RejectedForAReason`: only patterns that use constructs Go does not have, or that exceed its
  limits, are rejected.
- `PatternsAreFaithful`: the theorems about validation assume that generated code tests the
  declared patterns (`RegexFaithful`). This proves the assumption for `Translate`.

`RegexText.Print` writes the Go expression as text. `RegexTextSpec.GoReads` is a model of how
Go's `regexp/syntax` reads that text.

- `PrintCorrect`: Go reads the text of an expression that compiles as an expression that also
  compiles and matches the same strings.
- `TranslatedText`: so the text in the generated code compiles, and matches exactly the strings
  that the declared pattern matches.

`Checks.LowerFromText` and `Checks.ValidationFromText` join these with the theorems about
validation. Their regular expression is the one in the generated code: the printed text, as Go
reads it. So validation is proven from the declared patterns, with no assumption about them.

**Validation of whole values.** `Validate` generates the body of every `ValidateWith` method: which
fields, items, entries and variants it visits, under which path, and what it leaves out because
nothing there can be violated. `Validate.ValidationCorrect` states the following. Take:

- any set of declarations (models, tuples, unions, enums, scalars, named arrays), including
  recursive ones;
- any declared type and any value of it;
- the constraint checks that `Lower` generates.

Then the method reports exactly `ValidateSpec.DeclFindings`: every violation in the value, at any
depth, at its path, parents before children, and nothing else. In particular:

- an unset optional property and a null value are not checked, and a set one is;
- an additional property named like a declared one is reported;
- a union reports the violations of the variant it holds, or that no variant is set;
- a type is skipped only when no value of it can have a violation.

`MembersCorrect` and `ValueCorrect` state the same for parameters, bodies, headers and multipart
parts, and for union variants being selected and streamed items. `SameValuesExist` shows that the
hypotheses of these theorems can be met.

**Routes.** `Routes.Plan` turns the operations of a server into `http.ServeMux` patterns, each with
the operations its handler tries, in order. For every set of operations:

- `Routes.PlanRegisters`: `ServeMux` accepts the patterns side by side. (It panics on duplicate
  patterns, and on overlapping ones of which neither is more specific.)
- `Routes.PlanCorrect`: `ServeMux` passes each request to a handler that runs the operation
  `RouteSpec.MustAnswer` names. That is the preferred one of the operations that accept the
  request, whatever the order of declaration. A request that some operation accepts is never
  redirected.
- `Routes.MoreSpecificFirst`: among templates whose segments are literals, whole-segment variables
  or the rest of the path, one that is more specific than another (it matches only some of the
  same paths) is preferred to it.

Preferred means: compare the templates segment by segment, and take the first difference. Literal
text comes before an expression with literal text around it, then a variable, then the rest of the
path. Operations with literal query values come before the same path without them.

If no plan is found, the emitter reports a diagnostic.

**The routes of URI templates.** `Templates.TemplateOf` splits a URI template into the segments
the route planner sees. Its two theorems prove what the route theorem assumes of the generated
tests (`RouteSpec.Consistent`):

- `AcceptsOnlyPattern`: the regular expression of a template such as `/files/{name}.json` accepts
  only paths that its `ServeMux` pattern matches.
- `PlainExact`: a template that runs without a test (literal segments, `{x}` alone in a segment, a
  final `{+x}`) can write every path its pattern matches. Values may be empty and have any
  characters, since their type is checked after the route. A variable with a prefix modifier
  (`{x:3}`) is taken at its shortest prefix. A final `{+x}` cannot write `?`, `#`, an escape or a
  slash inside a segment: the server accepts such text there anyway.

`ServeMux` reads a segment `%2F` as a trailing slash, so it would pick the pattern of another
path. The generated server answers 404 for such a path before any operation runs
(`tsgo.Routable`).

**The routing of a whole server.** `Server.ServerRoutes` joins the theorems above. It takes the
tests that the generator prints for each operation (`Server.PathTest`: `tsgo.MatchesRoute` with
the pattern of a plain template, the regular expression of the others, then the operation's
further conditions) and proves what `Routes.PlanCorrect` assumes of them. So, for every server
that the generator plans and every request that `tsgo.Routable` lets through, the handler of the
route that `ServeMux` picks runs the operation that `RouteSpec.MustAnswer` names. Nothing is
assumed about the tests.

`Templates.PlainFills`: each variable of a plain template is alone in its segment, so the
generator reads it by the index of its segment, and decides which test to print from the
segments alone.

**Handlers.** `Handler.Plan` gives the steps of the HTTP handler of an operation, in order.
`Handler.HandlerCorrect`: for every operation and every request, the steps do exactly what
`HandlerSpec.Expected` says. In plain words:

- `ProtectedFirst`: a request that is not authenticated gets that answer and nothing else. No input
  is decoded or reported, and the application does not run.
- `OnlyGoodRequests`: the application only gets requests that are authenticated, whose parameters
  and body all decoded, and that met their constraints after the defaults were applied.
- `GoodRequestsAreServed`: it gets every such request, once.
- `OneAnswer`: every request gets exactly one answer.
- `ResponsesAreValidated`: with `ValidateResponses`, an invalid response is not written, and the
  items of a stream are checked.

With `CollectErrors`, all inputs that do not decode are reported, in order; without it, the first.
A JSON Lines body is read by the application, so its invalid items are reported after the
application ran.

**A whole operation, with its values.** `HandlerCorrect` takes the outcome of each step as given.
`OperationSpec` gives each outcome its meaning: a parameter means what its header lines mean (RFC
9110 lists for list headers), the body means `ObjectSpec.Meaning`, the defaults are filled in as
`DefaultsSpec.FilledField` says, the violations are `ValidateSpec.MemberFindings` with the
patterns as declared, and a client reads the response as `ObjectSpec.Meaning` says.

It also models how the generated handler moves values from step to step (`GoData`): each step of
`Handler.Plan` writes into the fields, and the application gets the fields as they are when
`Call` runs. So the order of the steps is part of what is proven, not taken as given.
`Operation.Emit` is the code the proven generators emit for an operation. `Operation.OperationCorrect`
joins `HandlerCorrect` with the theorems of each step (`Params.ListCorrect`, `Objects.DecodeCorrect`,
`Defaults.MemberCorrect`, `Validate.MembersCorrect`, `Validate.ValueCorrect`,
`Checks.PrintedFaithful`, `Objects.ResponseCorrect`). For every operation and every request, the
generated handler does exactly what `OperationSpec.Expected` says, with the values. In plain words:

- `ApplicationGetsMeanings`: the application only gets requests whose parameters and body have a
  meaning, and it gets exactly those values with their defaults filled in, at every depth. They
  have no violations.
- `RefusedForEveryViolation`: a request that was read but has violations is refused with all of
  them, at their paths, in order, and nothing else happens.
- `ClientReadsReply`: a client reads a written response as the value the application returned
  (with the unset properties that are written as null read as null). With `ValidateResponses`, that
  value has no violations.
- `FieldsHeld`: the fields that `Validate` checks and the fields the application gets are the
  fields as read, with their defaults filled in. A plan that applied the defaults before reading,
  or after validating, fails this proof.
- Optional bodies (`BodyMeaning`): a body is absent only when the request has no `Content-Type`
  and no bytes. An empty body with a media type, `null` for a model, and JSON that cannot be read
  are refused. A body with bytes but no `Content-Type` is refused before it is read.
- `StreamItemsSafe`: each item of a JSON Lines body that the application gets has a meaning, its
  defaults filled in, and no violations. After the first line that fails, the application gets
  nothing more.
- `EncodingFailureHandled`: a reply that `MarshalJSON` cannot encode (a NaN float, say) writes
  nothing, and goes to `ResponseErrorHandler` (`Handler.EncodingFailuresHandled`).

The checks run on Go values, and the specification checks JSON. `Validate.Typed` states that each
value has its Go type, and `Validate.TypedSameValues` proves from it that the checks see the JSON
that Go writes for the value. `Checks.SentReports` proves that this JSON has the same violations
as the JSON the client sent. Two limits:

- The correspondence is relative to `view`, the function that gives the Go value at each site of
  a check. `Typed` adds that this value has the right type. It does not prove that `view` reads
  the right Go field: that a check reads the field it is printed for is up to the printer, and is
  tested (`tools/printer-mutants.mjs`).
- The model's floats are finite (`GoModel.GFloat` holds a real), so `Typed` takes as given that a
  float that is checked is not NaN or infinite. Go's types do not ensure this. In a request it
  holds: such a value comes from JSON, which has no NaN or infinity and whose numbers out of
  range Go refuses; from the text of a parameter or form field, which must be a JSON number
  (`tsgo.Float64Text`, `Float32Text`: `NaN`, `Inf`, `Infinity` and numbers out of range are
  refused, tested in `runtime/runtime2_test.go` and `test/operation.test.ts`); or from a default,
  which is a finite literal. In a reply the application can
  return NaN: with `ValidateResponses` the finite check reports it, and without it the encoding
  fails and nothing is written (`EncodingFailureHandled`).

`AssumedHolds` shows that the hypotheses can all hold together, for an operation with a list
header, an optional header with a default and a JSON body.

**The JSON of models.** `Objects.GenDecl` gives the statements of `MarshalJSON` and `UnmarshalJSON`.

- `DecodeCorrect`: for every JSON value, decoding gives exactly the value the JSON means
  (`ObjectSpec.Meaning`), or fails when the type does not allow it. An absent property, null and a
  value stay apart at every depth. Missing required properties, repeated names, properties of type
  `never`, wrong constants, and undeclared properties of closed models are refused.
- `RoundTrip`: a value that is written is read as the same value. `ReadBack`: whatever was decoded
  can be written, to JSON with the same meaning.
- `ResponseCorrect`: with `response-unset-nullable`, the only difference is that the selected unset
  properties are read as null.
- `NamesStayApart`: an additional property cannot take the name of a property that the type
  declares, forbids or ignores. Encoding fails instead of writing a name twice or losing a value.
- `PatchCorrect`: for a merge patch, the Go value of an optional property says what RFC 7396 does
  to that member: nil leaves it, null removes it, a value replaces or patches it.

Two properties with the same JSON name cannot satisfy this, so the emitter reports them.

**Defaults.** `Defaults.GenMethods` gives the `ApplyDefaults` method of every declaration.

- `DefaultsCorrect`: the method ends, and the result is the value with every absent property set to
  its default, at every depth, also inside the defaults themselves (`DefaultsSpec.Filled`).
  Everything that was set stays.
- `MemberCorrect`: the same for a parameter, a body or a part of a request.
- `NullStays`: a property set to null keeps it, whatever its default.

A default can lack a property whose default lacks the first one again, as in
`model A { next?: A = #{}; }`. Then no finite value is correct. `Rank` looks for an order in which
every default only needs earlier ones. If there is none, the emitter reports a diagnostic.

**Unions.** `Unions` makes three decisions.

Which JSON kinds each variant is tried for (`Kinds`). `SkippedFails`: a variant that is skipped
because of the kind of the JSON value would not have decoded it. This holds for every set of
declarations, also when unions refer to each other. `LayeredDescends`: decoding a value tries no
union again for the same value, so it ends. A union that is one of its own variants gets a
diagnostic.

Which variant is chosen. These theorems are about the models of `tsgo.DecodeUnion` and
`tsgo.DecodeOneOfUnion`:

- `ChooseCorrect`: the choice is the first variant that is valid and writes back the same JSON,
  else the first valid one, else the first that decodes. If none decodes, it is an error.
- `ChooseOneCorrect`: with `@oneOf`, a value that several variants accept is an error, and a value
  that exactly one accepts gives that one.
- `UnionChoice` joins both with `SkippedFails`: they hold for the variants that generated code
  skips because of the kind of the value. It takes as given only that a variant that does not
  decode the value fails.

How the discriminator of each variant is written and read (`PlanOf`):

- `RoundTrip`: what `MarshalJSON` writes has no repeated property, and `UnmarshalJSON` reads it as
  the same variant with the same JSON.
- `WritesEveryValue`: `MarshalJSON` fails for a variant only where `MayFail` says so, and there
  `Validate` checks the discriminator.
- `ReadsTagged`: an object with the discriminator value of a variant is read as that variant. The
  variant gets every property, and gets the discriminator exactly when it declares it.
- `FallbackDeclares` and `RoundTripFallback`: objects with other discriminator values are errors,
  or go to the default variant, which keeps the value and writes it back.

A union for which this is not possible gets a diagnostic.

**URI templates.** `Uris` decides how the variables of a path are read, and which names each
exploded query object takes. `UriSpec` states what the template means: RFC 6570 expansion
(`Expand`), and how Go reads the path (`Reads`, `Receive`, `Bind`).

- `PathCorrect`: for every template that `Uris.Plan` accepts, and all values of its variables,
  the path the template expands to binds every variable to its value. An optional variable
  without a value binds as absent.
- `OneReading`: such a path has one reading, so the regular expression of the route cannot pick a
  wrong one.
- `PathsDiffer`: different values give different paths. A template where two choices of values
  give the same path, such as `{x}{y}` or `{.x}{.y}`, is refused with a diagnostic.
- `ReadBack`: reading the expansion of a value (`tsgo.ParseExpansionValue` and the split
  functions) gives that value, for every operator, explode and shape.
- `SegmentCorrect`: a simple route reads a variable from the right segment, also when it is named
  like a literal of the path (`/users/{users}`).
- `QueryCorrect` and `OneOwner`: an exploded query object reads the names it declares, a record
  the names no other parameter reads, and no name goes to two parameters. Two parameters that
  would read the same names are refused.

The check is sufficient, not complete: some templates that have one reading are refused, because
`Plan` cannot prove it (`test/uris.test.ts` shows that at least half of the refused random
templates are really ambiguous, and that the templates APIs write are accepted).

**Numbers.** `Scalars.Plan` chooses the Go type and codec of every numeric scalar, and of instants
and durations written as numbers. `ScalarSpec` states the values of each TypeSpec type
(`Domain`), and what the codecs do (`Decode`, `Writes`).

- `Faithful`: every value of the type that the wire carries arrives as itself. Only TypeSpec's
  `float`, held as a `float64`, is rounded.
- `NoSilentChange`: whatever is decoded is the number that was sent, rounded only for floats. A
  number outside the Go type is refused, never wrapped or truncated.
- `WriteRead`: what Go writes reads back as the same value.
- `WireFits`: the encoding does not narrow the wire: every number of the TypeSpec wire type is
  carried (TypeSpec's `integer` as a wire is held as an `int64`).
- `RangesFit` and `PlanTotal`: every numeric scalar gets a Go type that holds all its values.
- `AgreesWithValidation`: the decoded value is the one `GoModel.Decodes` gives, so the
  constraint proofs check the number that was sent.

**Values.** `Values` chooses the check that a numeric scalar needs beyond its Go type, and the Go
type of the members of enums and literal types.

- `ChecksExact`: a Go value passes the generated check exactly when it is a value of the scalar.
  Floats refuse NaN and infinities, `safeint` holds to ±(2^53 − 1), and a `decimal128` must fit 34
  digits and the exponent range of IEEE 754 decimal128.
- `EnumExact`: the Go type of an enum or literal type (`int64`, `uint64` or `float64`) holds every
  member exactly. No member is rounded, and the Go compiler refuses none.
- `EnumTotal`: strings, booleans, and integers that all fit `int64` or all fit `uint64` always get
  a type. Other sets get a diagnostic.

**Headers, cookies and forms.** `ParamSpec` states what RFC 9110 says a list header means, and
what the runtime's readers and writers do.

- `ListCorrect`: an array header reads as the elements of its lines joined with ", ". Empty
  elements are ignored, and spaces and tabs around elements are removed. The result is the same
  however proxies split or combine the lines (`CombineInvariant`), and net/http's trimming changes
  nothing.
- `ArrayReadBack` and `ValueReadBack`: what Go writes in a header reads back as the same items or
  value. `ArrayRefusal` and `ValueRefusal`: Go refuses to write only what no header can carry.
- `CookieReadBack`: an array a client sends in a cookie reads back as the same items.
  `CookieNeverEmpty`: no cookie reads as an empty array.
- `FormRoundTrip`: every value Go writes in a form body reads back as itself.
  `FormNothingIgnored`: a field reads as a value only when the body holds exactly the pairs that
  value writes. `FormNeverEmpty`: no body reads as an empty array, so the writer refuses one.

### What the constraints mean

`Spec.dfy` is the specification. It follows JSON Schema 2020-12:

- lengths count Unicode code points;
- patterns match code points;
- bounds compare numbers.

There is one deliberate refinement, for bounds on `float32` and `float64` properties. A Go float
cannot hold every JSON number, so the value is compared as the type holds it. Both the JSON
number and the bound are rounded to the property's float type (IEEE 754, round to nearest even)
and then compared exactly. For example, on a `float32` property `@maxValue(0.1)` accepts JSON
`0.1`, because both sides round to the same `float32`. It also accepts `0.10000000000000001`,
which rounds to that `float32` too. A property that needs exact decimal comparison should use
`decimal` (`tsgo.Decimal`), which the specification compares without rounding.

Integer types and `tsgo.Integer`/`tsgo.Decimal` are compared exactly. TypeSpec rejects a bound
that is not a value of an integer property's type (`1.5` or `300` on an `int8`). The lowering
still handles one: it checks it exactly with `big.Rat`, under its own keyword and with its
declared bound.

IEEE rounding is axiomatised, not defined: `Spec.RoundBinary` with three facts.

- `RoundMonotone`: rounding is monotone.
- `RoundOverflow`: the result is infinite exactly when the magnitude reaches the type's
  overflow threshold.
- `RoundIdempotent`: rounding a value already in the type returns it.

`runtime/gomodel_test.go` checks the overflow thresholds and the rounding of Go constants and
decoded numbers against Go. `Consistency.dfy` shows that the four facts cannot contradict each
other: a function that satisfies all of them exists. `dafny audit` lists these and
`ScalarSpec.ExactText`, a predicate with no facts, as the only axioms of the proofs.

### Bugs the proofs found

Writing the proofs exposed these defects in the code the verified core replaced. In the checks:

- **Exclusive integer bounds were reported as inclusive ones.** `@minValueExclusive(5)` on an
  `int32` was checked as `x >= 6`, and a violation was reported as `minimum` with limit `6`.
- **`float32` bounds rejected their own number.** The value was widened to `float64` and
  compared with the `float64` bound. `float32(0.1)` widens to `0.10000000149011612`, so JSON
  `0.1` failed `@maxValue(0.1)`.
- **Limits too large for `int` on 32-bit platforms** compiled on 64-bit platforms only. The
  emitter now reports them as a diagnostic.

In the patterns:

- **Counts with a leading zero.** `^a{01}$` was copied to the Go code, where `{01}` is literal text,
  so `a` was rejected and `a{01}` accepted.
- **A package that panicked when it started.** Patterns that nest too deeply, or whose repetitions
  expand to too large an expression, passed generation.

In the routes:

- **The wrong operation answered.** With `/chain/a/b/{x}`, `/chain/{y}/b/c` and
  `/chain/{y}/b/d`, which operation answered `GET /chain/a/b/d` depended on the order of
  declaration.
- **Unreachable operations.** `/mixed/{name}.json` was never reached beside `/mixed/{id}`, nor an
  operation with a literal query value declared after the same path without one.
- **A server that did not start.** `HEAD /a/{x}` with `GET /a/b` made `ServeMux` panic, because a
  `GET` pattern also answers `HEAD`.
- **Redirects.** `ServeMux` could redirect a request that an operation accepts to the same path
  with a trailing slash.

In the URI templates:

- **The wrong text was bound.** `/users/{users}` bound the literal `users` to the parameter: the
  segment was found by name in the template text.
- **Paths that were read wrongly.** `{x}{y}`, `{x}-{y}` and `{.x}{.y}` compiled, and a greedy
  regular expression split the values at the wrong place. They are now refused.
- **Values that were refused.** A scalar `{.x*}` with the value `p.q`, and a scalar with a comma
  in a complex route, gave 400.
- **Query objects.** An optional exploded object became present because of unrelated names
  (`?debug=1`), two exploded objects took each other's names, and two open records both took
  every name.
- **Header arrays.** Items with a comma were written as they were, so the reader split them.
- **A path that reached the wrong operation.** `/x/%2F` reached the operation of `/x/` (the pattern
  `/x/{$}`), because `ServeMux` reads the segment `%2F` as a trailing slash.

In the headers and forms:

- **Header arrays read wrongly.** Empty elements (`a, ,b`) were read as items, and items lost
  Unicode spaces other than space and tab at their ends.
- **Values that changed on the way.** An empty item, or an item or header value with spaces at its
  ends, was written, and the recipient read another value. They are now refused.
- **An empty array in a form body** was written as nothing, and read back as absent. It is now
  refused.

In the numbers:

- **A duration that could not be used.** The smallest duration (`-9223372036.854775808` seconds)
  was accepted, and then `Std()` failed: negating it overflowed.
- **Durations that changed when written.** A duration written as a float could write a number
  that reads back as another duration. It is now refused.
- **Times that changed.** RFC 3339 date-times and `plainTime` with more than nine fraction digits
  were truncated; HTTP dates dropped fractions of a second; years after 9999 were written and then
  refused when read.

In the unions:

- **Values that decode and then cannot be encoded.** This happened to a variant that is a
  hierarchy with another discriminator, to a default variant without the discriminator, and to a
  hierarchy in which only some models declare it. The first now works; the others are diagnostics.
- **Repeated properties.** An additional property named like the discriminator was written beside
  it (`{"kind":"a","kind":"b"}`), and so was an envelope with the same name for both properties.
- **Unreachable variants.** Of two unions that contain each other, one was never tried for the
  variants of the other.

In the JSON of models:

- **Objects that wrote a name twice.** With `model A { a: string; }` and a `B extends A` whose
  property `b` is encoded as `a`, one value was read into both properties, and the encoded object
  could not be decoded.
- **Additional properties that were lost.** With `invisible-properties: ignore`, an additional
  property with the name of an invisible one passed `Validate`, was written, and was dropped when
  read.

In the defaults:

- **A server that crashed.** `model A { next?: A = #{}; }` compiled, and the first value without
  `next` made `ApplyDefaults` call itself until the program ran out of stack.
- **Defaults that were not applied**: those inside a model used as a parameter or as a part of a
  multipart body.

The proofs of handlers, and of the printer of regular expressions, found no wrong result. The proofs of whole values found none either. They
did show calls and loops over types with nothing to check, which are no longer generated.

To check that the theorems are not weaker than they read, `tools/dafny/mutants.json` lists bugs to
plant in the proven code: an exclusive bound checked as inclusive, a null value validated, a
wildcard that matches an empty segment, and others. CI plants each one and fails if every proof
still passes.

The proofs end at the plans that the TypeScript printer turns into Go text. `tools/printer-mutants.json`
lists bugs to plant in that printer: a parameter, property, default or check moved to another
field of the same Go type (so the Go still compiles), a step left out, an error ignored. For each,
`node tools/printer-mutants.mjs` rebuilds the emitter and runs the tests against Go, which must
fail. A bug caught only because the generated Go no longer compiles is marked as such.

## Files

| File | Role | Trusted? |
|---|---|---|
| `Spec.dfy` | What the constraints mean for JSON values, what a bound's decimal text denotes, IEEE rounding (axioms), and the reports a value must get (`SpecReports`). | Yes: it is the specification. Read it. |
| `GoModel.dfy` | The Go side: the Go types, one `Check` per runtime helper call, what each helper reports when run (`Reports`), UTF-8, and how values encode to and decode from JSON (`Encodes`, `Decodes`). | Yes: `Reports` must match `runtime/validate.go`; `Encodes` and `Decodes` must match `encoding/json` and the codecs. |
| `Lower.dfy` | The generator (`Lower`) and the proofs. | No: proven. |
| `Merge.dfy` | Merging constraints (`MergeConstraints`) and the proof. | No: proven. |
| `RegexSpec.dfy` | ECMAScript patterns (`Ecma`, `EcmaTest`), Go regular expressions (`Go`, `GoTest`), and what Go compiles (`GoCompiles`). | Yes: specification, and model of `regexp`. |
| `Regex.dfy` | The translation (`Translate`) and the proofs. | No: proven. |
| `ValidateSpec.dfy` | What there is to validate in a type (`Shape`, `Decl`), the violations of a value (`DeclFindings`), and what the generated statements do (`RunMethod`). | Yes: specification, and model of the generated Go. |
| `Validate.dfy` | The generator of `ValidateWith` bodies (`GenMethod`, `Needed`) and the proofs. | No: proven. |
| `RouteSpec.dfy` | Templates, which paths they match, which operation must answer a request (`MustAnswer`), and `http.ServeMux`: precedence, conflicts, `HEAD`, redirects. | Yes: specification, and model of `ServeMux`. |
| `Routes.dfy` | The route planner (`Plan`) and the proofs. | No: proven. |
| `HandlerSpec.dfy` | What can go wrong with a request (`World`), what must happen (`Expected`), and what the Go code of each step does (`Do`). | Yes: specification, and model of the generated Go. |
| `Handler.dfy` | The steps of a handler (`Plan`) and the proofs. | No: proven. |
| `OperationSpec.dfy` | What an operation does with a request, with the values (`Expected`), and how the generated handler passes values between its steps (`GoWorld`, `GoData`). | Yes: specification, and model of the generated Go. |
| `Operation.dfy` | The code the proven generators emit for an operation (`Emit`), and the proof that its handler does what `OperationSpec.Expected` says (`OperationCorrect`). | No: proven. |
| `ObjectSpec.dfy` | What the JSON of a type means (`Meaning`), JSON Merge Patch (`Patched`), the assumptions about the codecs of scalars (`Lawful`), and what the runtime and the generated statements do (`Decode`, `Encode`). | Yes: specification, and model of the Go code. |
| `Objects.dfy` | The generator of `MarshalJSON` and `UnmarshalJSON` bodies (`GenDecl`), the checks of names, and the proofs. | No: proven. |
| `DefaultsSpec.dfy` | What applying defaults means (`Filled`), which values a default can decode to (`Pattern`), and what the generated statements do (`RunMethod`). | Yes: specification, and model of the generated Go. |
| `Defaults.dfy` | The generator of `ApplyDefaults` bodies (`GenMethod`, `Needed`), the order of the defaults (`Rank`) and the proofs. | No: proven. |
| `UnionSpec.dfy` | JSON values, which kinds a type reads, which variant must be chosen (`MustChoose`, `MustChooseOne`), how a type uses the discriminator (`Layout`, `Encoding`), and the runtime and generated functions (`DecodeUnion`, `DecodeOneOf`, `Marshal`, `Unmarshal`). | Yes: specification, and model of the Go code. |
| `Unions.dfy` | The decisions (`Kinds`, `Layered`, `PlanOf`, `MayFail`) and the proofs. | No: proven. |
| `UriSpec.dfy` | RFC 6570 expansion (`Expand`), how Go reads a path (`Reads`, `Receive`, `Bind`, `SegmentAt`), and which names a query parameter reads (`Owns`, `Refuses`). | Yes: specification, and model of the runtime and the regular expression. |
| `Uris.dfy` | The plan of a path (`Plan`, `PartsOf`), the segment of a simple route (`SegmentIndex`), the names of query objects (`NamesFor`), and the proofs. | No: proven. |
| `ScalarSpec.dfy` | The values of numeric scalars (`Domain`), and what the codecs read and write (`Decode`, `Writes`). | Yes: specification, and model of `runtime/codec.go` and `runtime/scalars.go`. |
| `Scalars.dfy` | The Go type and codec of each number (`Plan`) and the proofs. | No: proven. |
| `ValueSpec.dfy` | The Go values of a number (`GoNum`), what the checks accept (`Accepts`), the digits `tsgo` reads from a decimal (`Parts`), and which members a Go type holds exactly (`HeldExactly`). | Yes: specification, and model of `runtime/validate.go`. |
| `Values.dfy` | The check of each scalar (`CheckOf`), the Go type of enum members (`EnumBase`), and the proofs. | No: proven. |
| `ParamSpec.dfy` | What a list header means (RFC 9110), and what the readers and writers of headers, cookies and form bodies do. | Yes: specification, and model of `runtime/server.go` and the generated form writer. |
| `Params.dfy` | The proofs. | No: proven. |
| `TemplateSpec.dfy` | How `ServeMux` sees the path of a request (`MuxPath`), and the paths a template can write (`Loose`, `Prefixed`, `Writable`). | Yes: specification, and model of `ServeMux`. |
| `Templates.dfy` | The segments of a template (`TemplateOf`) and the proofs. | No: proven. |
| `Server.dfy` | The tests that the generator prints for routes (`PathTest`), and the proof that a whole server routes as specified (`ServerRoutes`). | `PathTest` is trusted: it must match `GoServerGenerator.routeTest`. The rest is proven. |
| `Checks.dfy` | The regular expressions of generated code as Go reads their text (`Printed`), and the theorems about validation joined with those about patterns. | `Printed` is trusted: it must match how the emitter uses the printed text. The rest is proven. |
| `Consistency.dfy` | A model of the axioms of IEEE rounding. | No: proven. |
| `RegexTextSpec.dfy` | How Go's `regexp/syntax` reads the text of an expression (`GoReads`). | Yes: model of Go's parser. |
| `RegexText.dfy` | The printer (`Print`) and the proofs. | No: proven. |
| `../src/verified/dafny.generated.ts` | The modules above compiled to JavaScript, with the Dafny runtime. Generated; do not edit. | Dafny's compiler. |
| `../src/verified/constraints.ts`, `validate.ts`, `routes.ts`, `unions.ts`, `regex.ts`, `handler.ts`, `defaults.ts`, `objects.ts`, `uris.ts`, `scalars.ts`, `values.ts`, `templates.ts` | Convert the emitter's values to Dafny's and back. | Yes. |
| `../src/regex.ts` | Parses a pattern (with `@eslint-community/regexpp`), and resolves `\s`, `\p{…}` and classes that use them to code points with the JavaScript engine. | Yes. |
| `../src/validation.ts` | Describes each declaration to `Validate` (`declShape`) and prints its statements. | Yes. |
| `../src/objects.ts` | Describes each model to `Objects`, and prints its statements. | Yes. |
| `../src/defaults.ts` | Describes the types and the default values to `Defaults`, and prints its statements. | Yes. |
| `../src/unions.ts`, `emitUnion` and `emitDiscriminatedUnion` (`../src/declgen.ts`) | Describe the types of a union to `Unions`, and print its methods. | Yes. |
| `../src/uris.ts` | Describes the variables of a path to `Uris` (their characters and shapes), and prints the regular expression and the query names. | Yes. |
| `GoModelGenerator.stdScalar` (`../src/model.ts`) | Prints the Go type and codec of the plan of `Scalars`. | Yes. |
| `GoServerGenerator` (`../src/server.ts`) | Describes each URI template to `Templates` and the operations to `Routes`, and prints the patterns, the dispatchers, the tests of complex templates, the form writer and the steps of each handler (`emitHandlerStep`). | Yes. |
| `GoModelGenerator.emitConstraintChecks` and `mergeConstraints` (`../src/model.ts`) | Prints each `Check` as the helper call `GoModel` describes; maps merged bounds back to the emitter's values. | Yes. |

The trusted parts are these:

- the specification;
- the models of the runtime helpers, UTF-8, JSON, the generated statements and route tests,
  unions, regular expressions and Go's parser of them, `ServeMux`, the readers of paths, queries, headers,
  cookies and forms, and the codecs of numbers;
- the glue and the printers;
- the Dafny toolchain. Dafny 4.11's automatic induction for lemmas has proven a false lemma
  (`tools/dafny/induction-unsound.dfy` proves `false` with it). The proofs turn it off
  (`manual-lemma-induction` in `dfyconfig.toml`) and write out every induction step;
  `tools/dafny/dafny.mjs` refuses an `{:induction ...}` attribute, which would ask for it again.
  The bug is fixed in Dafny's development version (dafny-lang/dafny#6367, not yet released). The
  proofs also pass with its nightly build of 2026-12-20, where the false lemma is refused.

Each piece is small and mirrors the code it describes, so it can be checked by reading.

### What is trusted, in layers

"Trusted" means more than the six entries of `tools/dafny/trusted.json`. Those are only what
Dafny itself takes without proof. A reader who wants to know what a bug could hide behind should
check all of these layers:

1. **Dafny's axioms** (`tools/dafny/trusted.json`, checked by `dafny audit` in CI): the abstract
   IEEE rounding function with its four facts, and `ExactText`. Nothing else in the proofs is
   assumed by Dafny.
2. **The specifications** (the `*Spec.dfy` files marked "specification" in the table above): that
   they say what TypeSpec, RFC 6570, RFC 9110, RFC 7396 and ECMAScript mean. A wrong
   specification makes a theorem prove the wrong thing. They are read by people and compared
   with examples and other engines in tests.
3. **The models of Go** (the `*Spec.dfy` files marked "model"): that the runtime (`tsgo`),
   `encoding/json`, `regexp`, `http.ServeMux` and the generated statements do what the model
   says. Each model is compared with the real Go code by the tests in "How tests fit in".
4. **The premises of the theorems** (the table below): the `requires` of each theorem that is
   not proven from another theorem. The emitter checks the ones about its input before it uses a
   result; the others are about code outside the proofs or about the application's values.
5. **The adapters** (`src/verified/*.ts`): the glue that turns the emitter's declarations into
   Dafny values and the results back. `test/verified.test.ts` checks that values cross intact.
6. **The printers** (`src/*.ts`): the TypeScript that turns a proven plan into Go text, including
   the field each statement is printed for. Covered by the tests against Go and by the planted
   bugs of `tools/printer-mutants.json` (nightly).
7. **The toolchain**: Dafny 4.11 and Z3 4.12.1 (pinned, Z3 by checksum; Dafny's known unsound
   automatic induction is turned off and refused), the Dafny-to-JavaScript compiler that produces
   `dafny.generated.ts`, and the Go compiler.
8. **What is not proven at all**: see "What is not proven (yet)" below.

### What the theorems assume

The theorems are joined where one proves what another assumes (`Server.ServerRoutes`,
`Checks.ValidationFromText`, `Unions.UnionChoice`, `Operation.OperationCorrect`). These
assumptions remain. Each one is about code outside the proven generators or about the
application's values, and each one is tested or bounded. The axioms among them are checked
against `tools/dafny/trusted.json` by `dafny audit` in CI; the others are premises of the
theorems, visible in their `requires`:

| Assumption | Where | What it says | Tested by |
|---|---|---|---|
| The parser of patterns | `Checks`, `Regex` (`parse`) | `src/regex.ts` reads a pattern as ECMAScript does. | `test/regex.test.ts` |
| `Lawful(env)` | `Objects.RoundTrip`, `ReadBack` | The codec of a scalar, enum or union inside a model reads back what it wrote, and writes null only for null. `LawsHold` shows these can hold together. | `test/objects.test.ts`, `test/scalars.test.ts` |
| A default decodes to its pattern | `Defaults.DefaultsCorrect` (`Matches(dec(n), defaults[n])`) | The JSON of a default value decodes to the value `DefaultsSpec.Pattern` describes. | `test/defaults.test.ts` |
| `AllKindsHold(ds, codecs)` | `Unions.SkippedFails`, `UnionChoice` | A codec reads only JSON values of the kinds it is declared with. | `test/unions.test.ts` |
| A variant that does not decode fails | `Unions.UnionChoice` | The outcome of trying a variant agrees with `UnionSpec.Decodes`. | `test/unions.test.ts` |
| `ExactText` | `ScalarSpec` | The runtime reads exactly the numbers within its limits of digits and exponent, and refuses the others. | `test/scalars.test.ts` |
| IEEE rounding | `Spec.RoundBinary` | The four facts hold of float32 and float64 (`Consistency.dfy`: they cannot contradict each other). | `runtime/gomodel_test.go` |
| How ServeMux reads a path | `TemplateSpec.MuxPath`, `NoSlashSegment` | The segments it matches, each unescaped; `tsgo.Routable` refuses `%2F`. | `test/routes.test.ts`, `test/templates.test.ts` |
| Go's types | `Operation.OperationCorrect` (`Validate.Typed(sites, view)`) | The Go value at each site of a check has the Go type of that site, and a float there is finite. The compiler ensures the type; finiteness holds for values read from requests (see above). (`Validate.ValidationCorrect` still takes `SameValues`; `TypedSameValues` proves it from `Typed`.) | The Go compiler; `test/handler.test.ts` (a NaN reply) |
| The printer reads the right fields | `view`, and the field names that the printed Go uses | Each check, default and JSON property of a proven plan is printed for the Go field it belongs to, and each parameter goes to its own field. | `tools/printer-mutants.mjs` (fields swapped with others of the same type), `test/handler.test.ts`, `test/operation.test.ts` |
| The Go runtime as modelled | `OperationSpec` (`View`, `GoParam`, `GoBody`, `GoItem`, `Put`) | `tsgo.DecodeHeaderValue`, `tsgo.DecodeHeaderArray`, `tsgo.DecodeBody` and the JSON Lines reader return what the model says; a step changes only the fields the model says. | `test/operation.test.ts`, `test/handler.test.ts` |
| The reply has JSON | `Operation.OperationCorrect` (`Proper`) | The application returns a value whose leaves can be written. Go's types give the rest. Without this contract, a reply that cannot be encoded is still handled: nothing is written and `ResponseErrorHandler` gets it (`EncodingFailureHandled`). | `test/handler.test.ts`, `test/operation.test.ts` (a NaN reply) |

The other hypotheses of the theorems are checked by the emitter before it uses a result: a plan
was found (`Plan(...).Some?`, `Lower(...).Ok?`, `Rank(...).Some?`), or the input is well formed
(`Handler.WellFormed`, `Templates.NoEmptyLit`). When one does not hold, the emitter reports a
diagnostic or stops with an internal error; it never generates code from it.

## What is not proven (yet)

- **Parsing patterns.** The theorems start from the syntax tree of the pattern. The parser and the
  code points of `\s` and `\p{…}` are tested, not proven.
- **Checks other than declared constraints.** Where they run is proven; what they check is not.
  These are URLs, the discriminator of a union value, and the application's own checks
  (`validation-hooks`).
- **Requests outside the route theorem.** `ServeMux` first cleans paths such as `/a//b` and
  redirects. When no operation accepts a request, the response can be a 404, a 405 or a redirect.
  A path with a segment `%2F` gets 404.
- **Trying a variant.** The union theorems take the outcome of each variant as given: whether it
  decodes, is valid, and writes back the same JSON. They also take as given the JSON kinds that
  each codec reads, and how a model writes its properties.
- **Readers of path, query and cookie parameters, and the codecs of parameter texts.**
  `Operation.OperationCorrect` takes what they read as given (`OperationSpec.Elsewhere`, `text`).
  The header readers, and everything after the reading, are proven. Of the query readers,
  `tsgo.DecodeQueryList` (a list that is not exploded) is proven to read back what a client
  writes (`Uris.QueryListReadBack`), including keys and items that need escaping. Middlewares and the
  authentication hook are application code: a middleware can change a request after it was
  validated.
- **Form and multipart bodies, and the JSON Lines reader.** `OperationSpec` reads a JSON body,
  absent or present, and JSON Lines items as the model of the reader gives them. The reader itself
  (lines, their limits) and streamed responses are checked by fuzz tests
  (`runtime/streamfuzz_test.go`).
- **What a default value decodes to.** The proofs take as given that its JSON decodes to the value
  `Pattern` describes.
- **The codecs of scalars, enums and unions inside models.** The theorems about the JSON of models
  take as given that such a codec reads back what it wrote, and writes null only for null
  (`Lawful`; `LawsHold` shows that these assumptions do not contradict each other). A union without
  a discriminator can read a value as an earlier variant, so it is outside `RoundTrip`.
- **Requests that `ServeMux` changes.** It redirects paths with empty, `.` or `..` segments
  before any route reads them, so values that expand to such segments are outside `PathCorrect`.
- **The text of a header, cookie or form value.** How values are split, joined, trimmed and
  read back is proven; reading one value with its codec is not.
- **Dates and times as text.** RFC 3339, HTTP dates, `plainDate`, `plainTime` and ISO 8601
  durations are tested, not proven. The width of a float duration only limits which durations
  can be written: every duration Go writes reads back exactly.
- **Everything else the emitter generates**: XML, and the codecs of single values that are not
  numbers. Collecting the
  constraints from the decorators is also outside the proofs, because it reads TypeSpec's own APIs.
- **Values with no JSON form.** The theorem is about the JSON a value encodes to.
  - A float that is NaN or infinite has no JSON encoding (`json.Marshal` fails), so it is outside
    the theorem.
  - A JSON string with an unpaired surrogate escape (`"\ud800"`) holds no Unicode text, so it is
    outside the specification. Go decodes it as U+FFFD.

## How tests fit in

The proofs hold for every input, relative to the specifications and the models. Tests cover what
sits outside them:

- `test/verified.test.ts` checks two things:
  - The glue: that values cross between the emitter and Dafny intact.
  - `GoModel.Utf8Decode` against Go's own UTF-8 decoder, on every 1- and 2-byte sequence and on
    the 3- and 4-byte sequences around every boundary (more than 150,000 inputs). The model's
    encoder needs no test: the proven `DecodeEncode` and a faithful decoder determine it.
- `runtime/gomodel_test.go` pins the model to the Go code:
  - each clause of `GoModel.Reports` at its boundary, with the exact keyword and limit;
  - that `tsgo.RatBound` reads bound texts as `Spec.ParseDecimal` does;
  - the rounding axioms at the overflow thresholds;
  - how `encoding/json` decodes and encodes floats, integers and invalid UTF-8.
- `test/validation.test.ts` generates Go for random declarations and compares what it reports for
  random values with `ValidateSpec.DeclFindings`: the paths and their order.
- `test/routes.test.ts` compares `RouteSpec` with the real `ServeMux`: every small pattern against
  every small path, every pair of patterns for conflicts, and random plans with every request. It
  also compares `tsgo.MatchesRoute`, the test of a plain template, with `RouteSpec.Matches` on
  every small plain template and escaped path.
- `test/regex.test.ts` runs thousands of patterns on every short string with three engines: the
  JavaScript engine, `RegexSpec.EcmaTest`, and Go's `regexp` with the printed translation.
- `test/handler.test.ts` sends requests to generated handlers for every combination of outcomes
  (authentication, each input, the constraints, the reply, the server options), and compares what
  happens with `HandlerSpec.Expected`. Each parameter is sent with its own value, so a value bound
  to the field of another parameter of the same type is seen.
- `test/operation.test.ts` sends raw requests to a generated handler: list headers split over
  lines, defaults at every depth (one that breaks its own constraint, to show that defaults come
  before the checks), every violation of a request, and inputs that cannot be read. It also sends
  optional bodies that are absent, empty, `null` and malformed, JSON Lines bodies whose items fail
  (by their JSON, or by a default that breaks a constraint), and a reply with a NaN float. It
  compares what the application gets, the violations, and the JSON a client reads with the
  outcomes the declarations call for.
- `test/objects.test.ts` decodes random JSON with random models, also JSON with missing, repeated,
  null, undeclared and mistyped members, and compares what Go accepts and writes back with
  `ObjectSpec`. It checks `Patched` against the examples of RFC 7396.
- `test/defaults.test.ts` runs generated `ApplyDefaults` methods of random declarations on random
  values and compares the results with `DefaultsSpec.RunMethod`.
- `test/unions.test.ts` compares `UnionSpec` with Go: `tsgo.DecodeUnion` and
  `tsgo.DecodeOneOfUnion` for every sequence of up to five outcomes, and generated `UnmarshalJSON`
  and `MarshalJSON` methods for a variant of every layout. It also decodes JSON values of every
  kind with the codec of every variant of generated unions: a value of a kind that the variant
  does not declare never decodes, so a variant is skipped only where it would fail.
- `test/uris.test.ts` compares `UriSpec.Expand` with the examples of RFC 6570, sends the
  expansions of random templates to generated servers and compares the bound values with the
  model, compares thousands of raw reads with `Receive`, and checks the owners of query names. It
  compares `tsgo.DecodeQueryList` with `UriSpec.GoReadQueryList` on random raw queries.
- `test/scalars.test.ts` decodes boundary and random numbers with the Go code generated for every
  numeric scalar and encoding, and compares what Go holds and writes with `ScalarSpec`, in exact
  rational arithmetic.
- `test/values.test.ts` runs the generated checks of `safeint`, floats and `decimal128` on boundary
  and random values, compares them with an independent definition of decimal128, and checks that
  the members of enums arrive in Go exactly.
- `test/params.test.ts` sends random header lines, items, values and cookies through real HTTP
  connections, and form bodies through generated handlers, and compares what is read with
  `ParamSpec`.
- `test/templates.test.ts` sends random paths to a generated server and checks that every path the
  regular expression of an operation accepts reaches that operation, and that a segment `%2F`
  gets 404.
- `test/regex-text.test.ts` compares `RegexTextSpec.GoReads` with Go: for random texts in and
  around the syntax it reads, Go must match the same strings as the model's expression, and
  compile it within `GoCompiles`.
- `runtime/paramfuzz_test.go` checks the properties of `ParamSpec` on the Go code: what
  `FormatHeaderArray` writes reads back, and it refuses exactly the items a list cannot carry;
  the items of a list header do not depend on how its lines are split; `SetResponseHeader`
  refuses exactly the values that would not arrive as they are.
- `runtime/streamfuzz_test.go` checks the safety of streams on the Go code, against a reference:
  the application gets only the items of a JSON Lines body that decoded and passed their checks,
  in order, up to the first failure, which ends them and which the handler reports however much
  of the body it read; a response stream writes only items that encoded, in order, writes its
  status once, and a failure after the status aborts the connection instead of ending the
  response as if it were complete.
- The seeds of these fuzz tests run with every `go test`; `go test -fuzz=<name>` searches further.
- The emitter tests check the printers and everything not yet verified.

## Working on it

Dafny runs as a repo-local .NET tool (`dotnet-tools.json`, so you need the .NET 8 SDK). .NET 8 is past its end of life; moving to a supported .NET and a newer Dafny is tracked in
[docs/dafny-migration.md](../../../docs/dafny-migration.md).
The script downloads the Z3 solver once into `.tools/` and checks it against a pinned SHA-256.

```sh
node tools/dafny/dafny.mjs verify   # check the proofs
node tools/dafny/dafny.mjs build    # check, then regenerate src/verified/dafny.generated.ts
node tools/dafny/dafny.mjs check    # check, and fail if the generated file is stale (CI)
node tools/dafny/dafny.mjs mutants  # plant the bugs of mutants.json; each must fail a proof (CI)
node tools/dafny/dafny.mjs audit    # what the proofs trust must be the list in trusted.json
node tools/printer-mutants.mjs      # plant bugs in the Go printer; each must fail a test (nightly)
```

`verify`, `build` and `check` run the audit first. `dafny audit` finds every axiom, declaration
without a body, `assume`, `{:extern}` and `{:verify false}`; the check fails unless these are
exactly the entries of `tools/dafny/trusted.json`, each with what it states and what tests it.
Today they are the four IEEE rounding facts with the abstract rounding function, and `ExactText`.

Building and testing the emitter needs neither .NET nor Dafny, because the compiled core is
committed. After changing a `.dfy` file, run `build` and commit the regenerated file with it.

Keep each proof fast: split a slow one into lemmas rather than raising the time limit, because a
proof near its limit fails at random in CI. When you change proven code, add a bug to
`tools/dafny/mutants.json` that the new proof must catch. A mutant that only times out does not
count: state the broken step as its own lemma, so that it fails.

If you change a runtime helper in `runtime/validate.go`, or how the emitter prints a check,
update `GoModel.Reports` and `runtime/gomodel_test.go` to match. If you change how the statements
of `ValidateWith` are printed, update `ValidateSpec.RunMethod`. If you change `tsgo.DecodeUnion`, `tsgo.DecodeOneOfUnion`, or the
methods of discriminated unions, update `UnionSpec`. These are where the proofs meet
the Go code.
