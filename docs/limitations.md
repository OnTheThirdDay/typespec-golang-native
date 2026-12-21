# Known limitations

Each row has a symbol:

* ⛔ the construct is a compile error;
* ⚠️ the construct works, with the boundary described.

The classification says where the limit comes from (a row can have several):

* **Source**: TypeSpec or the pinned compiler;
* **Target**: a protocol, runtime or documented profile;
* **Policy**: a deliberate choice;
* **Implementation**: a restriction of a feature that otherwise works;
* **Missing**: not implemented.

The [feature inventory](feature-matrix.json) links the tests for each feature.

## Both emitters

| | Limitation | Classification | Reason |
|---|---|---|---|
| ⛔ | Two different numeric literals that round to the same `float64` in one program, such as `9007199254740995` and `9007199254740997`, or `0.1` and `0.10000000000000000001` (`conflated-numeric-literal`) | Source | TypeSpec 1.18 stores literal types by their JavaScript `number` (`program.literalTypes`), so the second literal takes the first one's exact value in literal types, defaults, constraints and examples. Emitting it would change a digit. |
| ⛔ | Unsupported decorators on emitted types, such as `TypeSpec.JsonSchema.*` | Policy / missing | Ignoring a decorator could drop a constraint. |

## typespec-go

| | Limitation | Classification | Reason |
|---|---|---|---|
| ⛔ | Patterns with lookaround, backreferences, lone surrogates, Unicode set operations (`v` mode), nested counted repetitions whose product exceeds 1000, very deeply nested groups, or repetitions that expand to more than about 3 million instructions | Target / implementation | Patterns run on Go's RE2. Some backreferences describe languages that are not regular. Expanding counts, Unicode mode and leaving out lookaround are implementation or profile choices. Unicode properties, including scripts, become explicit code-point sets from the emitter's ECMAScript tables. |
| ⛔ | A default that contains itself, as in `model A { next?: A = #{}; }` | Source | Filling in `next` would never end. `next?: A \| null = null` works. |
| ⛔ | Escapes that Unicode mode forbids, such as `\a` or `\q` | Target | They are syntax errors in Unicode-mode ECMAScript. |
| ⚠️ | Nullable parameters (`@query q?: T \| null`) bind as `T` | Target / policy | HTTP parameters cannot carry null, so the server receives values of `T`. OpenAPI imports declare such parameters. |
| ⚠️ | Union-typed parameters (`string \| string[]`, `integer \| string`) take the first variant, in declaration order, that decodes and meets its constraints, else the first that decodes | Policy | The union rule, applied to text. A comma-separated value is a valid string, so with `explode: false` the string variant of `string \| string[]` takes `a,b`. Variants must be scalars or arrays of scalars, and union path parameters need a simple segment. |
| ⚠️ | `@oneOf` (a value must be valid for exactly one variant) is checked when decoding, not by `Validate` on values built in Go | Implementation | As in JSON Schema, open models accept undeclared properties, so two object variants that differ only in optional properties both accept most objects, and such input is rejected. |
| ⚠️ | Routes that overlap without one being more specific (`/runners/deprecations/{v}` and `/runners/{id}/labels`) are decided by the first segment that differs, literal text first | Policy | OpenAPI matches concrete paths before templated ones, and `ServeMux` rejects the two patterns side by side, so they share a more general one. |
| ⛔ | `text/event-stream` bodies that are models or unions instead of `SSEStream<Events>` | Source | The body does not say what each event's data is (the whole model as JSON, or a model that is the event envelope). OpenAPI 3.1 cannot express it either. Declare the stream with `@typespec/sse`. |
| ⚠️ | Very large APIs give very large packages, which need a lot of memory to compile. GitHub's REST API (1,281 operations, about 970,000 lines) needs about 16 GB with the gc compiler (11 GB for the models alone), and `go vet` needs 3 GB | Implementation | Each type instantiates the runtime's generic codecs, and gc compiles a package as one unit. Fewer generic instantiations would reduce it. |
| ⛔ | Vendor media types without a `+json` suffix (`application/vnd.github.object`) for model bodies | Target | By its media type, such a body is not JSON (RFC 6839). |
| ⛔ | Record- or model-typed header or cookie parameters | Missing | Flat models bind in query and path parameters. Headers and cookies would need an agreed serialization. |
| ⚠️ | A path with a segment that is exactly `%2F` (a path parameter whose value is `/`) gets 404 | Target | `http.ServeMux` reads such a segment as a trailing slash, so it would pick the pattern of another path. |
| ⛔ | URI templates in which different values can give the same path, such as `{x}{y}`, `{x}-{y}` or `{.x}{.y}` | Source | A server cannot tell which values the client meant. Separate the variables with a character their values cannot contain, such as `/`. |
| ⛔ | Some URI templates that have one reading but that the emitter cannot prove to have one | Implementation | The check that a path has one reading is sufficient, not complete (proven in `verified/Uris.dfy`). In random templates, at least half of those refused are really ambiguous; the forms APIs write are accepted. |
| ⚠️ | A label (`{.x*}`) or reserved (`{+x}`) expansion of a list whose items may contain the separator reads such an item as several | Target | RFC 6570 does not escape `.` in labels nor `,` and `/` in reserved expansions. The emitter warns (`ambiguous-expansion`); for a model it is an error. |
| ⚠️ | Path values that expand to an empty, `.` or `..` segment are redirected by `ServeMux` before an operation sees them | Target | `ServeMux` cleans paths. Such values are outside the route theorem. |
| ⛔ | Two query parameters that read the same names (two open records, a record and a named parameter, or two models that declare the same name) | Source | A name cannot go to two parameters. |
| ⛔ | Nested properties in a model-valued path parameter, reserved expansion of a model, or exploded label expansion of a model | Target / implementation | RFC 6570 represents flat name/value pairs, and reserved punctuation or a literal dot in exploded labels makes parsing ambiguous. Simple, matrix and segment expansions bind typed fields and keep escaped separators. |
| ⛔ | Prefix modifiers (`{x:3}`) without a `@maxLength` no larger than the prefix | Target | The rest of the value would be lost. |
| ⛔ | Fragment expansions (`{#x}`) | Target | Clients do not send fragments to servers. |
| ⛔ | Media types other than JSON, text, binary, files, multipart/form-data, form-urlencoded, XML, SSE and JSON Lines | Missing | Not implemented. |
| ⛔ | Multipart parts with custom MIME headers | Missing | They need a typed header binding. |
| ⛔ | XML: nullable properties, nested collections and additional properties | Policy / missing | The XML mapping has no null marker. It supports records of scalars or models and one level of collections, and XML record keys must be unqualified element names. More would need agreed conventions. Closed models and `unknown-properties: reject` apply to XML elements, attributes and text. |
| ⛔ | SSE: text events whose payload has no text form (such as a model); `@data` envelopes with other required properties, at any depth | Target / policy | SSE carries an event name, id, retry and text data. Other required values would need an agreed payload format. A set optional envelope field is a runtime error. |
| ⛔ | A model that requires itself (`model A { a: A }`) | Source | No finite value exists. |
| ⛔ | A union that is one of its own variants (`union A { s: string, b: B }` with `union B { n: int32, a: A }`) | Source | A value could be read in endlessly many ways. Recursion through a model, array or record is supported. |
| ⛔ | `@discriminated` unions that could not be read back: the same name for the discriminator and the envelope property; without an envelope, an array variant, a hierarchy in which only some models declare the discriminator, or a default variant that does not declare it | Source | The discriminator would be missing, repeated or lost. |
| ⛔ | A `package-name` that is a Go keyword | Target | The code would not compile. |
| ⚠️ | `float` is `float64`. Nonzero numbers that would round to 0, and numbers out of range, are rejected | Target / policy | A Go float cannot hold every number. `numeric` and `decimal` are exact. |
| ⚠️ | Float bounds compare the value and the bound after rounding both to the property's float type | Target / policy | A `float32` or `float64` field holds the rounded value only. Use `decimal` for exact comparison. |
| ⚠️ | When no variant of an undiscriminated union represents the input exactly, the first valid variant is chosen, and properties it does not declare follow `unknown-properties` | Policy | A variant that represents the input exactly, nested properties included, is always preferred. To refuse such input, use a discriminator or `unknown-properties: reject`. |
| ⛔ | `response-unset-nullable` names that select no optional nullable property a server response writes (unknown names, properties that are not optional and nullable, models used only in requests, properties the response visibility excludes) | Policy | The setting would have no effect. A model-only package that exports a contract checks against the codecs it exports. |
| ⚠️ | `response-unset-nullable` selects models and named properties. Unset properties of anonymous models are written as null only with `null` (all) | Implementation | Selection works by TypeSpec declaration name. |
| ⚠️ | A read-only (visibility-excluded) property in a request is undeclared there, so closed models and `unknown-properties: reject` reject it | Policy | The request variant (`WidgetCreate`) does not declare it. `invisible-properties: ignore` accepts and discards such properties and still rejects undeclared ones. |
| ⚠️ | One Go package per run. `file-layout` only splits it into files | Policy | Separately compiled specifications can share a package (`external`, `export-contract`). |
| ⛔ | `external` mappings whose declaration differs from the shared package's, names it does not declare, or different representation options, runtime package or runtime sources (`external-package`) | Policy | The imported Go type would not mean what the consumer's TypeSpec declares. |
| ⛔ | A consumer's `response-unset-nullable` selection of a shared property that the shared package does not select (or `null` for all against a shared selection) | Policy | The shared type's response encoding is fixed. Consumers inherit the shared selection. |
| ⚠️ | When errors are collected, a collection that reached `MaxCollectedErrors` is not validated (its later items were not decoded), nor are form, multipart, XML and text bodies and parameters that failed | Policy / implementation | Only JSON bodies keep partially decoded values. A malformed query string skips the query parameters, and an unusable `Content-Type` skips the body. Other parts of the request are still checked. |
| ⚠️ | When examining an error runs out of budget, the rest is reported as `traversal-limit`, and the part of the value it covers is not validated | Policy | The HTTP status lookup uses the remaining budget, and otherwise a classification already found, or the 401 or 400 default. Adapters that implement only `As` decide which hidden failures are visible, and pay for their own methods. See [Error handling](../packages/typespec-go/README.md#errors-and-application-checks). |
| ⚠️ | Text that an application wraps around several errors (`fmt.Errorf("input: %w", errors.Join(a, b))`) stays on the group, and an enclosing `MultiError.Error()` shows only its first failure | Target | Go gives the wrapper's whole message and its children, but no way to attribute shared text to a child. The wrapper is still reachable in the error tree. |
| ⚠️ | Validation hooks run after decoding, only on values that decoded completely, and not while a union variant is being chosen. They can only add errors | Policy | Hooks never see zero values of failed parts and do not change which variant is chosen. To change input before decoding, use HTTP middleware. |
| ⚠️ | `float-format: python-repr` writes `float32` values from their shortest `float32` digits | Target / policy | Python has no 32-bit float. |
| ⚠️ | `float-format: pydantic` and `python-repr` apply to floats written as JSON numbers | Policy | Numbers encoded as strings and numeric durations keep their encodings, and `decimal` and `integer` are exact. |
| ⚠️ | Anonymous types of a shared namespace are matched by where they are written (containing declaration, path, template arguments, visibility) and checked by fingerprint. Variants the shared package did not generate are generated in the consumer | Implementation | A variant that does not exist in the shared package cannot be imported. |
| ⚠️ | Union decoding errors identify the intended variant only by declared constants (required single-literal properties) | Implementation | Other shapes say nothing reliable about the intent, so all candidates are reported (up to a limit). Constants do not affect which variant is chosen. |
| ⛔ | `ordered-records` with record-valued parameters or form additional properties | Implementation | These use `url.Values`, which loses key order. An ordered parser could support them. XML child elements and JSON record entries keep their order. |
| ⚠️ | `union-accessors`: no accessor for a property that the variants read differently (another Go type, nullability or presence, such as optional without a default in some variants), or that is a constant in some variant. No accessors at all for a union with a variant that is not a model or union | Policy | One Go signature must fit every variant, and a constant has no Go field. Each such property is listed, with the reason, in the union's doc comment. `As<Variant>()` still gives the variants. |
| ⚠️ | `default-getters` decodes the default on each call when the property is absent | Implementation | So mutable defaults (slices, maps, models, exact numbers) are never shared. `ApplyDefaults` stores the defaults once. |
| ⚠️ | Doc comments are written in gofmt's form | Policy | `go/doc/comment` may turn indented text into code blocks or lists, and replace pairs of backticks or apostrophes with curly quotes in Go comments. Schema descriptions are not changed. |
| ⚠️ | One API version per run (`api-version`) | Policy | Generate one package per version to serve several. |
| ⚠️ | `@server` URLs are not applied | Policy | They are deployment configuration: mount the handler under the server's path. |
| ⚠️ | Checking credentials is application code | Policy | The server exposes the declared schemes, and without an `Authenticate` hook secured operations answer 401. |
| ⚠️ | Duplicate JSON object keys are rejected | Policy | The input is ambiguous (RFC 8259 §4). |
| ⚠️ | A request stream is read to the end, up to the body limit, after the handler returns, so an invalid item at the end still fails the request | Policy | The request body is one value. |
| ⚠️ | An invalid streamed response item after the first closes the connection | Target | The status line has already been sent. |
| ⚠️ | Diagnostics: original values, positions and source order exist only for JSON request bodies and JSON documents. Query, header and cookie values are their raw text, without positions. Path, form, multipart, XML, text and streamed inputs have `unavailable` values and keep the order found | Implementation / policy | Only JSON bodies have well-defined positions. |
| ⚠️ | Diagnostics: only variants identified by a discriminator or by declared constants get labels. An unidentified value lists its candidates | Missing / policy | Guessing the variant from some of its constants is out of scope. An application can add its own problem (`Report.Add`). |
| ⚠️ | Diagnostics: problems from a custom source without positions keep the order found (decoding, then validation), after the positioned ones | Policy | Without positions there is no source order. |
| ⚠️ | Diagnostics: `JSONSource` reports values of duplicate keys, and values after a syntax error, as `unavailable` | Policy | The source cannot choose between duplicates, and the decoder rejects them anyway. An application that merged duplicates maps them itself. |
| ⚠️ | Diagnostics: messages are in English. Problems an application builds with an untyped `DecodeError.Path` have no typed path, so suppression scopes do not select them | Policy / implementation | The structured fields are the interface for translation. Segment types are not guessed from JSON Pointers. |
| ⚠️ | Diagnostics: no public API to inspect generated model metadata (property kinds, literal values) | Missing | Not yet designed; the metadata is internal to generated code and the runtime. |
| ⚠️ | Decoding and encoding a JSON value of a recursive model costs its size times its nesting depth: a chain of 4,000 nested objects (104 KB) takes about 0.9 s of CPU | Implementation | Each nested value is split again by every level above it. Models that are not recursive have a fixed depth. A container index or a nesting limit would remove it ([follow-ups](follow-ups.md)). Until then, keep `MaxRequestBodyBytes` small for operations that take recursive models. |
| ⚠️ | Exact numbers (`integer`, `numeric`, `decimal`, numeric durations) are limited to 10,000 significant digits and a decimal exponent within ±10,000 | Policy | Converting exact numbers gets much slower as they grow, so a short input such as `1e1000000` could otherwise take tens of milliseconds of CPU. |

## typespec-structured-output

| | Limitation | Classification | Reason |
|---|---|---|---|
| ⛔ | `bytes`, `numeric`, `decimal` and non-default `@encode` with the default `scalar-encodings: pydantic` | Policy / missing | Pydantic's default schema for these differs from TypeSpec's wire format, or accepts any string. `scalar-encodings: wire` maps base64/base64url bytes, string-encoded booleans and decimals to explicit Pydantic annotations; other encodings are still errors. |
| ⛔ | Fractional literals beyond `float64` precision | Target | Python's `float` cannot hold them. |
| ⛔ | `a?: T` without `optional-properties: nullable`; required properties with defaults | Target / policy | Pydantic and Structured Outputs cannot represent them without a chosen policy. |
| ⛔ | Non-null defaults in OpenAI profiles, unless `default-values: omit` | Target / policy | `default` is outside the documented subset. `emit` works only with `target-profile: none`. |
| ⛔ | Fallbacks of discriminated unions (default variants, or a `@discriminator` base with derived models) whose discriminator is not a required plain string, or already has a `pattern`; fallbacks with an envelope | Implementation / target | The fallback is a string `pattern` that excludes the known values (`not` is outside the profile), which needs a free string discriminator. |
| ⛔ | Enums or literal unions mixing value types in OpenAI profiles, with the default `mixed-enums: pydantic` | Policy / target | The schema is Pydantic's `enum` without `type`, which the profile rejects. `mixed-enums: typed-union` emits one typed branch per value type. |
| ⛔ | Records, tuples, `unknown`, `url`, additional properties and unsupported formats, in OpenAI profiles | Target | The target rejects them. They are emitted with `target-profile: none`. |
| ⛔ | Template arguments with no Pydantic spelling, such as anonymous objects or values | Policy / implementation | Python has no class name for an anonymous TypeSpec shape, so these need a `@friendlyName`. String literals are spelled as Python's `repr` writes them. |
| ⛔ | An unknown `api-version`; duplicate JSON property names; root names that are not portable file names, or that differ only in case | Source / policy | Configuration and representation errors. |
| ⛔ | A recursive reference that carries its own metadata (such as `/** doc */ child: Self`), in strict mode | Target | The OpenAI SDK's strict transformation inlines such references and recurses forever (`RecursionError`, with the pinned SDK). |
| ⛔ | `roots` or `exclude-roots` entries that select no root, or a selection that leaves none | Policy | A mistyped name should not silently change which files are written. |
| ⚠️ | Visibility applies only with the `visibility` option; without it there is a warning | Policy | A schema describes one representation. |
| ⚠️ | Documentation of named unions is not emitted (warning) | Policy | Pydantic type aliases have no description. |
| ⚠️ | A duration written as a float number fails to encode when the nearest float of the wire would read back as another duration (`123456789.123456789` seconds as `float64`) | Target | The number would change the duration. Integer and ISO 8601 encodings carry every duration. |
| ⚠️ | HTTP dates (`rfc7231`) cannot carry fractions of a second, and RFC 3339 and HTTP dates no year after 9999; such values fail to encode | Target | The formats have no place for them. |
| ⚠️ | `float32` is a JSON number without a range | Target | Pydantic has no 32-bit float annotation. The schema accepts `16777217`, which Go rounds to `16777216`, and `1e39`, which Go rejects for a `float32` field. |
| ⚠️ | Numbers do not show whether they are integers or floats (`1` for Python `1.0`) | Source | TypeSpec numeric values do not record it. |
| ⚠️ | Nesting depth counts object levels, not arrays | Policy | The OpenAI guide does not say. See [openai-profile.md](openai-profile.md). |
