# @onthethirdday/typespec-go

[![npm](https://img.shields.io/npm/v/@onthethirdday/typespec-go)](https://www.npmjs.com/package/@onthethirdday/typespec-go)

A [TypeSpec](https://typespec.io) emitter that generates Go: data models with JSON and XML
serialization, defaults and validation, and a strict HTTP server on `net/http`.

## Design

* **Strict.** The generated code accepts exactly what the specification allows: wrong types,
  missing or unknown properties, duplicate keys, out-of-range or inexact numbers and violated
  constraints are refused with a precise error. Absent, `null` and a value are kept apart.
* **Exact or not at all.** When something cannot be represented exactly in Go, the emitter
  reports an error at that declaration instead of generating approximate code.
* **Plain Go.** Generated code uses the standard library only: `net/http` routing (Go 1.22
  patterns), `iter` streams and a small runtime package, `tsgo`, copied next to it. It is
  gofmt and `go vet` clean.
* **Typed handlers.** You implement one interface. Each operation gets a request object with
  decoded, defaulted and validated parameters and body, and its own response types, so returning
  another operation's response does not compile.
* **Proven core.** The parts that decide what is accepted, how values are checked and which
  handler answers are written in [Dafny](https://dafny.org) and proven correct
  ([below](#formal-verification)).

## Installation

```sh
npm install --save-dev @onthethirdday/typespec-go @typespec/compiler@~1.18.0 @typespec/http@~1.18.0
```

Requires Node.js ≥ 22 and TypeSpec 1.18. The generated code needs Go ≥ 1.24. Install
`@typespec/versioning`, `@typespec/xml`, `@typespec/streams`, `@typespec/events` or `@typespec/sse`
if your specification imports them.

## Quick start

`main.tsp`:

```tsp
import "@typespec/http";

using Http;

@service(#{ title: "Widgets" })
namespace Widgets;

model Widget {
  @visibility(Lifecycle.Read) id: string;
  @minLength(1) @maxLength(80) name: string;
  @minValue(0) weightGrams?: int32 = 100;
}

@route("/widgets")
interface Widgets {
  @post create(@body widget: Widget): {
    @statusCode _: 201;
    @body widget: Widget;
  };
  @get read(@path id: string): Widget | NotFoundResponse;
}
```

`tspconfig.yaml` (quote the package name, which starts with `@`):

```yaml
emit:
  - "@onthethirdday/typespec-go"
options:
  "@onthethirdday/typespec-go":
    module: example.com/widgets/api   # Go import path of the output directory (required)
    emitter-output-dir: "{project-root}/api"
```

Run `npx tsp compile .` to write `api/models.go`, `api/server.go` and the runtime `api/tsgo/`.
Then implement the generated `StrictServerInterface`:

```go
type server struct {
	mu      sync.Mutex
	widgets map[string]api.Widget
}

func (s *server) WidgetsCreate(ctx context.Context, r api.WidgetsCreateRequestObject) (api.WidgetsCreateResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	// r.Body is decoded, defaulted (weightGrams = 100) and validated before this runs.
	w := api.Widget{ID: strconv.Itoa(len(s.widgets) + 1), Name: r.Body.Name, WeightGrams: r.Body.WeightGrams}
	s.widgets[w.ID] = w
	return api.WidgetsCreate201JSONResponse{Body: w}, nil
}

func (s *server) WidgetsRead(ctx context.Context, r api.WidgetsReadRequestObject) (api.WidgetsReadResponseObject, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if w, ok := s.widgets[r.ID]; ok {
		return api.WidgetsRead200JSONResponse{Body: w}, nil
	}
	return api.WidgetsRead404Response{}, nil
}

func main() {
	h := api.NewHandler(&server{widgets: map[string]api.Widget{}}, api.ServerOptions{})
	log.Fatal(http.ListenAndServe(":8080", h))
}
```

```text
POST /widgets {"name":"Gear"}  →  201 {"id":"1","name":"Gear","weightGrams":100}
POST /widgets {"name":""}      →  400 {"title":"Bad Request","detail":"validation failed: /body/name: length 0 is less than 1",…}
```

The [widget service example](https://github.com/OnTheThirdDay/typespec-golang-native/tree/master/examples/widget-service)
adds authentication, enums, query parameters and error responses.

## Key capabilities

* **Models:** structs, sum types for unions (discriminated or chosen by shape), enums, records,
  tuples, named arrays, visibility variants (`WidgetCreate`) and JSON merge patch. Integers,
  decimals and durations keep every digit.
* **Serialization:** JSON, XML, `multipart/form-data`, form bodies, text and binary bodies,
  server-sent events and JSON Lines streams, with optional Pydantic-compatible float and string
  formats.
* **Decoding, defaults and validation** as three separate steps, usable outside HTTP, for example
  on LLM output. Errors carry JSON Pointers, the violated constraint and its limit.
* **Server:** routing from URI templates, path, query, header and cookie parameters,
  content negotiation by `Accept` and `Content-Type`, authentication hooks, middleware, body limits, cancellation,
  RFC 9457 problem responses and optional response validation.
* **Readable diagnostics** for clients (`items[0].quantity (book): must be at most 100, got 500`),
  with union labels and the original values.
* **Large APIs:** declarations split over files, and shared packages for declarations that several
  specifications import.

## Formal verification

The core of the emitter is written in Dafny, proven, and compiled into the code the emitter runs.
For every specification, not only the ones in the tests, it is proven that:

* the `MarshalJSON` and `UnmarshalJSON` of models accept exactly the JSON the model allows, keep
  absent, `null` and set properties apart, and read back what they write;
* `Validate` reports exactly the declared constraints a value violates, with path, keyword and
  limit, and patterns translated to Go's RE2 match the same strings;
* `ApplyDefaults` sets exactly the absent properties that declare a default;
* each Go numeric type holds every value of its TypeSpec type;
* the routes register in `http.ServeMux` without a panic, the preferred operation answers each
  path, and URI template variables read back what a client wrote;
* a union picks the documented variant, and a discriminated union reads back what it wrote;
* a whole operation runs as specified: the handler gets exactly the meaning of a valid request,
  and an invalid one is refused with all its violations.

Some parts are tested, not proven: the TypeScript that prints the Go (checked against Go, and by
bugs planted in it nightly), XML, form and multipart bodies, the codecs of parameter and date
texts, and the parser of patterns. The proofs are checked in CI, and what they take on trust is audited in CI as
well. See [what is proven, what is trusted and what is not](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/verified/README.md).

## Performance

Generated handlers, against equivalent handwritten `net/http` handlers (Go 1.26, median of three
runs; times vary by about 30% on the test machine):

| Request | Generated | Plain `encoding/json` | Strict handwritten |
|---|---|---|---|
| Create, small JSON body | 6.7 µs | 5.1 µs | 14.3 µs |
| Create, 200 items (6 KB) | 195 µs | 125 µs | 391 µs |
| Decode only, 200 items | 64 µs | 77 µs | 331 µs |
| Parameters only, no body | 3.2 µs | 2.8 µs | 2.8 µs |

"Plain" decodes with `encoding/json` and checks less. "Strict" checks as much as the generated
code. Deeply nested recursive models cost more: see the
[benchmark](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/tools/bench/README.md)
and the [known limitations](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/docs/limitations.md).

## Documentation

* [Configuration](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/docs/configuration.md):
  every emitter option, float and string formats, records, null in responses, file layout.
* [Types and serialization](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/docs/types.md):
  how TypeSpec types map to Go, unions, accessors, doc comments.
* [Decoding, defaults and validation](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/docs/validation.md):
  what each step checks, numbers, patterns, visibility.
* [Server](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/docs/server.md):
  handlers, routing, parameters, bodies and streams.
* [Errors and application checks](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/docs/errors.md):
  error details, collected errors, validation hooks, status codes.
* [Diagnostics](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/docs/diagnostics.md):
  readable messages for clients.
* [Shared packages](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/docs/shared-packages.md):
  one Go package for declarations that several specifications share.
* [Known limitations](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/docs/limitations.md),
  [feature matrix](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/docs/feature-matrix.md)
  and [conformance testing](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/docs/conformance.md).
* [Changelog](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/CHANGELOG.md).

## License

MIT. Code copied or adapted from other projects is credited in
[THIRD_PARTY_NOTICES.md](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/packages/typespec-go/THIRD_PARTY_NOTICES.md).
