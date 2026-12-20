# OpenAI Structured Outputs target profiles

Source: <https://developers.openai.com/api/docs/guides/structured-outputs>, section "Supported
schemas" (checked 2026-11-27). There are two profiles, `openai` and `openai-fine-tuned`, both
implemented in `packages/typespec-structured-output/src/profile.ts`.

| Rule | Source | Check |
|---|---|---|
| Root is an object and does not use `anyOf` | "the root level object of a schema must be an object, and not use anyOf" | `type: "object"`, no root `anyOf` |
| Every property is required | "All fields … must be specified as required" | `required` = all `properties` keys |
| `additionalProperties: false` on every object | "must always be set in objects" | enforced per object schema |
| Supported types | String, Number, Boolean, Integer, Object, Array, Enum, anyOf | `type` values limited to these (+ `null`) |
| String keywords | `pattern`, `format` (date-time, time, date, duration, email, hostname, ipv4, ipv6, uuid) | other formats rejected |
| `minLength`, `maxLength` | listed as unsupported **only for fine-tuned models** | accepted by `openai` (our reading of the guide) |
| Number keywords | `multipleOf`, `maximum`, `exclusiveMaximum`, `minimum`, `exclusiveMinimum` | |
| Array keywords | `items`, `minItems`, `maxItems` | `prefixItems` (tuples) rejected |
| Composition | `allOf`, `not`, `dependentRequired`, `dependentSchemas`, `if/then/else` unsupported | rejected; `oneOf` rejected as undocumented |
| Definitions and recursion | `$defs` + `$ref` (`#/$defs/x` or `#`) | refs must resolve; `$ref` must not have siblings |
| `const`, `enum`, `title`, `description` | used throughout the guide and by the SDK | literals need a declared type. The guide shows an enum with `type: ["string","null"]`, so the profile allows one value type plus null, and checks each literal against it. Several non-null types in one enum are rejected. |
| `default` | not part of the documented subset | always rejected by both OpenAI profiles; `default-values: omit` drops it, `emit` is only accepted with `target-profile: none` |
| Keyword value types | JSON Schema | `type` names, `$ref` targets and `$defs` names are looked up as own properties (not through `Object.prototype`); `required` must be an array of unique names; `enum` must not be empty; `title`, `description`, `pattern` and `format` must be strings |
| Size limits | 5,000 properties, 10 nesting levels, 120,000 characters (property names, definition names, enum and const values), 1,000 enum values, ≤15,000 characters for a string enum with >250 values | all checked. Character limits count code points. Nesting depth counts nested object schemas, following references and stopping at recursion; arrays do not add a level. The guide does not say how arrays count: a unit test pins this reading, and it is the first thing to check if the acceptance suite reports a rejection. |
| Schema name | `^[a-zA-Z0-9_-]{1,64}$` (API parameter) | checked |
| Fine-tuned models | strings: minLength, maxLength, pattern, format; numbers: minimum, maximum, multipleOf; objects: patternProperties; arrays: minItems, maxItems unsupported ("For fine-tuned models, we additionally do not support … For arrays: minItems, maxItems"; re-checked 2026-11-26; `minItems`/`maxItems` are listed as supported array properties for other models) | `openai-fine-tuned` reports each of these keywords (and the exclusive bounds) wherever it occurs in the final schema as `target-incompatible`, and writes nothing. Keywords are not removed. `openai` keeps them. |

The SDK's `to_strict_json_schema` runs first, as in the SDK. Its output is not assumed to be
valid: the profile checks it separately, and schemas the profile rejects are not written.

The optional acceptance suite (`npm run test:openai`, needs `OPENAI_API_KEY`) checks that this
profile still matches the service. It emits every OpenAI-profile fixture, checks that the output
equals the committed SDK reference, and submits it to the Responses API. Each submission is:

* **accepted**: a response was started;
* **rejected**: HTTP 400 naming the schema or `text.format`;
* **unverified**: a missing key, an authentication or permission error, a rate limit, a server
  or network failure, or a reply that is not JSON or not expected.

Unverified does not count as accepted. The exit code is 0 when all are accepted, 1 for any
rejection or difference from the reference, and 2 when anything is unverified. The
classification has offline unit tests (`test/acceptance.test.mjs`).
