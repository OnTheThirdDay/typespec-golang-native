# Diagnostics

Diagnostics turn the errors above into readable messages for clients:

```text
items[0].quantity (book): must be at most 100, got 500
items[0].colour (book): is not a field of book (fields: kind, quantity, format), got "colour"
items[1].kind: must be "book" or "gift", got "toy"
priority: must be an integer or null, got "high"
```

```go
h := api.NewHandler(impl, api.ServerOptions{CollectErrors: true,
	RequestErrorHandler: tsgo.DiagnosticRequestErrorHandler(tsgo.DiagnosticOptions{ExposeValues: true})})
```

* `tsgo.DiagnoseRequest(r, err, opts)` (in a `RequestErrorHandler`) or `tsgo.Diagnose(err, opts)`
  (for any error from generated code) builds a `*tsgo.Report`.
* `Problems()` returns its `tsgo.Diagnostic`s in the order of the input.
* `d.Format(opts)` renders one line.
* `Report.WriteProblem(w)` writes the default problem document, with the same status, plus
  `diagnostics` (each with its `text` line) and `incomplete`.
* `DiagnosticRequestErrorHandler(opts)` does both.

Reports only present errors. They do not change decoding, validation, union selection, hooks or
the HTTP status, and the default handlers are not affected.

The runtime functions work with every generated package. The emitter option
**`diagnostics: true`** adds what makes the messages complete: union variant labels, object
names, declared field lists, declared types and values, and the received JSON body as the
default source of values. Without it, generated code stays the same, messages use what the
errors carry, and values are `unavailable` unless the application supplies a source.

`diagnostics` is an option that affects shared packages: producer and consumer must agree, and
labels and object names are part of the fingerprints.

## Diagnostic fields

| Field | Meaning |
|---|---|
| `Kind`, `Constraint` | As in `ErrorDetail`. |
| `Location`, `Parameter` | `body`, `path`, `query`, `header` or `cookie` (empty outside a request), and the parameter name. |
| `Path`, `Pointer` | The typed position relative to the body or parameter value, and the same position as a JSON Pointer. `Untyped` means the segment types are unknown (a `DecodeError` built with a raw `Path`); `Path` is then nil and `Pointer` holds the position. |
| `Key` | The problem is the property name or record key, not its value (undeclared, `never` and duplicate properties). |
| `Message` | The readable text (see [Messages](#messages)). It follows the path and does not contain the value. |
| `Value` | The offending value (for key problems, the key) from the diagnostic source: `State`, `Text`, `Truncated`, `Offset`, `Positioned`. |
| `Variants` | The identified union variants that contain the problem, outermost first, each with its typed `Path`, Go `Variant` name and `Label`. |
| `Candidates` | The labels (or names) of the variants that were tried when none was identified. |
| `Object`, `Fields` | For key problems: the object's name and its declared fields, in declaration order. |
| `Application` | Set for problems added with `Report.Add`. |
| `Detail` | The `ErrorDetail` for the problem (not serialized). |

## Paths

`Path` is a `tsgo.Path` (`[]any`): an `int` is an array or tuple index, a `string` is a property
name or record key (as written in JSON). The key `"0"` and the index `0` are different segments.
Body paths start at the body (no `/body` prefix); parameter paths start at the parameter value.

`tsgo.FormatPath(root, path)`, and `Diagnostic.FormatPath` and `Format` with `opts.Root` (default
`body`), write paths like this:

| Path | Text |
|---|---|
| empty | `body` |
| `"items", 0, "filter", "roles", 1` | `items[0].filter.roles[1]` |
| `"labels", "a b"` / `"labels", "0"` | `labels["a b"]` / `labels["0"]` |
| `0` / `"a b"` / `"body"` | `body[0]` / `body["a b"]` / `body["body"]` |
| query parameter `limit` / header `x-tag` | `query.limit` / `header["x-tag"]` |

A key is written after a dot when it is an identifier: non-empty, starting with a Unicode letter
or `_`, then letters, decimal digits or `_` (`größe`, `_id9`). Any other key is written as a JSON
string in brackets, without HTML escaping: `""`, `"0"`, `"9x"`, and keys with spaces, dots,
brackets, quotes, slashes or control characters. A first key spelled like the root is bracketed
too, so that each path has its own text.

## Messages

The English messages are part of the public contract: they are covered by golden tests
(`runtime/report_test.go` and the server tests), and changes are listed in the changelog. They
are built from the errors' fields, not from their message text.

| Problem | Message |
|---|---|
| Missing required property | `is required` |
| Missing discriminator or identifying constant | `is required and must be "a" or "b"` |
| Undeclared or `never` property | `is not a field of <object>`, with ` (fields: a, b)` when the declared fields are known |
| Duplicate property | `is a duplicate field` |
| Literal, enum, discriminator, or a constant that matches no variant | `must be "a"` / `must be "a" or "b"` / `must be one of "a", "b", "c"` |
| Wrong JSON type | `must be a string`, `must be an integer or null`, `must be a string, an integer or null` (the declared types; literal-typed properties list their values) |
| No union variant accepts the value | `must be a string or an array` (the variants' JSON types), else `does not match any union variant` |
| Integer out of range | `must be at most N` / `must be at least N`, with the schema bound when it is stricter than the Go type's (exclusive bounds: `less than` / `greater than`) |
| Not exactly representable | `is too large or too precise to be represented exactly` |
| `@maxValue` / `@minValue` / exclusive bounds | `must be at most N` / `must be at least N` / `must be less than N` / `must be greater than N` |
| `@maxLength` / `@minLength` | `must be at most N characters long` / `must be at least 1 character long` |
| `@maxItems` / `@minItems` | `must have at most N items` / `must have at least 1 item` |
| `@pattern` | `must match the pattern "<regex as a JSON string>"` |
| Tuple length | `must have exactly N items` |
| Number encoded as a string (`@encode(string)`) | `must be a string containing an integer` (in the body); `must be an integer` (in parameters, which are text) |
| Other formats | `must be a valid <format>` (`date-time`, `duration`, `base64`, …) |
| Invalid Unicode / JSON syntax | `must be valid Unicode text` / `is not valid JSON` |
| Application check (`Validator.Add`, `Report.Add`) | The application's message |
| Too many problems to examine | `could not be examined (too many problems)` |
| Anything else | The problem's own message |

Numbers are written exactly (`1`, `0.5`, `100`, `1e300`), with an exponent only below `1e-6` or
from `1e21`, and cut at 100 characters with `…`. Strings are JSON strings; booleans and null are
JSON literals. Lists of values keep the declared order and drop duplicates.

## Values and diagnostic sources

`Value.Text` is the original JSON text from the diagnostic source, not the decoded Go value
encoded again. So `1`, `1.0`, `1e0`, `"1"` and `null` stay different, and escapes and whitespace
inside values are kept. `State` is one of:

| State | Meaning |
|---|---|
| `present` | `Text` holds the value (for key problems, the key as a JSON string). |
| `null` | An explicit JSON `null`; `Text` is `null`. |
| `missing` | Not in the source, including properties that normalization added. |
| `unavailable` | No source, input that is not JSON, a position after a syntax error, an ambiguous duplicate key, or a source that does not know. |
| `redacted` | Known, but withheld (see Exposure below). |

`Text` is at most `opts.MaxValueBytes` (default 256) bytes. Longer text is cut at a UTF-8
boundary, ends with `…` and sets `Truncated`; it is then no longer valid JSON. `Offset` (when
`Positioned`) is a byte offset into the source: the first byte of a value, the opening quote of a
key, or for `missing`, the closing brace of the object that lacks the property. Parameter values
are the raw text as a JSON string, without a position.

**Exposure.** Values are `redacted` unless `opts.ExposeValues` is set, and `opts.Redact(d)` can
withhold individual values. The default problem handlers do not include values;
`DiagnosticRequestErrorHandler` includes them only with `ExposeValues`.

**Sources.** A `tsgo.DiagnosticSource` answers `Lookup(SourceRequest{Path, Key, MaxBytes})` with
a `SourceValue`. The first available of these is used:

1. `opts.Source`;
2. the source set on the request with `tsgo.WithDiagnosticSource(ctx, source)`;
3. the JSON body the generated decoder received (with the `diagnostics` option);
4. none.

A report does not fall back from a source you supplied to the decoder's bytes.
`tsgo.JSONSource(data)` finds typed paths in a JSON document. It scans once per report without
decoding, is safe for concurrent use, and reports duplicate keys and positions after a syntax
error as `unavailable`.

If your application changes bodies before decoding (strips a byte order mark, turns `"2"` into
`2`, adds defaults, merges duplicate keys, re-encodes), supply the original body. When paths do
not change, `WithDiagnosticSource(ctx, tsgo.JSONSource(original))` is enough. When values move,
merge or disappear, map the paths yourself (see
[examples/diagnostics](../../../examples/diagnostics)). A source runs on the request's goroutine, at
most once per problem. It must do bounded work, must not keep the request, and must answer
`missing` or `unavailable` rather than present changed values as the client's. The generated
decoder itself changes nothing: byte order marks, `NaN`, numbers in strings and duplicate keys
are rejected.

## Order and duplicates

`Problems()` orders body problems by their position in the source:

* keys before their values, containers before their contents, and array items and properties in
  source order;
* a missing property after everything present in its object, nested problems included; several
  missing properties in declaration order;
* problems at the same position in the order found (decoding, then validation);
* problems without a position (sources that do not know, malformed JSON) after the others, in
  the order found.

Problems are grouped by location (the body and each parameter), in the order each location's
first problem was found; generated servers decode parameters before the body. Identical problems
appear once: same location, typed path, key or value, variant context, kind, constraint, message
and origin. `Generated()` returns every generated problem, and `Err()` the original error.

## Union labels and object names

With `diagnostics`, every problem inside an identified union variant carries that variant,
outermost first (`Variants`), also inside nested models, arrays, records and unions. `Format`
shows the innermost label. A variant's label is the first of:

1. `@TypeSpecGo.label` on the union variant;
2. `@TypeSpecGo.label` on the variant's model;
3. `@TypeSpecGo.label` on the union;
4. the discriminator value (`book`), or the base model or default variant name of a
   discriminated union;
5. the union variant's name, or the Go variant name.

```tsp
import "@onthethirdday/typespec-go";
using TypeSpecGo;

@label("{type} v{version}")              // "book v1", "book v2"
union Item { v1: BookV1, v2: BookV2, @label("gift") gift: Gift }

@objectName("stop command")
model StopCmd { action: "stop"; reason: string; }
```

In a label, `{name}` is replaced by the value of the variant model's constant property `name`
(its TypeSpec name; it must be a required property with a single literal value). Strings are
inserted without quotes, other values as JSON, and `{{` and `}}` are literal braces. These are
compile errors (`invalid-label`):

* an unmatched brace;
* a placeholder that is not a property name;
* a property that is missing or not constant;
* a variant that is not a model;
* an empty label;
* two variants of one union with the same label.

Labels only name variants: they do not affect which variant is chosen. A value without an
identified variant is reported with its `Candidates`. Other emitters ignore the `TypeSpecGo`
decorators, and the Structured Output emitter accepts them.

For an undeclared property, the object is named:

* by the variant's label, when the object is an identified variant;
* `the request`, for the request body;
* by `@TypeSpecGo.objectName`, else the model name, else `the object` for anonymous models.

`Fields` lists the declared JSON names of the object (encoded names, in the request visibility),
in declaration order.

## Application problems and suppression

`Report.Add(d, replace...)` adds a problem with the same fields as a generated one. Set `Path`
and `Message`, and optionally `Key`, `Location`/`Parameter` and `Variants`. Leave `Value` empty
to have it looked up in the report's source. `Report.Suppress(scopes...)` hides problems, and
the scopes passed to `Add` hide what the new problem replaces:

```go
rep := tsgo.DiagnoseRequest(r, err, opts)
rep.Add(tsgo.Diagnostic{Path: tsgo.Path{"items", 0, "version"}, Message: "unsupported version"},
	tsgo.Scope{Path: tsgo.Path{"items", 0}, Subtree: true}) // replaces everything at or below items[0]
rep.WriteProblem(w)
```

A `Scope` selects problems by location, parameter and typed path: exactly that path, or with
`Subtree` also everything below it. Segments compare by type and value, so `items[1]` does not
contain `items[10]`, and the key `"0"` is not the index `0`.

* Problems with untyped paths are not selected.
* Scopes apply to generated problems, or to added ones when `Application` is set.
* Overlapping scopes hide everything any of them selects, and the order of `Add` and `Suppress`
  calls does not matter.
* Suppression only affects presentation: the error, its status, union selection and
  `Generated()` stay the same. You can add problems even when nothing decoded.

To add checks on decoded values, use validation hooks (`ValidateExtension`). Their problems
appear in reports with their messages.

## Limits

Reports use the budgets of `Details` and return at most `opts.MaxProblems` problems (default
`MaxCollectedErrors`). `Report.Incomplete` is set when a limit is reached, or when a decoded
collection stopped at `MaxCollectedErrors`. A server without `CollectErrors` reports only its
first failure.

`JSONSource` scans at most a few times the document's size and limits path depth to 1000. A
report keeps the body only as long as the error that references it. Text is formatted only when
`Problems`, `Format` or `WriteProblem` is called. When requests succeed, the only extra work is
recording typed path segments, and with the `diagnostics` option, keeping a reference to the
body.

See [examples/diagnostics](../../../examples/diagnostics) for a server with a custom source that
replaces a whole subtree of problems.
