# @onthethirdday/typespec-go

[![npm](https://img.shields.io/npm/v/@onthethirdday/typespec-go)](https://www.npmjs.com/package/@onthethirdday/typespec-go)

A TypeSpec emitter that generates Go: data models with JSON and XML serialization, defaults and
validation, and a strict HTTP server on `net/http`.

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
| `invisible-properties` | `unknown` | Properties that a lifecycle visibility excludes, such as a read-only `id` in a create request. `unknown`: treat them as undeclared. `ignore`: accept and discard them. See [Visibility](#visibility-and-undeclared-properties). |
| `export-contract` | `false` | Write `typespec-go-contract.json`, so that other packages can use this package's declarations. See [Shared packages](#shared-packages). |
| `external` | — | Namespaces or types that come from another generated package. See [Shared packages](#shared-packages). |
| `exclude` | — | Namespaces (with their sub-namespaces) or types to leave out of the Go code. Other emitters still see them. Using an excluded declaration in generated code, or naming something that does not exist, is an error (`excluded-declaration`). |
| `validation-hooks` | `false` | Call application-defined checks. See [Application checks](#application-checks). |
| `float-format` | `shortest` | How `float32` and `float64` are written to JSON. See [Float and string formats](#float-and-string-formats). |
| `string-escaping` | `default` | How JSON strings are escaped. See [Float and string formats](#float-and-string-formats). |
| `ordered-records` | `false` | Keep the order of record entries. See [Records](#records). |
| `default-getters` | `false` | Getters that return a property's default when it is absent. See [Accessors](#accessors). |
| `union-accessors` | `false` | Getters on unions for properties every variant has. See [Accessors](#accessors). |
| `diagnostics` | `false` | Generate metadata for readable error messages. See [Diagnostics](#diagnostics). |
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

## Data representation

| TypeSpec | Go |
|---|---|
| `string`, `boolean`, `int8`…`uint64`, `float32`, `float64` | Go built-in types. `float` is `float64`; `safeint` is `int64` with a range check. |
| `integer`, `numeric` | `tsgo.Integer` (a `big.Int`), or `int64` with `integer-type: int64`. |
| `decimal`, `decimal128` | `tsgo.Decimal` (exact decimal text). |
| `utcDateTime`, `offsetDateTime` | `time.Time` |
| `plainDate`, `plainTime`, `duration` | `tsgo.Date`, `tsgo.TimeOfDay`, `tsgo.Duration` (ISO 8601). |
| Unix timestamps, numeric durations | `int32`, `int64`, `integer` or `safeint` (`integer` and `safeint` as `int64`); durations also as floats. |
| `bytes` | `[]byte`: base64 or base64url in JSON, raw in binary bodies. |
| `unknown` | `json.RawMessage`: any valid JSON, kept as received. |
| `prop: T`, `prop?: T` | `T`, `*T` |
| `prop: T \| null`, `prop?: T \| null` | `tsgo.Nullable[T]`, `*tsgo.Nullable[T]`. Absent, null, zero and a value are all different. |
| `T[]` | `[]T` |
| `Record<T>` | `map[string]T`, or `tsgo.OrderedMap[T]` with `ordered-records`. |
| tuple | A struct written as a JSON array. The empty tuple `[]` is an empty struct. |
| named array (`model Docs is Doc[]`, `model Page<T> is T[]`) | A named slice type, `type Docs []Doc`, with `MarshalJSON`, `UnmarshalJSON`, `Validate` and `ApplyDefaults`. It is assignable to and from `[]Doc`. `Validate` checks its `@minItems`/`@maxItems` wherever it is used, then the items. |
| `...Record<T>` in a model | An `AdditionalProperties map[string]T` field, typed and validated. |
| `Record<never>` as a value | An empty struct whose only JSON form is `{}`. |
| `...Record<never>` in a model | A closed model: decoding rejects undeclared properties, whatever `unknown-properties` says. In an `extends` chain the nearest indexer decides, so a derived model can reopen it with `...Record<T>`. |
| model (with `extends`, spread, `is`, templates) | A struct with `MarshalJSON`, `UnmarshalJSON`, `Validate`, `ValidateWith` and `ApplyDefaults`. |
| enum, `"a" \| "b"` | A defined type with constants. Undeclared values are rejected. |
| enum with both string and number members | A sum type of the values (`New<E><Member>(v)`), checked by `Validate`. |
| `"a" \| "b" \| string` | An open enum: any string. |
| other unions | A sum type. See [Unions](#unions). |
| `@discriminator` base with derived models | `<Base>Union`. Undeclared discriminator values decode into the base model. |
| custom scalar | A defined Go type whose `Validate` checks the constraints of the whole scalar chain. |
| model under a lifecycle visibility | A variant struct (`WidgetCreate`, `WidgetRead`, …), only when the visibility changes the properties. |
| `application/merge-patch+json` body | `<Model>MergePatch`, whose optional members are absent, null or a value (RFC 7396). |

A required property with a single literal type (`kind: "cat"`) has no Go field. The value is
always written, and checked when decoding. Properties of type `never` must be absent.

**Names.** Anonymous types are named after the model that declares them (`ProductKind`,
`ProductShape`). A visibility variant of an anonymous type gets a suffix (`ProductShapeCreate`)
only when the visibility changes it. Template instances are named after their arguments:
`Page<Widget>` is `PageWidget`, `Page<Docs>` (with `model Docs is Doc[]`) is `PageDocs`, and
`Page<Doc[]>` is `PageDocArray`. A model of your own namespace named `Array` or `Record` is an
ordinary model, not the built-in.

### Unions

A union becomes a sum type with `New<U><Variant>(v)`, `Kind()` and `As<Variant>()`. Variants are
named after the union variant, or else after the variant type: `AsWidget`, `AsStringMap` for
`Record<string>`, `AsStringArray`. With `union-accessors`, unions also get getters for shared
properties (see [Accessors](#accessors)).

**Which variant is chosen.** For a union without a discriminator, the variants are tried in
declaration order. The chosen variant is the first that:

1. decodes, validates, and represents the input exactly, meaning that re-encoding it gives the
   same JSON, nested properties and exact numbers included; otherwise
2. decodes and validates; otherwise
3. decodes. Its constraint violations are then reported by `Validate`.

So `{"o":{"x":"a","y":5}}` chooses a variant whose nested model declares `y` over an earlier
variant that would drop it. When no variant represents the input exactly, properties that the
chosen variant does not declare follow `unknown-properties`. A closed variant
(`...Record<never>`) is not chosen for input with undeclared properties. When this matters, use
`unknown-properties: reject`, a discriminated union, closed models, or variants with distinct
shapes.

With OpenAPI's `@oneOf` (on the union, or on a property whose type is an inline union), a value
must be valid for exactly one variant, as JSON Schema's `oneOf` requires. Input that several
variants accept is rejected when decoding.

The choice, and the round trip of discriminated unions, are [proven correct](verified/README.md).
What a discriminated union writes is read back as the same variant. An additional property named
like the discriminator makes encoding fail, and `Validate` reports it.

**Errors when no variant decodes.** The error names the variants the input was meant for. They
are identified only by the constants the variants declare: required properties with a single
literal value, such as `kind: "circle"` or `revision: 2`, also when written as an enum member
or union variant (`type: EventType.created`). Property names do not count, and constants do not
affect which variant is chosen.

* A variant is identified when all its constants match the input, and its constants include
  those of every other matching variant. `{"type": "entry", "version": 2}` identifies the variant
  that declares `type: "entry"; version: 2`, not one that declares only `type: "entry"`.
* An identified variant's errors are returned with their JSON Pointers, all of them when errors
  are collected: `/shapes/0/radius: expected number, got string (union variant Circle)`.
  `errors.As` finds a `*tsgo.VariantError`.
* When several variants remain, a `*tsgo.UnionError` lists each one's `*tsgo.DecodeError`.
* When no variant matches, the error points at the constant that rules them out. That is a
  constant every variant declares and none matches
  (`/shapes/0/kind: "hexagon" identifies no union variant (expected "circle" or "square")`), or
  else one declared by the variants that match the most constants
  (`/items/0/version: 3 identifies no union variant (expected 1 or 2)`).

Messages list at most three variants and shorten nested messages. If a variant decodes but
violates constraints, that is a validation error (`tsgo.ValidationErrors`), not a decoding
error. Request error handlers receive these errors inside a `*tsgo.RequestError`.

## Decoding, defaults and validation

These are three separate steps. They work outside HTTP too, for example on LLM output.

1. `json.Unmarshal` (the generated `UnmarshalJSON`) checks **structure**: JSON types, required
   properties, nullability, literal and enum values, discriminators, tuple length, duplicate keys
   (rejected), integer range and exactness (`1.0` is an integer, `1.5` is not), and undeclared
   properties.
2. `ApplyDefaults()` sets **absent optional** properties that declare a default, at every depth.
   An explicit `null` is kept. Each default is a new value, so no slices or maps are shared.
   The methods are [proven](verified/README.md) to set exactly these properties.
3. `Validate()` checks **constraints** (`@minLength`, `@pattern`, `@minValue`, `@minItems`, …,
   including those of the scalar chain), at every depth. It returns `tsgo.ValidationErrors` with
   JSON Pointer paths and constraint names.

The server runs all three for every request.

The order is [proven](verified/README.md). A request without valid authentication gets a 401 and is
not decoded. Your code only runs for requests that decoded and met their constraints, with defaults
applied. Two exceptions: a JSON Lines body is read while your code runs, and a middleware can change
the request afterwards.

**Proven JSON.** The `MarshalJSON` and `UnmarshalJSON` methods of models are
[proven](verified/README.md) to accept exactly the JSON the model allows, to keep absent, null and
set properties apart, and to read back what they wrote.

**Proven validation.** The bodies of `Validate` methods come from a
[proven-correct generator](verified/README.md). For every schema and every value, decoded or built
by the application, they report exactly the declared constraints that the value violates, at any
depth. Each report carries the path, the constraint's keyword and its declared limit, in a fixed
order.
The translation of patterns to RE2, and the text of the expression it prints, are proven too.

**Float bounds.** A bound on a `float32` or `float64` property is compared with the value as the
type holds it: the JSON number and the bound are both rounded to the property's type, then
compared. So on a `float32` property `@maxValue(0.1)` accepts `0.1`. Use `decimal` when a bound
must be compared exactly.

**Patterns** are ECMAScript regular expressions in Unicode mode (the `u` flag, as JSON Schema
2020-12, Pydantic and JSON Schema validators use them), so they match code points. They are
translated to RE2 with the same meaning, including `.`, `\s`, `\uXXXX`, surrogate pairs, `\u{…}`,
`[\b]`, `[^]` and `\p{…}` (categories and scripts). These are compile errors: lookaround,
backreferences, lone surrogates, escapes that Unicode mode forbids, repetition counts above 1000,
and patterns too large or too deeply nested for Go.

**Numbers** keep every digit, in defaults, literal types and constraints.

* The Go type of every number is [proven](verified/README.md) to hold every value of its
  TypeSpec type: a number arrives unchanged (only `float` is rounded to a `float64`), a number
  outside the Go type is refused, never wrapped, and what Go writes reads back as the same value.
  This includes instants and durations written as numbers.
* Inside strings and parameters, numbers are JSON numbers: `+1`, `.5`, `1.`, `01` and
  surrounding spaces are refused.

* TypeSpec 1.18 stores numeric literals by their `float64` value, so two literals that round to
  the same `float64` (such as `9007199254740995` and `9007199254740997`) become one value. Such
  programs are a compile error (`conflated-numeric-literal`).
* Float literals and float enums compare the JSON text before rounding: `0.30000000000000001` is
  not the literal `0.3`, although both decode to the same `float64`.
* Exact numbers (`integer`, `numeric`, `decimal`, numeric durations) are limited to 10,000
  significant digits and an exponent within ±10,000 (`tsgo.MaxExactDigits`,
  `tsgo.MaxExactExponent`), because converting larger ones takes too long.

`@format` is a hint in TypeSpec and is not checked.

### Visibility and undeclared properties

A request body is decoded with the operation's payload visibility: a create request uses
`WidgetCreate`, which has no read-only `id`.

* By default, such an excluded property counts as undeclared. `unknown-properties: ignore`
  ignores it; closed models and `unknown-properties: reject` **reject** it.
* With `invisible-properties: ignore`, properties that the model declares but the visibility
  excludes (other than HTTP metadata) are accepted and discarded, at every depth, in JSON and
  form bodies. The value is not decoded or passed to the handler. Properties the model does not
  declare are still rejected where the model or `unknown-properties` says so.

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

## Shared packages

Several specifications compiled separately can share one generated Go package for the TypeSpec
declarations they all import, instead of each generating its own copy:

```yaml
# common/tspconfig.yaml (main.tsp imports the shared .tsp files)
options:
  "@onthethirdday/typespec-go": { module: example.com/shared, export-contract: true }
# orders/tspconfig.yaml (main.tsp imports the same shared .tsp files)
options:
  "@onthethirdday/typespec-go":
    module: example.com/orders
    runtime: import
    runtime-module: example.com/shared/tsgo      # the shared package's runtime
    external: { Shop.Common: ../common/tsp-output/@onthethirdday/typespec-go }
```

**`external`** maps a namespace (with its sub-namespaces) or a single type to the shared
package's output directory or contract file, relative to the project root. The most specific
entry wins. `tspconfig.yaml` does not allow dotted keys, so write the mapping as a list
(`[{ name: Shop.Common, path: ../common/tsp-output/@onthethirdday/typespec-go }]`) or as nested
objects (`{ Shop: { Common: ../common/… } }`). On the command line,
`--option @onthethirdday/typespec-go.external.Shop.Common=…` gives the nested form. Programmatic
callers can use `{ "Shop.Common": "…" }`.

Mapped declarations are imported, not generated: `Order.Total` is `shared.Money`, imported as
`externalRef0.Money` (oapi-codegen's alias convention; import paths are sorted).

**The contract.** `typespec-go-contract.json` lists every declaration of the shared package by its
fully qualified TypeSpec name (`Shop.Common.Widget`, `Shop.Common.Page<Shop.Common.Widget>`,
`Shop.Common.Widget@Create`, `Shop.Common.Pet@Union`), with its Go name and a fingerprint of its
generated code. It also records the runtime and the options that affect representation. With
`export-contract`, enums and scalars also implement `encoding.TextMarshaler`.

The consumer computes the same fingerprints from its own program, and rejects a mapping when:

* the shared package does not declare a mapped name;
* a declaration differs: changed sources or versions, augment decorators, or models derived from
  a shared `@discriminator` base (which would change `PetUnion`);
* the options differ: `unknown-properties`, `optional-properties`, `integer-type`,
  `invisible-properties`, `default-getters`, `union-accessors` or `diagnostics` (the last three
  are recorded only when enabled);
* the runtime differs: both packages must use the same runtime package (the consumer imports the
  shared package's `tsgo`, or both import the same `runtime-module`), with identical sources;
* the contract has another format (`... is not a typespec-go contract of version 4`).

These checks compare the generated code, not the typespec-go version, but using the same version
for all packages is the simple way to pass them. After upgrading, regenerate the shared package
first, then every consumer.

**Anonymous types** are identified by where they are written: the containing declaration, the
path to the type expression, the template arguments and the visibility. Two anonymous types with
the same shape written in different places stay different types, also as template arguments:
`Parcel<{ code: string }>` written in two places is two declarations.

**What the consumer generates** is what the shared package does not have: visibility and
merge-patch variants it never used (`WidgetCreate`, built from the shared nested types),
template instances over the consumer's types (`Page<Order>`), and the consumer's own models and
unions. Anonymous members of shared declarations are the shared ones.

**Null responses.** A package that exports a contract can select any of its declarations with
`response-unset-nullable`, because its consumers may respond with them. The contract records the
selection and consumers inherit it: a consumer does not repeat it, its own types that contain
shared ones follow it, and its own selection applies to its own declarations. A consumer
selection that a shared type does not implement (a property the shared package leaves out, or
`null` for all) is an error.

**XML** of mapped declarations is encoded and decoded by functions generated in the consumer,
from the (fingerprint-checked) declaration.

Linking the Go modules is up to you (`go.work`, or `require` with `replace`). Without
`external` and `export-contract`, each package is self-contained.

## Accessors

Two options add read-only methods. They do not change fields, encoding, presence or
`ApplyDefaults`, and without them the generated code stays the same.

**Default getters** (`default-getters: true`). Each optional property with a declared default
gets `Get<Field>() T`, also in derived models (for inherited properties) and visibility variants
(`WidgetCreate`):

```go
w.GetSize()  // *w.Size when present, otherwise the default
w.GetNote()  // tsgo.Nullable[string]: an explicit null stays null, absent reads as the default
```

* A present value is returned as stored, an explicit `null` included. Slices and maps are not
  copied.
* For an absent property, the default is decoded on each call. It is the value `ApplyDefaults`
  would store, and it shares no memory with the model or with other results.
* Getters do not apply nested defaults to a present value. Nested models have their own getters
  (`w.GetInner().GetX()`).
* Required properties, optional properties without a default, and merge-patch models (where
  absent means "unchanged") have no getters.
* The getter is named `Get` plus the field name. If that name is already a field or method, `_`
  is appended until it is free: properties `getSize` and `size` give the field `GetSize` and the
  getter `GetSize_`.

**Union accessors** (`union-accessors: true`). A union gets `Get<Field>() (T, bool)` for each
property that every variant has and reads the same way:

```go
name, ok := shape.GetName()  // ok is false only when no variant is set (a zero Shape)
sides, _ := shape.GetSides() // the held variant's value, or that variant's own default
color, _ := shape.GetColor() // *Color: nil when the held variant has no color
```

A property gets an accessor when all of these hold for every variant (including the default
variant of a `@discriminated` union and the base model of a `<Base>Union`):

* The variant is a model or a union. Nested unions, and derived models with their own
  discriminator, contribute the properties that have accessors in them. A union with any other
  kind of variant (a scalar, an enum, an array, …) has no accessors.
* The variant has the property (by JSON name), and it is not a constant there. A constant such as
  `kind: "cat"` has no Go field; `Kind()` tells the variants apart.
* The variant reads it as the same Go type, with the same nullability and presence:
  * required and defaulted properties read as `T` (a defaulted one as its effective value, with
    the held variant's default);
  * optional properties without a default read as `*T`, nil when absent;
  * named types must be the same declaration (`Widget` and `WidgetCreate` differ), but declared
    types with the same Go type match (`url` and `string`, different `@encode` encodings).

Properties that every variant has but that miss one of these rules are listed in the union's doc
comment, with the reason, for example `"area": Go types differ (float64 in Circle, float32 in
Square)`.

More details:

* For `envelope: "object"`, the accessors read the variant value, not the envelope.
* The second result is `false`, with the zero value, only when no variant is set.
* The accessor is named `Get` plus the first variant's field name, with `_` appended on a
  conflict, in the order of the first variant's properties.
* With `default-getters`, accessors call the variants' getters; without it, they decode the
  defaults themselves.

Shared packages and their consumers must use the same values of both options, because the shared
types carry the methods.

## Errors and application checks

### Error details

Every error that generated code returns can be read as data. `tsgo.Details(err, max)` returns
up to `max` `tsgo.ErrorDetail` records with:

* `Kind`: `decode`, `validation`, `parameter`, `content-type`, `unauthenticated`,
  `body-too-large`, `not-acceptable` or `traversal-limit`;
* `Location` and `Parameter`, also for validation errors of parameters and bodies;
* `Path`: the JSON Pointer of the problem;
* `Constraint` and `Limit`: the constraint and its parameter (the declared pattern, the bound,
  the length, the allowed values);
* `Value`: the offending value, at most 256 bytes;
* `Variant`: the innermost identified union variant; `Unions`: every identified union with its
  path, outermost first; `Variants`: the candidates when no variant was identified.

Decoding failures carry a `*tsgo.DecodeProblem` (find it with `errors.As`). Its `Kind` is one
of:

| Kind | Extra fields |
|---|---|
| `syntax`, `required`, `unknown-property`, `duplicate-property`, `never`, `union`, `precision`, `unicode` | |
| `type` | `Expected` (the JSON type), `Got` |
| `enum`, `literal`, `discriminator` | `Allowed` |
| `range` | `Expected` (the Go type), `Minimum`, `Maximum` |
| `format` | `Expected`: `date-time`, `duration`, `base64`, `int32`, … (also for parameters) |
| `items` | tuple length |

In `ErrorDetail`, the kind is the `Constraint`, and these fields fill `Expected`, `Got`,
`Allowed`, `Minimum` and `Maximum`. Use the fields, not the message text, to classify errors.

Closed enum errors carry values of the enum's underlying type (`Limit` is, for example,
`[]uint64` or `[]string`), so that undeclared and wide integer values stay exact. Numeric
discriminator values in `ErrorDetail.Allowed` are `json.Number`.

### Collected errors

Decoding keeps every independent failure in an object, array, record or tuple, up to
`tsgo.MaxCollectedErrors` per value. The first failure is still the error's message and what
`errors.As` finds, so code written for a single error works unchanged. An identified union
variant reports all of its failures, each with its path and the variant.

The server reports the first failure by default. With `ServerOptions.CollectErrors`, it decodes
every parameter and the body, validates what decoded, and passes all of it to
`RequestErrorHandler`. `ServerOptions.ErrorDetails` adds `details` to the default problem
response, and `ServerOptions.MaxErrors` limits them.

* After the operation is chosen, a malformed query string skips the query parameters, and an
  unsupported request media type skips the body. Everything else is still decoded and
  validated. The status is that of the first failure, and the handler is not called.
* Failures while choosing the operation are reported alone, and the request ends at once: a
  malformed query on a route whose operations differ by literal query values, or a
  `Content-Type` that no `@sharedRoute` operation accepts (415).
* A malformed query found while decoding parameters is a `*tsgo.DecodeProblem` of kind
  `format`.
* Metadata from custom hooks must be JSON-encodable to appear in a problem document.
  `tsgo.Details` returns the original metadata.

### Validating what decoded

When decoding fails, the decoder keeps what did decode (properties, items, entries, the
identified union variant) and records which positions failed. With `CollectErrors`, the server
validates the parts that decoded:

* a constraint violated next to a failure is reported;
* a value that did not decode (left at its zero value, a missing property, a union without an
  identified variant) is not checked;
* a collection that reached `MaxCollectedErrors` counts as failed as a whole;
* when request failures are joined, each branch must identify a retained body with
  `DecodedBodyError` for its surviving fields to be validated; a transport failure on any
  branch skips that part of the request.

Outside the server:

* `tsgo.Partial[T](err)` returns the partially decoded value of a generated type `T` (the
  `json.Unmarshal` target itself is not changed);
* `tsgo.FailedPaths(err)` returns the positions that failed;
* `tsgo.ValidateDecoded(err, partial.ValidateWith)` adds the violations of the parts that
  decoded.

Every generated type has `ValidateWith(v *tsgo.Validator)`, which records its violations at
`v`'s position.

### Application checks

With `validation-hooks: true`, you can add checks to a generated type by declaring a method in
the generated package:

```go
func (m Widget) ValidateExtension(v *tsgo.Validator) { ... }
```

Models, named arrays, unions and custom scalars support it. It runs after decoding and the
generated checks, at every depth, on values that decoded completely (with `CollectErrors`, also
next to failed siblings). It does not run on partially decoded values, and not while a union
variant is being chosen: variants are chosen by the declared constraints only, then checked
once.

A hook can only add errors:

* `v.Add(constraint, format, …)`;
* `v.AddLimit(constraint, limit, value, format, …)`;
* `v.AddError(constraint, err)`, where `errors.As` finds `err`;
* `v.AddErrorValue(constraint, value, err)`, which also reports the offending value.

To change input before decoding, use HTTP middleware.

### Wrapped and joined errors

`Details`, `FailedPaths`, `Validator.Merge` and both request problem handlers follow `Unwrap`
children in order.

* A custom error whose `Unwrap() error` is non-nil, or whose `Unwrap() []error` is non-empty,
  contributes its children. To publish validation entries together with technical causes,
  return `ValidationErrors` and set each entry's `Err` to its cause.
* An error without `Unwrap` can offer one representation through `As(any) bool`. A
  `*RequestError` supplies request metadata, and its cause, if any, is examined next. Otherwise
  the first match wins, in this order: a non-empty list of validation entries, one validation
  entry, a `*DecodeProblem` (values and pointers both work). An error with none of these counts
  as one plain failure.
* An adapter that forwards `errors.As` into a private join exposes only the first matching
  child. To expose every branch, expose the join through `Unwrap`, or publish all its failures
  in one representation.
* The same error used on several branches is reported once per occurrence.
* Validation entries, decoding problems and union failures are leaves. Their causes are still
  reachable with Go's error functions.
* `WithPath` and enclosing decoding errors prefix the JSON Pointer of everything below them. The
  nearest request with an explicit location supplies the location and parameter name.
* `Validator.Merge` keeps each validation entry's constraint, message, value, limit and cause at
  its prefixed path. Other failures become `invalid` entries. The `errors` list of the HTTP
  problem document also keeps validation messages, and its `detail` is the full message of the
  error.

**Messages.** A single problem keeps the text of the application's wrappers. For example,
wrapping `WithPath("sku", RequiredError("missing"))` in `fmt.Errorf("read: %w", err)` gives the
message `read: /sku: missing` with the path `/sku`. A join with one child can include the child's
path or `validation failed` prefix in its message. A wrapper around several branches keeps its
text on the group, and each branch has its own message.

### HTTP status and authentication

Generated authentication code and both problem handlers take the status from the first non-nil
`*tsgo.RequestError` in `errors.As` order. A wrapper can publish a status through `As` before its
children are searched, and a request error inside a validation check's cause counts too. For
example, an authenticator can return 413 that unwraps to two invalid credential fields, and both
fields keep their own paths, constraints and messages.

An authentication failure without a status is 401; other request errors without a status are 400.
Without `CollectErrors`, the authenticator classifies the first failure of a collection; with it,
the whole collection.

### Limits

`max` limits how many details are returned. Independently, one walk of an error examines at most
`MaxErrorTreeWork` (16,384) nodes and entries and queries at most `MaxErrorTreeViews` (100)
`As`-only adapters. Validation entries, recorded positions and the check of whether a request
kept its body share the work budget. Diagnostics use the budgets first; the status lookup uses
what remains, and if it cannot finish, the status comes from what diagnostics already found, or
the default.

When the budget runs out:

* the details found so far are kept, in order, followed by a `traversal-limit` record for the
  rest, which carries `ErrErrorTreeLimit`;
* `FailedPaths` returns the root, so validation of what decoded skips the whole value or request
  part;
* `Validator.Merge` records the limit at its current prefix;
* both HTTP handlers add the marker to `errors` and use its message as the summary; the detailed
  handler also adds it to `details` if `max` allows;
* a call that already returned `max` details stops there;
* if a collection is too large to copy, `WithPath` keeps the original error and partial value
  under one prefixed `DecodeError`;
* without `CollectErrors`, the limit is reported if the first failure cannot be reached.

These limits cover the runtime's own work. Your `Error`, `Unwrap` and `As` methods must limit
their own work and return the same causes on every call. An inconclusive check of the request
body size excludes the body from validation of what decoded.

### Doc comments

TypeSpec documentation becomes Go doc comments, written in the form gofmt produces
(`go/doc/comment`), so gofmt leaves them as they are. The emitter uses a port of Go's comment
parser and printer, tested against Go's own.

## Diagnostics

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

### Diagnostic fields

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

### Paths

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

### Messages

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

### Values and diagnostic sources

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
[examples/diagnostics](../../examples/diagnostics)). A source runs on the request's goroutine, at
most once per problem. It must do bounded work, must not keep the request, and must answer
`missing` or `unavailable` rather than present changed values as the client's. The generated
decoder itself changes nothing: byte order marks, `NaN`, numbers in strings and duplicate keys
are rejected.

### Order and duplicates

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

### Union labels and object names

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

### Application problems and suppression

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

### Limits

Reports use the budgets of `Details` and return at most `opts.MaxProblems` problems (default
`MaxCollectedErrors`). `Report.Incomplete` is set when a limit is reached, or when a decoded
collection stopped at `MaxCollectedErrors`. A server without `CollectErrors` reports only its
first failure.

`JSONSource` scans at most a few times the document's size and limits path depth to 1000. A
report keeps the body only as long as the error that references it. Text is formatted only when
`Problems`, `Format` or `WriteProblem` is called. When requests succeed, the only extra work is
recording typed path segments, and with the `diagnostics` option, keeping a reference to the
body.

See [examples/diagnostics](../../examples/diagnostics) for a server with a custom source that
replaces a whole subtree of problems.

## Strict server

```go
type StrictServerInterface interface {
	WidgetsRead(ctx context.Context, request WidgetsReadRequestObject) (WidgetsReadResponseObject, error)
	// ...
}

h := api.NewHandler(impl, api.ServerOptions{
	Authenticate:        myAuth,  // without it, operations with @useAuth answer 401
	Middlewares:         []api.StrictMiddlewareFunc{logging},
	ValidateResponses:   true,
	MaxRequestBodyBytes: 1 << 20, // default 10 MiB
})
// or api.RegisterHandlers(mux, impl, opts) on an existing *http.ServeMux
```

**Requests and responses**

* Request objects hold the decoded, defaulted and validated parameters and body. Struct tags
  such as `tsp:"query,name"` show the wire names.
* Each operation has its own response interface, implemented only by its responses
  (`WidgetsRead200JSONResponse`, `WidgetsRead404JSONResponse`, `…4XXJSONResponse` with a
  `StatusCode`, `…DefaultJSONResponse`). Returning another operation's response does not
  compile.
* Errors are RFC 9457 problem documents by default (`RequestErrorHandler`,
  `ResponseErrorHandler`). Errors returned by handlers are not shown to clients. The statuses
  400, 401, 406, 413 and 415 are used for their specific causes.
* Cancellation reaches handlers through `r.Context()`, and streams stop when the client
  disconnects.
* `@server` URLs are deployment configuration: mount the handler under the server's path
  (`http.StripPrefix`).

**Routing**

* Routes use Go 1.22 `ServeMux` patterns.
* Routes that `ServeMux` cannot express use a compiled template behind a `{tail...}` pattern:
  RFC 6570 expressions inside path segments, label, matrix and path styles, optional `{/x}`,
  records and literal query text. Expressions with several variables (`{a,b}`) and prefix
  modifiers (`{s:3}`, when `@maxLength` does not exceed the prefix) are supported.
* How the variables are read is [proven correct](verified/README.md): the path a client builds
  from the template binds each variable to its value. A template in which different values give
  the same path (`{x}{y}`, `{x}-{y}`, `{.x}{.y}`) is a compile error: separate the variables with a
  character their values cannot contain, such as `/`. A label (`{.x*}`) or reserved (`{+x}`) list
  whose items may contain its separator gets the warning `ambiguous-expansion`, because RFC 6570
  does not escape it.
* When several operations match a path, the first difference between their templates decides:
  literal text first, then an expression with literal text (`{name}.json`), then a variable, then
  the rest of the path. The order of declaration does not matter. This also holds for routes that
  `ServeMux` rejects side by side (`/runners/deprecations/{version}` and `/runners/{id}/labels`).
* The patterns and the choice of the operation are [proven correct](verified/README.md): the
  server registers without a panic, and the preferred operation answers. A path with a segment
  `%2F` gets 404, because `ServeMux` reads that segment as a trailing slash.
* `@sharedRoute` operations are chosen by `Accept` (the most specific matching media range,
  then q-value) and `Content-Type`; 406 or 415 when none matches.
* A malformed query string is a 400.

**Parameters**

* A model in a path parameter binds from RFC 6570 key/value pairs: `/items/{filter}` accepts
  `/items/n,2,label,a%2Cb`. Binding checks required fields, encoded property names and closed
  models. Exploded matrix keys with an empty value are written `;label`.
* An exploded query model or record reads its own names: a model the names it declares, a record
  the names no other query parameter reads. Two parameters that would read the same names are a
  compile error. A required exploded model whose names are all absent is an empty model.
* A nullable parameter (`@query after?: string | null`, common in OpenAPI imports) binds as its
  non-null type, because a query string cannot carry null.
* A union of scalars and arrays of scalars (`string | string[]`, `integer | string`) binds by the
  union rule: the first variant, in declaration order, that decodes and meets its constraints,
  else the first that decodes. `?tags=a` is the string; `?tags=a&tags=b` is the array.

**Bodies**

* JSON (`*/*+json`), text, binary, `Http.File` and JSON merge patch.
* `multipart/form-data`, as a model or a tuple, in requests and responses.
* `application/x-www-form-urlencoded`, in requests and responses. Fields holding objects (a
  nested model, an array of models) are JSON text, the OpenAPI default for form fields.
* XML, following the `@typespec/xml` rules.
* `@body body: void`: no body.
* Server-sent events: `SSEStream<E>` becomes `iter.Seq[tsgo.SSE[E]]`, flushed after each event.
  Union-typed events, nested `@data` envelopes and text events of any type with a text form are
  supported.
* JSON Lines: `JsonlStream<T>` responses are `iter.Seq[T]`; requests are `iter.Seq2[T, error]`,
  decoded as they are read.

A request stream is the request body: an invalid item fails the request with 400, even if the
handler stopped reading early (the rest is read, up to the body limit). With
`ValidateResponses`, each streamed response item is validated. An invalid first item gives a
500 problem response; a later one closes the connection, because the status was already sent.

## Limitations

See [docs/limitations.md](../../docs/limitations.md) and the
[feature matrix](../../docs/feature-matrix.md). Anything unsupported is a compile error at the
declaration that uses it, and files from an earlier run are removed.
