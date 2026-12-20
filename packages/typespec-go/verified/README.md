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
decoded numbers against Go.

### Bugs the proofs found

Writing the proofs exposed these defects in the code the verified core replaced. In the checks:

- **Exclusive integer bounds were reported as inclusive ones.** `@minValueExclusive(5)` on an
  `int32` was checked as `x >= 6`, and a violation was reported as `minimum` with limit `6`.
- **`float32` bounds rejected their own number.** The value was widened to `float64` and
  compared with the `float64` bound. `float32(0.1)` widens to `0.10000000149011612`, so JSON
  `0.1` failed `@maxValue(0.1)`.
- **Limits too large for `int` on 32-bit platforms** compiled on 64-bit platforms only. The
  emitter now reports them as a diagnostic.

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

The proofs of whole values found no wrong result. They did show calls and loops over types with
nothing to check, which are no longer generated.

To check that the theorems are not weaker than they read, `tools/dafny/mutants.json` lists bugs to
plant in the proven code: an exclusive bound checked as inclusive, a null value validated, a
wildcard that matches an empty segment, and others. CI plants each one and fails if every proof
still passes.

## Files

| File | Role | Trusted? |
|---|---|---|
| `Spec.dfy` | What the constraints mean for JSON values, what a bound's decimal text denotes, IEEE rounding (axioms), and the reports a value must get (`SpecReports`). | Yes: it is the specification. Read it. |
| `GoModel.dfy` | The Go side: the Go types, one `Check` per runtime helper call, what each helper reports when run (`Reports`), UTF-8, and how values encode to and decode from JSON (`Encodes`, `Decodes`). | Yes: `Reports` must match `runtime/validate.go`; `Encodes` and `Decodes` must match `encoding/json` and the codecs. |
| `Lower.dfy` | The generator (`Lower`) and the proofs. | No: proven. |
| `Merge.dfy` | Merging constraints (`MergeConstraints`) and the proof. | No: proven. |
| `ValidateSpec.dfy` | What there is to validate in a type (`Shape`, `Decl`), the violations of a value (`DeclFindings`), and what the generated statements do (`RunMethod`). | Yes: specification, and model of the generated Go. |
| `Validate.dfy` | The generator of `ValidateWith` bodies (`GenMethod`, `Needed`) and the proofs. | No: proven. |
| `RouteSpec.dfy` | Templates, which paths they match, which operation must answer a request (`MustAnswer`), and `http.ServeMux`: precedence, conflicts, `HEAD`, redirects. | Yes: specification, and model of `ServeMux`. |
| `Routes.dfy` | The route planner (`Plan`) and the proofs. | No: proven. |
| `../src/verified/dafny.generated.ts` | The modules above compiled to JavaScript, with the Dafny runtime. Generated; do not edit. | Dafny's compiler. |
| `../src/verified/constraints.ts`, `validate.ts`, `routes.ts` | Convert the emitter's values to Dafny's and back. | Yes. |
| `../src/validation.ts` | Describes each declaration to `Validate` (`declShape`) and prints its statements. | Yes. |
| `GoServerGenerator` (`../src/server.ts`) | Splits each URI template into segments for `Routes`, and prints the patterns, the dispatchers and the tests of complex templates. | Yes. |
| `GoModelGenerator.emitConstraintChecks` and `mergeConstraints` (`../src/model.ts`) | Prints each `Check` as the helper call `GoModel` describes; maps merged bounds back to the emitter's values. | Yes. |

The trusted parts are these:

- the specification;
- the models of the runtime helpers, UTF-8, JSON, the generated statements and `ServeMux`;
- the glue and the printers;
- the Dafny toolchain.

Each piece is small and mirrors the code it describes, so it can be checked by reading.

## What is not proven (yet)

- **Pattern semantics.** The proofs hold for any regular-expression semantics, under the
  hypothesis `RegexFaithful`: the RE2 translation (`src/regex.ts`) matches the UTF-8 encoding
  of a string exactly when the declared pattern matches the string's code points.
- **Checks other than declared constraints.** Where they run is proven; what they check is not.
  These are literal and enum values, finite floats, `safeint`, `decimal128`, URLs, the
  discriminator of a union value, and the application's own checks (`validation-hooks`).
- **Requests outside the route theorem.** `ServeMux` first cleans paths such as `/a//b` and
  redirects. When no operation accepts a request, the response can be a 404, a 405 or a redirect.
- **Complex templates.** The route theorem takes as given that the test of a template such as
  `/files/{name}.json` only accepts paths that match its `ServeMux` pattern (`Consistent`).
- **Everything else the emitter generates**: decoding, encoding, choosing a union variant,
  defaults, and the order of the steps in a handler. Collecting the constraints from the
  decorators is also outside the proofs, because it reads TypeSpec's own APIs.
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
  every small path, every pair of patterns for conflicts, and random plans with every request.
- The emitter tests check the printers and everything not yet verified.

## Working on it

Dafny runs as a repo-local .NET tool (`dotnet-tools.json`, so you need the .NET 8 SDK).
The script downloads the Z3 solver once into `.tools/` and checks it against a pinned SHA-256.

```sh
node tools/dafny/dafny.mjs verify   # check the proofs
node tools/dafny/dafny.mjs build    # check, then regenerate src/verified/dafny.generated.ts
node tools/dafny/dafny.mjs check    # check, and fail if the generated file is stale (CI)
node tools/dafny/dafny.mjs mutants  # plant the bugs of mutants.json; each must fail a proof (CI)
```

Building and testing the emitter needs neither .NET nor Dafny, because the compiled core is
committed. After changing a `.dfy` file, run `build` and commit the regenerated file with it.

Keep each proof fast: split a slow one into lemmas rather than raising the time limit, because a
proof near its limit fails at random in CI. When you change proven code, add a bug to
`tools/dafny/mutants.json` that the new proof must catch. A mutant that only times out does not
count: state the broken step as its own lemma, so that it fails.

If you change a runtime helper in `runtime/validate.go`, or how the emitter prints a check,
update `GoModel.Reports` and `runtime/gomodel_test.go` to match. If you change how the statements
of `ValidateWith` are printed, update `ValidateSpec.RunMethod`. These are where the proofs meet
the Go code.
