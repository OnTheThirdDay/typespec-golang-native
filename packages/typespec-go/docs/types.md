# Types and serialization

How TypeSpec types become Go types, how unions are represented and chosen, the optional
accessor methods, and doc comments.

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

The choice, and the round trip of discriminated unions, are [proven correct](../verified/README.md).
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


## Doc comments

TypeSpec documentation becomes Go doc comments, written in the form gofmt produces
(`go/doc/comment`), so gofmt leaves them as they are. The emitter uses a port of Go's comment
parser and printer, tested against Go's own.
