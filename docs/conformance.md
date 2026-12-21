# Conformance testing

`npm test` at the repository root runs every suite (Node ≥ 22, Go ≥ 1.24). It needs no external
service and no Python. The Go toolchain downloads the modules the runtime's own tests use.

| Suite | What it checks | Location |
|---|---|---|
| Proofs | The JSON, the validation and the defaults of generated types, the checks of numeric scalars and the Go types of enums, the translation and printing of patterns, the routes and handlers of generated servers, the routes of URI templates, the readers and writers of headers, cookies and form bodies, the choice of union variants and the discriminators of unions are proven correct with Dafny, and bugs planted in the proven code make a proof fail (CI job `proofs`, or `npm run verify:proofs`). See [verified/README.md](../packages/typespec-go/verified/README.md). | `packages/typespec-go/verified` |
| Proof boundary | What the proofs take as given, against real Go: the violations reported for random types and values, the model of `http.ServeMux`, what handlers do for every combination of outcomes, the JSON that random models accept and write, the defaults filled in for random types and values, regular expressions in JavaScript and Go, how Go's parser reads printed expressions, choosing and writing union variants, the expansion and reading of URI templates and query objects, which operation a path accepted by a template's regular expression reaches, the codecs of every numeric scalar and encoding in exact arithmetic, the checks of `safeint`, floats and `decimal128`, headers, cookies and form bodies over HTTP, UTF-8, number decoding and rounding. | `packages/typespec-go/test/validation.test.ts`, `test/routes.test.ts`, `test/handler.test.ts`, `test/defaults.test.ts`, `test/objects.test.ts`, `test/regex.test.ts`, `test/regex-text.test.ts`, `test/unions.test.ts`, `test/uris.test.ts`, `test/templates.test.ts`, `test/scalars.test.ts`, `test/values.test.ts`, `test/params.test.ts`, `test/verified.test.ts`, `runtime/gomodel_test.go`, `runtime/routes_test.go` |
| Official HTTP specs | The requests of `@typespec/http-specs` 0.1.0-alpha.46 (67 specs) run against generated servers: operation dispatch, responses on the wire, request bodies and selected decoded parameters. | `packages/typespec-go/test/http-specs.test.ts`, results in `test/http-specs/results.json` |
| OpenAPI cross-check | Routes, parameter names and presence, whether a body is required, statuses, media types and response header names match `@typespec/openapi3` 1.18.0. Two visibility differences are recorded. | `packages/typespec-go/test/openapi-crosscheck.test.ts`, `test/http-specs/openapi-crosscheck.json` |
| Regressions | Wire bytes and decoded Go values for union selection that keeps nested fields, union defaults, exact large defaults (also in headers and query bounds), code-point patterns, mixed enums, `Accept` q-values, malformed queries and float range. | `packages/typespec-go/test/go/regressions` |
| Wire checks | Form-urlencoded and multipart responses, and URI expressions with several variables or prefixes, decoded from raw HTTP bytes. | `packages/typespec-go/test/go/wire` |
| Streaming | Flush after each event over TCP, cancellation, JSON Lines decoded as read, 400 for an invalid item even after the handler stopped reading, validation of each response item, union-typed SSE events. | `packages/typespec-go/test/go/streaming`, `test/go/sse-nested` |
| Cross-emitter | The same JSON through schema validation and through generated Go decoding, validation and encoding, including recursive projections, exact integers, empty records, nulls and differences in float ranges. | `tests/cross-emitter` (`npm run test:cross`) |
| Generated Go | Serialization, presence and null, unions, polymorphism, defaults, validation paths, numeric precision, inherited constraints, malformed input, server binding, authentication, middleware, limits, cancellation, concurrency, streaming; gofmt and go vet clean. | `packages/typespec-go/test/go/*` |
| Diagnostics | Readable diagnostics through generated servers: the example, typed paths, exact source values and positions, source order, union labels and templates, custom sources, application problems and suppression, exposure, unchanged statuses and default responses, output without the option, label errors, shared packages. | `packages/typespec-go/test/go/diagnostics`, `test/diagnostics.test.ts`, `test/external.test.ts`, `runtime/report_test.go`, `examples/diagnostics` |
| Compile errors | Unsupported constructs are reported at the declaration, no files are written, and files from earlier runs are removed. Output is the same on every run. | `packages/typespec-go/test/diagnostics.test.ts` |
| Runtime | Codecs, scalars, parameter styles (including ogen's `uri` tests), URI templates, XML, SSE, JSON Lines, fuzz targets. | `packages/typespec-go/runtime/*_test.go` |
| Examples | `examples/widget-service`, `petstore`, `pokeapi` and `diagnostics` generate from their `tspconfig.yaml`, build and pass their tests. | `packages/typespec-go/test/examples.test.ts` |
| Pydantic comparison | 54 TypeSpec/Pydantic pairs: schema structure and key order match Pydantic 2.14.4 with openai-python 3.59.0, in both modes (JSON numbers compared by value). 34 more fixtures must be rejected. | `packages/typespec-structured-output/test/fixtures.test.ts` |
| JSON Schema comparison | Each property's keywords match `@typespec/json-schema` 1.18.0. | `packages/typespec-structured-output/test/oracle.test.ts` |
| OpenAI profile | The validator's rules, the strict transformation, the output formats. | `packages/typespec-structured-output/test/emitter.test.ts` |
| Feature matrix | Every supported or restricted feature names tests that exist, and the specs it names pass. | `tools/feature-matrix/check.mjs` |

**Fuzz targets** (run with `go test -fuzz=<name>`):

* runtime and URI codecs: `FuzzDurationRoundTrip`, `FuzzIntegerCodec`, `FuzzObjectReader`,
  `FuzzOrderedMapCopies`, `FuzzDecimalEquivalence`, `FuzzXMLParse`, `FuzzSSEParse`,
  `FuzzJSONLFraming`, `FuzzCookieEscapeUnescape`, `FuzzJSONSource` (the diagnostic source
  against `encoding/json`), `FuzzFormatPath` (formatted paths read back as the same segments);
* the generated package of `test/go/combinations`: `FuzzHolderDecode` (decoded values encode and
  decode to themselves).

**Packaging:** `npm run test:packed` (`tools/packed-install.mjs`) packs each package and installs
the tarball alone into a new project outside the workspaces, in a directory whose name contains
a space. It compiles twice to check the output is the same, checks the bundled licenses, and runs
a Go test against the generated package.

**Race detection:** `npm run test:race` (`tools/go-race.mjs`, needs cgo) runs `go test -race` on
the runtime, 24 generated configurations and seven workspaces with shared packages.

**CI** (`.github/workflows/conformance.yml`, Linux) runs `npm test`, the collected-error
fixture on 32-bit Go (`GOARCH=386`), the race check, the packaging check, and then fails on any
uncommitted change (`git diff --exit-code`), which catches outdated recorded results. The proofs
and the real-world contracts run as separate jobs.

**Paths with spaces:** the suite passes from a clean clone into a path that contains spaces. On
Windows, keep the clone's path under about 150 characters (the deepest tracked path has 109, and
Windows limits paths to 260), or enable long paths.

## HTTP spec categories

`results.json` records each spec as one of:

* `implemented-passing`;
* `implemented-failing`, which fails the test;
* `rejected-unsupported`, which must be listed with the missing feature in
  `expected-rejections.json`, and does not count as supported.

Each scenario is `passed`, `failed` or `skipped`, with the reviewed reason. Corrected upstream
inputs have an `adjustment`, and added rejection cases name the original scenario in
`replacement`.

Current state: 67 of 67 specs implemented and passing; 843 scenarios passed (827 upstream and
16 replacements), 0 failed, 13 not applicable.

### How scenarios are replayed

The scenarios are written from the client's side. The test sends the scenario's request to the
generated `http.Handler`. A generated implementation of `StrictServerInterface` answers with the
scenario's response, through the operation's own response types, so response encoding is tested
too. The test then checks:

* the status;
* the body: JSON and XML by structure, SSE per event, JSON Lines per line, binary exactly;
* the declared headers;
* that the decoded request encodes back to what was sent (multipart part by part, streams item
  by item).

Versioned scenarios run against a server generated for their `api-version`. `by-key` scenarios
run like the others.

Some cases also compare parameter values:

* Eighteen collection-format, URI-template, optional-path, query and visibility cases compare
  the handler's parameter values with independent expectations.
* Eleven pinned CSV examples give the exact item boundaries for rebuilding query strings.
  Escaped commas inside values are kept.
* Five UTC date-time scenarios compare instants, so equivalent RFC 3339 spellings match.
* Other strings are compared exactly, except in the two boolean-string cases.

### Scenarios that do not apply (13), and replacements

| Scenario | Reason | Replacement |
|---|---|---|
| `Payload_ContentNegotiation_{SameBody,DifferentBody}_2` | The mock answers an unacceptable `Accept` with 400 and a body the spec does not declare. | `Replacement_…`: the server answers **406 Not Acceptable**. |
| `Payload_Pageable_*_link_1`, `linkString_1`, `nestedLink_1`, `AlternateInitialVerb_post_1`, `XmlPagination_listWithNextLink_1` | They request a next-page link: a URL the server chooses, not an operation of the spec. | — (the first-page scenarios, which return the links, pass) |
| `Type_Enum_Fixed_String_putUnknownValue` | A client error-handling scenario: the mock answers 500. | `Replacement_…`: the server rejects the undeclared value of the closed enum with **400**. |
| `Type_Model_Inheritance_*MissingDiscriminator`, `…getFixedModelWrongDiscriminator` (5) | Client-tolerance scenarios: the mock's *response* breaks the contract. | `Replacement_…`: requests with a missing or invalid discriminator are rejected with **400**. |

### Reviewed adjustments

* **Media types** (`CONTENT_TYPE_OVERRIDES`): for `Type_Scalar_{String,Unknown}_put`,
  `Type_Enum_Extensible_String_put*`, `Payload_JsonMergePatch_update*` and
  `Versioning_ReturnTypeChangedFrom_test`, the mock sends a media type that contradicts the one
  `main.tsp` declares (the mock does not check it). They are replayed with the declared type, and
  replacement scenarios check that the contradicting type is rejected with **415**.
* **Booleans in other letter cases:** `Encode_Boolean_Property_{trueUpper,falseMixed}` send
  `"TRUE"` and `"FaLsE"`. The server writes them back as `"true"` and `"false"`.
* **Undeclared response headers** in mock responses (such as `foo` in the continuation-token
  scenarios) are not compared. `Content-Type` is compared by media type.
* **Server base paths** (`@server("{endpoint}/server/path/…")`): the handler is mounted under the
  path, as in a deployment.
* **`type/union/discriminated/extends`** uses the experimental `union-extends` compiler feature;
  the test enables it as a user would in `tspconfig.yaml`.
* **Empty request:** the upstream `putReadOnlyModel` mock leaves out the JSON body that its
  required `@body` and its own scenario description specify. The replay sends `{}`, and a
  replacement replays the omission and expects 415.
* **Requests with only metadata:** the GET and HEAD visibility scenarios send only
  `?queryProp=123`. The handler checks that value and accepts an absent body, while the OpenAPI
  reference marks both bodies required. The cross-check records this difference for those two
  operations.

### OpenAPI reference workaround (`special-words`)

`@typespec/openapi3` 1.18.0 crashes on `special-words` ("Cannot read properties of undefined
(reading '0')"). It looks up parameter examples with `examples.parameters[name]` on a plain
object, and for the query parameter `constructor` that finds `Object.prototype.constructor`, so
its `?? []` fallback does not apply.

The test therefore computes the reference from a copy of the spec where only that parameter's
wire name is renamed (`REFERENCE_WORKAROUNDS` in the test), and maps the name back when
comparing. The test fails on any other failure of the reference emitter, on a different crash,
and when the workaround is no longer needed.

### What the reference comparison covers

For versioned services, the cross-check uses the latest version. It normalizes URI templates and
compares the media types and headers of each status. Eight operations with literal query text
have no OpenAPI counterpart. It does not compare full schemas of every request and response,
serialization styles, security requirements, status ranges or earlier versions; generated values
and raw wire fixtures cover those.

### Recorded results

`results.json` and `openapi-crosscheck.json` are written only by complete runs. A filtered run
(`vitest -t …`) leaves them alone, so they always describe all 67 specs.

## Real-world contracts

Four TypeSpec descriptions, imported from OpenAPI by
[typespec-axum-emitter](https://github.com/seddonm1/typespec-axum-emitter) (commit `3a89699f`),
test the emitter on real APIs:

| Contract | Operations | Where | Checked |
|---|---|---|---|
| Swagger Petstore | 19 | `examples/petstore` (copied) | Generated by `npm test`. An in-memory implementation with tests: lifecycle, forms, uploads, authentication before the body is decoded. |
| PokéAPI | 102 | `examples/pokeapi` (copied) | Generated by `npm test`. Tests of the route table, constraints and response validation. |
| GitHub REST | 1,281 | downloaded by `npm run test:real-world` | Diagnostics as published. The corrected contract's server passes `go vet`, and on machines with at least 24 GB of memory it is built and its route table tested. |
| OpenAI | — | downloaded by `npm run test:real-world` | Diagnostics as published. The corrected contract's models pass `go vet`. |

Compiling the generated GitHub package (about 970,000 lines) takes about 16 GB with the gc
compiler, more than a standard CI runner has, so CI skips that build and route test.

`npm run test:real-world` (also a CI job) downloads the two large contracts at the pinned commit
and checks their SHA-256. As published, they must produce exactly the diagnostics in
`packages/typespec-go/test/real-world/expected.json`, which are [known limitations](limitations.md):

* a vendor media type without `+json`;
* `text/event-stream` bodies that are models instead of `SSEStream`;
* patterns with lookaround.

The test then applies two corrections and builds the result: the `+json` suffix that GitHub's
documentation uses, and the removal of a lookahead that the pattern's character class makes
unnecessary.

## Upgrading pinned upstream versions

Pinned:

* `@typespec/*` 1.18.0 / 0.88.0 and `@typespec/http-specs` 0.1.0-alpha.46 (exact versions in
  `package.json` and `package-lock.json`);
* Go ≥ 1.24;
* Pydantic 2.14.4 with openai 3.59.0 (`tools/pydantic-reference/pyproject.toml` and `uv.lock`);
* ogen's `uri` package, vendored at commit `3d90c0ca`.

To upgrade:

1. Change the versions and run `npm install`.
2. Run `npm test`. New HTTP behaviour shows up as failing specs, new rejections (a rejected spec
   missing from `expected-rejections.json` fails), OpenAPI differences, or new decorators that
   the allowlists reject (`decorators-allowlist.ts` in both packages).
3. For Pydantic or OpenAI SDK upgrades, run `npm run refresh:pydantic-fixtures`, review the diff
   of the `reference.json` files, and increase the profile version in
   `docs/pydantic-compatibility-profile.md`.
4. Update `docs/feature-matrix.json` and run `node tools/feature-matrix/check.mjs --write`.
5. For a new typespec-axum-emitter commit, copy `examples/{petstore,pokeapi}/typespec/*.tsp` to
   `examples/*/main.tsp`, update `COMMIT` and the SHA-256 values in
   `packages/typespec-go/test/real-world.test.ts`, run `npm run test:real-world`, and review the
   changes to `test/real-world/expected.json`.
