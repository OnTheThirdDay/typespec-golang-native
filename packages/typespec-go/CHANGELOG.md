# Changelog

All notable changes to `@onthethirdday/typespec-go` are recorded here. The package follows
[Semantic Versioning](https://semver.org/). While the major version is 0, a minor release can
contain breaking changes; a patch release does not.

Changes that affect generated code are called out, because regenerating with a new version can
change the generated Go API, its wire behaviour or its runtime. Packages that share declarations
(`export-contract`, `external`) must be regenerated with the same version.

## [Unreleased]

### Changed

- The bodies of `ValidateWith` methods come from a generator proven correct with Dafny
  ([verified/README.md](verified/README.md)): for every schema and value they report exactly the
  declared constraints that are violated, at every depth, with their paths. Generated code no
  longer calls or loops over types that have nothing to validate. What is reported is unchanged.
- The `http.ServeMux` patterns of a server, and the choice between operations that match the same
  path, are proven correct. Generated routes of overlapping operations change.
- The runtime has a new function, `tsgo.MatchesRoute`, which generated servers use.

### Fixed

- Which operation answers no longer depends on the order of declaration. With `/a/b/{x}`,
  `/{y}/b/c` and `/{y}/b/d`, a request for `/a/b/d` could reach the third operation instead of the
  first.
- `/files/{name}.json` is reached beside `/files/{id}`, and an operation with a literal query value
  is reached when it is declared after the same path without one.
- A server with `HEAD /a/{x}` and `GET /a/b` no longer panics when its handler is created.
- A request that an operation accepts is no longer redirected to the path with a trailing slash.

## [0.3.1] - 2026-12-20

No changes to generated code or runtime behaviour. The README is rewritten to be shorter and
plainer. In the vendored runtime only comments change: those of `tsgo.Unsatisfiable`,
`tsgo.RatBound`, `tsgo.MinimumRat` and `tsgo.MaximumRat` now say what they check and how
generated code uses them.

## [0.3.0] - 2026-12-20

### Changed

- The checks generated for length, item, pattern and value constraints come from a lowering
  proven correct with Dafny ([verified/README.md](verified/README.md)), and so is merging the
  constraints of a scalar chain. For every schema and every value, the checks report exactly the
  declared constraints the value's JSON violates, with the constraint's keyword and declared
  limit, in a fixed order. The vendored `tsgo/THIRD_PARTY_NOTICES.md` now also lists the Dafny
  runtime, which the emitter includes. The emitter depends on `bignumber.js` (used by the
  compiled proofs).
- Bounds on `float32` and `float64` properties are specified: the JSON number and the bound are
  both rounded to the property's type, then compared. Use `decimal` for exact comparison.
- Generated code no longer calls `tsgo.Unsatisfiable`, which stays in the runtime. TypeSpec
  rejects integer bounds that are no value of the property's type; should one reach the emitter,
  it is checked exactly with `tsgo.MinimumRat`/`MaximumRat`.

### Fixed

- Exclusive bounds on integer properties are reported as `exclusiveMinimum`/`exclusiveMaximum`
  with the declared bound. `@minValueExclusive(5)` on an `int32` used to be reported as
  `minimum` with limit `6`.
- A bound on a `float32` property accepts the number it names. `@maxValue(0.1)` used to reject
  JSON `0.1`, because the value was widened to `float64` (`0.10000000149011612`) and compared with
  the `float64` bound.
- A `@minLength`, `@maxLength`, `@minItems` or `@maxItems` limit above 2147483647 is reported
  as `unsupported-type`. It used to generate Go code that does not compile on 32-bit platforms.

## [0.2.0] - 2026-12-09

### Added

- Readable validation diagnostics (see [Diagnostics](README.md#diagnostics)).
  - Runtime APIs: `tsgo.Diagnose`, `tsgo.DiagnoseRequest`, `Report` (`Problems`, `Generated`,
    `Add`, `Suppress`, `WriteProblem`), `Diagnostic.Format`, `tsgo.FormatPath`,
    `tsgo.DiagnosticRequestErrorHandler`, and the diagnostic source contract
    (`DiagnosticSource`, `JSONSource`, `WithDiagnosticSource`).
  - Problems carry typed paths (`tsgo.Path`, where index `0` and key `"0"` differ), key/value
    distinction, documented English messages, the original JSON text and byte offset of the
    offending value (withheld unless `ExposeValues`), union variant context and object field
    lists.
  - They are ordered as the client wrote them, missing properties at the end of their object.
  - Application problems can replace or suppress generated ones by typed path, for presentation
    only.
  - Statuses, default responses, decoding, validation, union selection and hooks are unchanged.
- Emitter option `diagnostics`. It generates labels, object names, field lists and declared
  values, and records the JSON body as the default diagnostic source. Generated code is
  unchanged without it. It is a representation option of shared packages, recorded in contracts
  only when enabled.
- Decorators `@TypeSpecGo.label` (union variants, models, unions; property templates such as
  `"{type} {version}"`) and `@TypeSpecGo.objectName` (models). Invalid and ambiguous labels are
  compiler errors (`invalid-label`). The Structured Output emitter accepts both decorators.
- Example `examples/diagnostics`: a server with a custom diagnostic source for normalized bodies
  and application subtree replacement.

### Changed

- Runtime: new fields in public structs. Code that builds them with unkeyed composite literals
  must name the fields:
  - `DecodeProblem.Declared`;
  - `ValidationError.Segments` and `Variants` (not serialized);
  - `UnionVariant.Label` and `Types`;
  - `VariantError.Label`;
  - `Problem.Diagnostics` and `Incomplete` (omitted when empty).

  `ValidationError` is no longer comparable with `==`, because its typed path is a slice. Tests
  that compare validation errors with `reflect.DeepEqual` also see `Segments` and `Variants`.
  Compare the fields you need.

  New runtime files: `diagnostics.go`, `diagsource.go`, `readable.go`, `report.go`. Packages
  sharing declarations must be regenerated with the same version (the runtime hash changes).
- Runtime: JSON Pointer escaping no longer builds a replacer per path segment. This removes
  allocations from validation of successful requests.

## [0.1.4] - 2026-11-30

### Fixed

- Union declarations had a blank line between their doc comment and `type … struct` (since
  0.1.2), so Go did not attach the comment (`go doc`, gopls, pkg.go.dev showed none). The tests now
  check every generated declaration's comment with `go/ast`. Generated code changes: the blank
  line is removed.
- Decoding errors of undiscriminated unions identify the variant the input was meant for in more
  cases, keeping every collected error of that variant with its variant metadata:
  - a variant whose constants include another matching variant's (`type: "entry"; version: 2`
    over `type: "entry"`) is identified instead of reporting both;
  - constants named through a union variant (`type: EventType.created`) identify variants; such
    properties keep their Go fields;
  - when no variant matches, the constant that rules them out is reported (`version: 3` among
    variants of `type: "entry"`), with each expected value once, instead of the first constant
    that every variant declares.

  Which variant is accepted is unchanged. Generated code changes for unions whose variants have
  constants named through union variants (their `Consts`).

## [0.1.3] - 2026-11-30

Support for TypeSpec descriptions imported from OpenAPI, checked against the Petstore,
PokéAPI, GitHub REST and OpenAI contracts of typespec-axum-emitter (`examples/petstore`,
`examples/pokeapi`, `npm run test:real-world`).

- OpenAPI's `@oneOf`, on a union or on a property with an inline union: a value must be valid for
  exactly one variant; input that several variants accept is rejected when decoding
  (`tsgo.DecodeOneOfUnion`). Generated code changes only for such unions.
- `@body body: void` declares that there is no body, in requests, responses and response models.
- Unix timestamps and numeric durations encoded as `integer` or `safeint` (as int64).
- Object-valued fields of `application/x-www-form-urlencoded` bodies (models, unions, records,
  arrays of models) are JSON text, OpenAPI's default (`tsgo.JSONText`).
- Nullable parameters (`@query after?: string | null`) are bound as their non-null type, since
  parameters cannot carry null; they used to be rejected.
- Union-typed parameters of scalars and arrays of scalars (`string | string[]`, `integer |
  string`) are sum types bound by the union policy (`tsgo.BindUnionParam`).
- Routes that overlap without one being more specific, which `ServeMux` rejects, share one
  pattern and are dispatched literal segment first; they used to be rejected.
- A clearer diagnostic for `text/event-stream` bodies that are models instead of `SSEStream`.

### Fixed

- A type the emitter cannot represent inside an HTTP operation crashed the compilation instead of
  being reported as a diagnostic.
- Nested collections (`T[][]`, records of records, arrays of records) reused the loop variables of
  the enclosing collection: validation of `T[][]` did not compile (and reported the outer index
  twice), and defaults of nested records were written back to the wrong collection. Generated
  code changes for such properties.

## [0.1.2] - 2026-11-30

- Option `default-getters`: optional properties with a declared default get `Get<Field>() T`,
  which returns the stored value or a fresh copy of the default (an explicit null is kept).
- Option `union-accessors`: unions get `Get<Field>() (T, bool)` for each property that every
  variant has with the same Go type, nullability and presence, including nested, discriminated
  and polymorphic unions and shared package types. Other shared properties are listed in the
  union's doc comment.
- Both options are off by default; generated code without them is unchanged. They are
  representation options of shared packages, recorded in contracts only when enabled.

### Fixed

- Properties, parameters and response headers spelled like a generated method no longer produce
  Go that does not compile: a model property `validateWith` is now the field `ValidateWith_`, a
  `marshalResponseJSON` property of a model with response nulls is `MarshalResponseJSON_`, a
  `validateWith` parameter is `ValidateWithParam`, and a response header named like the
  variant's `Visit<Operation>Response` method gets the suffix `Header`. Fields that compiled
  before keep their names.

## [0.1.1] - 2026-11-29

No changes to the emitter, its runtime or generated code. This release is the first one
published through npm trusted publishing (OIDC), with provenance.

## [0.1.0] - 2026-11-29

Initial public release, for TypeSpec 1.18 (`@typespec/compiler` and `@typespec/http` ~1.18.0)
and Go ≥ 1.24.

- Go data models for TypeSpec models, enums, unions (including discriminated unions), records,
  arrays, tuples and scalars, with JSON and XML serialization, defaults and validation.
- A strict `net/http` server (`generate-server`) with typed request and response objects,
  parameter binding, content negotiation, JSON, XML, multipart, form, text, SSE and JSON Lines
  bodies, authentication hooks and collected request errors.
- A vendored runtime (`tsgo/`) that depends only on the Go standard library, or a shared runtime
  imported from another generated package (`runtime: import`).
- Shared packages: declarations generated once and imported by other specifications through
  `export-contract` and `external`, checked by contract format 4.
- File layouts (`single`, `per-namespace`, `per-source-file`) with a manifest that removes stale
  outputs, and deterministic, gofmt-clean output.
- Fail-closed diagnostics: a construct that cannot be represented exactly is reported at its
  declaration and nothing is written.
