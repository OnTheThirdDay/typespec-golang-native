# Configuration

How to install and configure the emitter: its options, the formats of floats and strings,
records, null in responses, and how declarations are split over files.

## Installation

```sh
npm install --save-dev @onthethirdday/typespec-go @typespec/compiler@~1.18.0 @typespec/http@~1.18.0
```

`@typespec/compiler` and `@typespec/http` are required peer dependencies (TypeSpec 1.18,
Node.js ≥ 22). `@typespec/versioning`, `@typespec/xml`, `@typespec/streams`, `@typespec/events` and
`@typespec/sse` are optional: install the ones your specification imports. The generated code
needs Go ≥ 1.24.

```yaml
# tspconfig.yaml
emit:
  - "@onthethirdday/typespec-go"
options:
  "@onthethirdday/typespec-go":
    module: example.com/svc/api          # Go import path of the output directory (required)
    emitter-output-dir: "{project-root}/api"
```

The package name starts with `@`, so quote it in YAML keys and list entries. Without
`emitter-output-dir`, output goes to `tsp-output/@onthethirdday/typespec-go`. Diagnostics are named
`@onthethirdday/typespec-go/<code>`.

The emitter writes:

* `models.go`: the data types;
* `server.go`: the server, when the program has HTTP operations;
* `tsgo/`: a small runtime that uses only the Go standard library.

## Options

| Option | Default | Meaning |
|---|---|---|
| `module` | — (required) | Go import path of the output directory. |
| `package-name` | last element of `module` | Go package name. |
| `runtime` | `vendor` | `vendor`: copy the runtime to `<output>/tsgo`. `import`: import it from `runtime-module`. |
| `runtime-module` | — | Import path of the runtime, with `runtime: import`. |
| `emit-go-mod` | `false` | Write a `go.mod`, for an output directory that is its own module. |
| `optional-properties` | `source` | `source`: `a?: T` is absent or a value. `nullable`: optional properties without a default also accept `null`, as `*tsgo.Nullable[T]`. This matches `optional-properties: nullable` of the Structured Output emitter, so the Go types decode what a model returns for that schema. |
| `unknown-properties` | `ignore` | Undeclared properties of open models: `ignore` (as JSON Schema and OpenAPI do) or `reject`. Closed models (`...Record<never>`) always reject them. |
| `generate-server` | `true` | Generate the server for HTTP services. |
| `api-version` | `latest` | The version of a `@typespec/versioning` service to generate. |
| `file-layout` | `single` | How declarations are split over files. See [File layout](#file-layout). |
| `integer-type` | `arbitrary-precision` | Go type of `integer`: `tsgo.Integer` or `int64`. With `int64`, decoding rejects values outside the int64 range instead of rounding or wrapping them, and defaults or bounds outside the range are compile errors. |
| `invisible-properties` | `unknown` | Properties that a lifecycle visibility excludes, such as a read-only `id` in a create request. `unknown`: treat them as undeclared. `ignore`: accept and discard them. See [Visibility](validation.md#visibility-and-undeclared-properties). |
| `export-contract` | `false` | Write `typespec-go-contract.json`, so that other packages can use this package's declarations. See [Shared packages](shared-packages.md). |
| `external` | — | Namespaces or types that come from another generated package. See [Shared packages](shared-packages.md). |
| `exclude` | — | Namespaces (with their sub-namespaces) or types to leave out of the Go code. Other emitters still see them. Using an excluded declaration in generated code, or naming something that does not exist, is an error (`excluded-declaration`). |
| `validation-hooks` | `false` | Call application-defined checks. See [Application checks](errors.md#application-checks). |
| `float-format` | `shortest` | How `float32` and `float64` are written to JSON. See [Float and string formats](#float-and-string-formats). |
| `string-escaping` | `default` | How JSON strings are escaped. See [Float and string formats](#float-and-string-formats). |
| `ordered-records` | `false` | Keep the order of record entries. See [Records](#records). |
| `default-getters` | `false` | Getters that return a property's default when it is absent. See [Accessors](types.md#accessors). |
| `union-accessors` | `false` | Getters on unions for properties every variant has. See [Accessors](types.md#accessors). |
| `diagnostics` | `false` | Generate metadata for readable error messages. See [Diagnostics](diagnostics.md). |
| `response-unset-nullable` | `omit` | Write absent optional nullable properties in responses as `null`. See [Null in responses](#null-in-responses). |

### Float and string formats

`float-format` controls how floats are written. Decoding accepts all forms.

| `float-format` | Matches | Examples |
|---|---|---|
| `shortest` | Go's `encoding/json` | `1`, `1e-05` |
| `pydantic` | pydantic-core's `model_dump_json` | `1.0`, `-0.0`, `0.00001`, `1000000000000000.0`, `1e+16`, `1.5e-7` |
| `python-repr` | Python's `json.dumps` (`float.__repr__`) | `1.0`, `-0.0`, `0.0001`, `1e-05`, `1.5e-07`, `1e+16`, `5e-324` |

`float32` values are written from their shortest `float32` digits. The `pydantic` and
`python-repr` formats are tested against the pinned Pydantic and against CPython.

`string-escaping` applies to strings, object and record keys, and discriminator values:

* `default`: as `encoding/json`, without HTML escaping. U+2028 and U+2029 are escaped.
* `minimal`: as pydantic-core. Only `"`, `\` and control characters are escaped (with the short
  forms `\b \t \n \f \r`). HTML characters, non-ASCII text, U+2028 and U+2029 are written as is.

Note that `encoding/json` changes what any `MarshalJSON` returns: `json.Marshal` escapes `<`, `>`
and `&` (an `Encoder` with `SetEscapeHTML(false)` does not), and both escape U+2028 and U+2029.
To get the exact bytes, call `MarshalJSON` or a codec directly.

### Records

By default, `Record<T>` and additional properties are Go maps, written with sorted keys.

With `ordered-records: true` they are `tsgo.OrderedMap[T]`, which keeps insertion order through
decoding, `Set`, `Delete`, iteration, defaults and encoding, and rejects duplicate keys. XML
records of scalars and models keep the order of their child elements. Record-valued parameters
and form additional properties are errors with this option.

A copy of an `OrderedMap` shares its entries, as a Go map does. To copy one, `Set` every entry of
`All()` into a new map.

Outside generated code, an `OrderedMap`'s own `MarshalJSON` and `UnmarshalJSON` use the default
codecs (`tsgo.DefaultCodec[T]`) and default escaping. `float-format` and `string-escaping` apply
only to records inside generated types. To use them for a standalone map, pass
`tsgo.OrderedMapCodec(elem, escaping)` per call.

### Null in responses

By default, a server response leaves out an optional nullable property (`p?: T | null`) that is
not set. `response-unset-nullable` writes such properties as `null` instead:

* `null`: all of them.
* A list of fully qualified names:
  * a model (`Shop.Widget`, or a template such as `Shop.Page` for every instance) selects its own
    such properties, inherited ones included;
  * a property (`Shop.Widget.note`, or `Shop.Base.note` for every model that inherits it) selects
    that property.

A selection does not extend to nested models: a nested model keeps leaving out its unset
properties unless it is named too. The setting applies at every depth of response bodies, JSON
Lines items and SSE items. It does not change `MarshalJSON`, request decoding, merge patch or
the Go values.

Every name must select an optional nullable property that a server response writes, directly or
nested, in the response visibility. It is an error to name:

* a model used only in requests;
* an SSE envelope field outside the serialized data;
* a property that the response visibility excludes.

A model-only package with `export-contract: true` can select properties for its exported
response codec.

## File layout

All declarations go into one Go package. `file-layout` only decides which file each declaration
is in, so names, imports and behaviour are the same in every layout. `server.go` and the runtime
do not change.

| `file-layout` | Files |
|---|---|
| `single` | `models.go` |
| `per-namespace` | `models.<namespace>.go`, such as `models.contoso.widget_manager.go` |
| `per-source-file` | `models.<path>.go`, such as `models.sub.dir.file.go` (relative to the project root; `..` becomes `up`) |

Where each declaration goes:

| Declaration | `per-namespace` | `per-source-file` |
|---|---|---|
| named model, enum, union, scalar | its namespace | the `.tsp` file that declares it |
| anonymous model, union, tuple, literal union, alias | with the declaration it is written in | same |
| visibility variants (`WidgetCreate`), merge-patch variants (`WidgetUpdateMergePatch`), `<Base>Union` | with the model | same |
| template instance (`Page<Order>`) and its anonymous members | with the first template argument declared in the project, else with the template | same |
| request bodies built from operation parameters | the operation's namespace | the operation's file |
| global namespace, library types without a project argument, pattern variables | `models.go` | `models.go` (pattern variables and library types) |

File names are lower-case and portable:

* every name starts with `models.`, so no name looks like a `_GOOS`/`_GOARCH` build constraint
  or a Windows device name;
* a name ending in `_test` gets a trailing `_`;
* names that differ only in case are numbered in sorted order (`models.foo_bar.go`,
  `models.foo_bar_2.go`).

Within a file, declarations are sorted by name, and pattern variables are named after their
pattern, so changing one declaration does not change unrelated files.

The manifest `.typespec-go-manifest.json` lists every generated file. The next run removes those
files first, so files from an earlier layout or from removed namespaces disappear. Files you
wrote yourself are left alone.
