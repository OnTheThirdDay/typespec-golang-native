# Changelog

All notable changes to `@onthethirdday/typespec-go` are recorded here. The package follows
[Semantic Versioning](https://semver.org/). While the major version is 0, a minor release can
contain breaking changes; a patch release does not.

Changes that affect generated code are called out, because regenerating with a new version can
change the generated Go API, its wire behaviour or its runtime. Packages that share declarations
(`export-contract`, `external`) must be regenerated with the same version.

## [Unreleased]

## [0.4.3] - 2026-12-23

No changes to generated code or runtime behaviour.

### Documentation

- The README is an overview: design, installation, a quick start, capabilities, the scope of the
  proofs and performance. The reference material it held (options, type mappings, validation,
  the server, errors, diagnostics, shared packages) is unchanged, in
  [docs/](docs/README.md).

## [0.4.2] - 2026-12-22

### Fixed

- Readable messages list the JSON types of a union in the declaration order of its variants
  again: `string | string[]` gives "must be a string or an array". Since 0.4.0 they were sorted
  by kind ("must be an array or a string"). Which variants are chosen is unchanged. Regenerate
  to get the fix.
- `tsgo.DurationOf` no longer converts through `uint64`, which gosec reported as possible
  integer overflow (G115). The conversions were safe, and the results are unchanged.

## [0.4.1] - 2026-12-22

### Changed

- Validation is up to six times faster and allocates far less: the runtime builds the JSON
  Pointer of a position only when a violation or a hook needs it, not for every check. The
  violations reported are unchanged. Regenerate to get the new runtime.
- Decoding JSON bodies is up to six times faster: objects and arrays are split in one pass
  without copies, and plain integers and strings skip `math/big` and `encoding/json`. What is
  accepted and every error are unchanged: anything else goes to the previous code, and tests
  compare the two on random and fuzzed input. Regenerate to get the new runtime.
- Writing JSON is faster: strings and property names that need no escaping are written as they
  are, without `encoding/json`, and reading an object of up to four properties needs less memory.
  A request with a JSON body and its response now take about half the allocations and 13 to 35%
  less time. The bytes written are unchanged: anything that needs escaping goes to the previous
  code, and tests compare the two on random and fuzzed strings. Regenerate to get the new runtime.
- Custom codecs: the `data` given to `Decode` is now part of the request body, not a copy. Copy
  what the decoded value keeps, as `json.Unmarshaler` requires, and do not modify `data`.
  `ObjectReader.Raw`, `ReadRawRequired` and `DecodeTuple` return copies.
- `tools/bench` compares generated handlers with handwritten `net/http` handlers that do the same
  work. Decoding JSON bodies is now most of the remaining cost ([tools/bench/README.md](../../tools/bench/README.md)).
- The routing of a whole server is proven from the URI templates of its operations to the
  operation that answers a request, with the tests that the generator prints
  ([verified/README.md](verified/README.md)). The proof no longer assumes that these tests are
  consistent with the `ServeMux` patterns. Generated code is unchanged.
- Validation is proven from the declared patterns to the reports of whole values, with the
  regular expressions as generated code holds them, and the choice of a union variant with the
  variants that generated code skips. The assumptions that remain are listed in
  [verified/README.md](verified/README.md).
- A whole operation is proven from the raw request to the answer, with the values: the
  application gets exactly the meaning of the parameters and body with their defaults filled in,
  a request with violations is refused with all of them, and a client reads a response as the
  value the application returned. The proof joins the handler steps with the proofs of decoding,
  defaults, validation and encoding ([verified/README.md](verified/README.md)). Generated code is
  unchanged.
- The operation proof now covers how the generated handler passes values from step to step (the
  application gets the fields as read, with defaults, after validation), optional bodies (absent,
  empty, `null` and malformed), JSON Lines items (an item that fails never reaches the
  application, and nothing after it does), and replies that cannot be encoded (nothing is written
  and `ResponseErrorHandler` gets the error). The proof that checks see the right values no
  longer assumes it: it follows from Go's types. Reading a query list that is not exploded
  (`tsgo.DecodeQueryList`) is proven. Generated code is unchanged.
- Bugs planted in the TypeScript that prints the Go (`tools/printer-mutants.mjs`) must make the
  tests against Go fail: parameters, properties, defaults and checks moved to another field of the
  same Go type, steps left out, errors ignored. To catch all of them, the handler test now sends
  each parameter with its own value, and the validation test always declares fields of the same
  type with different checks.
- The axioms of the proofs are shown not to contradict each other.
- The proofs also pass with the nightly build of Dafny, which fixes the soundness bug of automatic
  induction. A few quantified variables now have their types written out, which both versions
  need.
- A new test sends raw requests to a generated handler and checks the values the application gets,
  the violations of refused requests and the response a client reads.
- New tests compare `tsgo.MatchesRoute` with the route model, and check that every variant of a
  generated union is skipped only for values it would not decode.
- New fuzz tests check the header readers and writers against the proven properties, and the
  safety of request and response streams.

## [0.4.0] - 2026-12-21

### Changed

- The bodies of `ValidateWith` methods come from a generator proven correct with Dafny
  ([verified/README.md](verified/README.md)): for every schema and value they report exactly the
  declared constraints that are violated, at every depth, with their paths. Generated code no
  longer calls or loops over types that have nothing to validate. What is reported is unchanged.
- The `http.ServeMux` patterns of a server, and the choice between operations that match the same
  path, are proven correct. Generated routes of overlapping operations change.
- The order of the steps in generated HTTP handlers is proven correct: authentication, decoding,
  defaults, validation, the application, the checks of its response. The steps are unchanged.
- The bodies of `MarshalJSON` and `UnmarshalJSON` methods of models are proven correct: they accept
  exactly the JSON the model allows, keep absent, null and set properties apart, and read back what
  they wrote.
- A model with two properties of the same JSON name, one of them inherited, is now a diagnostic. It
  wrote the name twice.
- The bodies of `ApplyDefaults` methods are proven correct: they set exactly the absent properties
  that declare a default, at every depth. A default that contains itself
  (`model A { next?: A = #{}; }`) is now a diagnostic. `ApplyDefaults` never returned for it.
- The translation of patterns to Go regular expressions is proven correct. The text of some
  generated expressions changes (`.` and counts), not what they match. Patterns that Go cannot
  compile, because they nest too deeply or expand to too large an expression, are diagnostics.
- The runtime has the new functions `tsgo.MatchesRoute` and `tsgo.CheckNoProperty`, which generated
  code uses.
- The choice of a union's variant, and how discriminators are written and read, are proven correct.
- Unions that could not be read back are now diagnostics: a union that is one of its own variants;
  one name for the discriminator and the envelope property; without an envelope, a hierarchy in
  which only some models declare the discriminator, or a default variant that does not declare it.
  Such code compiled, but encoding failed or lost the discriminator, or a variant was never tried.
- How path variables and query objects are read is proven correct: for every accepted URI
  template, the path a client builds from it binds each variable to its value, and each query name
  goes to one parameter. Templates in which different values give the same path (`{x}{y}`,
  `{x}-{y}`, `{.x}{.y}`) are now diagnostics, and so are two query parameters that would read the
  same names. Templates with several variables are accepted when their values can be told apart,
  also with optional, composite, `+` and `.` expansions. A label or reserved expansion whose items
  may contain its separator gets the warning `ambiguous-expansion`.
- A required exploded query object whose names are all absent is read as an empty object.
- The Go type and codec of every number (numeric scalars, and instants and durations written as
  numbers) are proven: every value of the type arrives unchanged (only `float` is rounded to a
  `float64`), a number outside the Go type is refused, and what Go writes reads back.
- Numbers inside strings and parameters must be JSON numbers for floats and `integer`, as for the
  other integers: `+1`, `.5`, `1.`, `01` and surrounding spaces are refused.
- Runtime API: `tsgo.DecodePathValue`, `DecodePathReserved`, `DecodePathArray`, `PathStyle`,
  `QueryPairs` and `PairValue` are removed. `tsgo.ParseExpansionValue`, `QueryObject` and
  `QueryRecord` take new arguments. New: `QueryNames`, `OnlyNames`, `ExceptNames` and
  `DecodeQueryObject`.
- The checks of numeric scalars beyond their Go type (finite floats, `safeint`, `decimal128`) and
  the Go type of the members of enums and literal types are proven correct.
- How headers, cookies and form bodies are read and written is proven correct. Header arrays are
  read as RFC 9110 says: empty elements are ignored, and only spaces and tabs around elements are
  removed.
- `tsgo.FormatHeaderArray` refuses an empty item and items with spaces or tabs at their ends, and
  `tsgo.SetResponseHeader` refuses values with spaces or tabs at their ends: the recipient would
  read another value. Writing a form body with an empty array fails: the body would read back
  without the field.
- The routes of URI templates that `ServeMux` cannot express are proven correct, and so is the
  text of every generated regular expression: Go reads it as the translated pattern. Generated
  regular expressions are unchanged.
- Runtime API: new `tsgo.Routable` and `tsgo.SlashSegment`. `RegisterHandlers` wraps every handler
  in `tsgo.Routable`.

### Fixed

- A path with a segment `%2F` could reach another operation: `/x/%2F` reached the operation of
  `/x/`, because `ServeMux` reads the segment as a trailing slash. Such a path now gets 404.
- Header arrays read empty elements (`a, ,b`) as items, and removed Unicode spaces other than space
  and tab from the ends of items.
- An empty array in a form body was written as nothing, so it was read back as absent.
- A union with a literal type that no Go type holds crashed the emitter. It now reports the
  diagnostic of the literal type.
- With `invisible-properties: ignore`, an additional property with the name of an invisible property
  is an error in `Validate` and when encoding. It was sent, and dropped by the reader.
- Defaults inside a model used as a parameter, or as a part of a multipart body, are applied.
- Counts with a leading zero in a pattern (`^a{01}$`) are counts. They matched the literal text
  `{01}`.
- Which operation answers no longer depends on the order of declaration. With `/a/b/{x}`,
  `/{y}/b/c` and `/{y}/b/d`, a request for `/a/b/d` could reach the third operation instead of the
  first.
- `/files/{name}.json` is reached beside `/files/{id}`, and an operation with a literal query value
  is reached when it is declared after the same path without one.
- A server with `HEAD /a/{x}` and `GET /a/b` no longer panics when its handler is created.
- A request that an operation accepts is no longer redirected to the path with a trailing slash.
- A variant of a `@discriminated` union that is itself a `@discriminator` hierarchy can be encoded
  when its discriminator has another name.
- An additional property named like the discriminator is no longer written beside it. Encoding
  fails, and `Validate` reports it.
- A model with several discriminator values (`kind: "circle" | "ellipse"`) generates code that
  compiles, with a variant for each value.
- `/users/{users}` binds the path segment, not the literal text `users`.
- `{.x*}` with a scalar value such as `p.q`, and a scalar with a comma in a complex route, are
  read; they gave 400.
- An optional exploded query object stays absent when only unrelated names are sent
  (`?debug=1`). Two exploded objects no longer take each other's names.
- A model without properties as a query parameter generates code that compiles.
- A response header array whose items contain a comma fails to encode. The items were written as
  they were, and read back split.
- The smallest duration (`-9223372036.854775808` seconds) can be used after it is read. `Std()`
  failed.
- A duration written as a float number fails to encode when the number would read back as another
  duration.
- RFC 3339 date-times and `plainTime` with more than nine fraction digits are refused. The extra
  digits were dropped.
- HTTP dates with fractions of a second, and date-times after the year 9999, fail to encode. The
  fraction was dropped, and the year was written and then refused when read.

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

- Readable validation diagnostics (see [Diagnostics](docs/diagnostics.md)).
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
