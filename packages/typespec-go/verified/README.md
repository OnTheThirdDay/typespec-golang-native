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

Writing the proofs exposed three defects in the code the verified core replaced:

- **Exclusive integer bounds were reported as inclusive ones.** `@minValueExclusive(5)` on an
  `int32` was checked as `x >= 6`, and a violation was reported as `minimum` with limit `6`.
- **`float32` bounds rejected their own number.** The value was widened to `float64` and
  compared with the `float64` bound. `float32(0.1)` widens to `0.10000000149011612`, so JSON
  `0.1` failed `@maxValue(0.1)`.
- **Limits too large for `int` on 32-bit platforms** compiled on 64-bit platforms only. The
  emitter now reports them as a diagnostic.

Planted bugs in the generator and the merge make verification fail. Each of these was tried:

- dropping the exclusive flag;
- comparing a `float32` bound in `float64`;
- swapping two checks;
- an off-by-one when dropping bounds every value satisfies;
- flooring a non-integer bound;
- dropping a pattern;
- emitting `maxLength` for `minLength`;
- the wrong conversion for a `tsgo.Decimal`;
- keeping the looser of two merged bounds.

## Files

| File | Role | Trusted? |
|---|---|---|
| `Spec.dfy` | What the constraints mean for JSON values, what a bound's decimal text denotes, IEEE rounding (axioms), and the reports a value must get (`SpecReports`). | Yes: it is the specification. Read it. |
| `GoModel.dfy` | The Go side: the Go types, one `Check` per runtime helper call, what each helper reports when run (`Reports`), UTF-8, and how values encode to and decode from JSON (`Encodes`, `Decodes`). | Yes: `Reports` must match `runtime/validate.go`; `Encodes` and `Decodes` must match `encoding/json` and the codecs. |
| `Lower.dfy` | The generator (`Lower`) and the proofs. | No: proven. |
| `Merge.dfy` | Merging constraints (`MergeConstraints`) and the proof. | No: proven. |
| `../src/verified/dafny.generated.ts` | `Spec`, `GoModel`, `Lower` and `Merge` compiled to JavaScript, with the Dafny runtime. Generated; do not edit. | Dafny's compiler. |
| `../src/verified/constraints.ts` | Converts the emitter's values to Dafny's and back. | Yes. |
| `GoModelGenerator.emitConstraintChecks` and `mergeConstraints` (`../src/model.ts`) | Prints each `Check` as the helper call `GoModel` describes; maps merged bounds back to the emitter's values. | Yes. |

The trusted parts are these:

- the specification;
- the model of the runtime helpers, UTF-8 and JSON;
- the glue and the printer;
- the Dafny toolchain.

Each piece is small, and each mirrors the code it describes line by line, so it can be checked by reading.

## What is not proven (yet)

- **Pattern semantics.** The proofs hold for any regular-expression semantics, under the
  hypothesis `RegexFaithful`: the RE2 translation (`src/regex.ts`) matches the UTF-8 encoding
  of a string exactly when the declared pattern matches the string's code points.
- **Where the checks run.** The proofs cover the checks for one value. That each property's
  checks run on that property, under the right path, and that every constrained property gets
  its checks, is the next part to verify.
- **Everything else the emitter generates**: decoding, encoding, unions, defaults and the
  server. Collecting the constraints from the decorators is also outside the proof, because it
  reads TypeSpec's own APIs.
- **Values with no JSON form.** The theorem is about the JSON a value encodes to.
  - A float that is NaN or infinite has no JSON encoding (`json.Marshal` fails), so it is outside
    the theorem.
  - A JSON string with an unpaired surrogate escape (`"\ud800"`) holds no Unicode text, so it is
    outside the specification. Go decodes it as U+FFFD.

## How tests fit in

The proofs say that `Lower` and `MergeConstraints` are right for every input, relative to
`Spec` and `GoModel`. Tests cover what sits outside the proofs:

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
- The emitter tests check the printer and everything not yet verified.

None of these re-check the logic the proofs cover.

## Working on it

Dafny runs as a repo-local .NET tool (`dotnet-tools.json`, so you need the .NET 8 SDK).
The script downloads the Z3 solver once into `.tools/` and checks it against a pinned SHA-256.

```sh
node tools/dafny/dafny.mjs verify   # check the proofs
node tools/dafny/dafny.mjs build    # check, then regenerate src/verified/dafny.generated.ts
node tools/dafny/dafny.mjs check    # check, and fail if the generated file is stale (CI)
```

Building and testing the emitter needs neither .NET nor Dafny, because the compiled core is
committed. After changing a `.dfy` file, run `build` and commit the regenerated file with it.

Every proof verifies within 2 seconds (`--verification-time-limit 2`). Keep it that way. Split a
slow proof into lemmas rather than raising the limit, because a proof near its limit fails at
random in CI.

If you change a runtime helper in `runtime/validate.go`, or how the emitter prints a check,
update `GoModel.Reports` and `runtime/gomodel_test.go` to match. `Reports` is where the proofs
meet the Go code.
