# Decoding, defaults and validation

These are three separate steps. They work outside HTTP too, for example on LLM output.

1. `json.Unmarshal` (the generated `UnmarshalJSON`) checks **structure**: JSON types, required
   properties, nullability, literal and enum values, discriminators, tuple length, duplicate keys
   (rejected), integer range and exactness (`1.0` is an integer, `1.5` is not), and undeclared
   properties.
2. `ApplyDefaults()` sets **absent optional** properties that declare a default, at every depth.
   An explicit `null` is kept. Each default is a new value, so no slices or maps are shared.
   The methods are [proven](../verified/README.md) to set exactly these properties.
3. `Validate()` checks **constraints** (`@minLength`, `@pattern`, `@minValue`, `@minItems`, …,
   including those of the scalar chain), at every depth. It returns `tsgo.ValidationErrors` with
   JSON Pointer paths and constraint names.

The server runs all three for every request.

The order is [proven](../verified/README.md). A request without valid authentication gets a 401 and is
not decoded. Your code only runs for requests that decoded and met their constraints, with defaults
applied. Two exceptions: a JSON Lines body is read while your code runs, and a middleware can change
the request afterwards.

**Proven JSON.** The `MarshalJSON` and `UnmarshalJSON` methods of models are
[proven](../verified/README.md) to accept exactly the JSON the model allows, to keep absent, null and
set properties apart, and to read back what they wrote.

**Proven validation.** The bodies of `Validate` methods come from a
[proven-correct generator](../verified/README.md). For every schema and every value, decoded or built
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

* The Go type of every number is [proven](../verified/README.md) to hold every value of its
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

## Visibility and undeclared properties

A request body is decoded with the operation's payload visibility: a create request uses
`WidgetCreate`, which has no read-only `id`.

* By default, such an excluded property counts as undeclared. `unknown-properties: ignore`
  ignores it; closed models and `unknown-properties: reject` **reject** it.
* With `invisible-properties: ignore`, properties that the model declares but the visibility
  excludes (other than HTTP metadata) are accepted and discarded, at every depth, in JSON and
  form bodies. The value is not decoded or passed to the handler. Properties the model does not
  declare are still rejected where the model or `unknown-properties` says so.
