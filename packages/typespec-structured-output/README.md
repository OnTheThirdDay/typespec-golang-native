# @onthethirdday/typespec-structured-output

[![npm](https://img.shields.io/npm/v/@onthethirdday/typespec-structured-output)](https://www.npmjs.com/package/@onthethirdday/typespec-structured-output)

A TypeSpec emitter that writes JSON Schemas for
[OpenAI Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs).

Each schema is the same, down to key order, as the schema Pydantic v2 and the OpenAI Python SDK
send for the equivalent Pydantic model (`client.responses.parse(text_format=Model)`). The exact
rules are in the [Pydantic compatibility profile](../../docs/pydantic-compatibility-profile.md)
(version 3; its migration notes list the output changes from version 2).

## Installation

```sh
npm install --save-dev @onthethirdday/typespec-structured-output @typespec/compiler@~1.18.0
```

`@typespec/compiler` is a required peer dependency (TypeSpec 1.18, Node.js ≥ 22).
`@typespec/versioning` is an optional peer, for versioned specifications.

```tsp
import "@onthethirdday/typespec-structured-output";
using StructuredOutput;

/** A calendar event extracted from text. */
@structuredOutput
model CalendarEvent {
  name: string;
  date: plainDate;
  participants: string[];
  location: string | null;
}
```

```yaml
# tspconfig.yaml
emit:
  - "@onthethirdday/typespec-structured-output"
```

This writes `CalendarEvent.json` to `tsp-output/@onthethirdday/typespec-structured-output` (or to
`emitter-output-dir`). Use it as `text.format.schema` (Responses API) or
`response_format.json_schema.schema` (Chat Completions).

The package name starts with `@`, so quote it in YAML keys and list entries. Diagnostics are named
`@onthethirdday/typespec-structured-output/<code>`.

## Decorators

`@structuredOutput(name?: valueof string)` marks a root model. `name` is the schema name
(`json_schema.name`). It defaults to the Pydantic class name and must match
`^[a-zA-Z0-9_-]{1,64}$`.

`@schemaName("Name")` sets the Pydantic class name of a model or enum. It takes precedence over
the TypeSpec name and `@friendlyName`, and does not affect other emitters. The class name is used
for:

* the schema's `title`, its `$defs` key and `$ref` targets;
* the default root name;
* Pydantic's renaming of colliding names (`Billing__PostalAddress`).

On a template declaration it names the generic class (`Envelope[Item]`). `model X is Y` does not
inherit it. Names must be Python identifiers.

`@defaultFactory` on a property with a default models `Field(default_factory=…)`: the schema has
no `default` and the property stays optional. Target profile rules on defaults still apply, so the
OpenAI profile reports an error.

## Options

| Option | Default | Meaning |
|---|---|---|
| `target-profile` | `openai` | `openai`, `openai-fine-tuned` (no string, number or array constraint keywords) or `none` (no target validation). |
| `schema-mode` | `strict` | `strict`: the output of the SDK's `to_strict_json_schema`. `pydantic`: plain `model_json_schema()`. |
| `output-format` | `schema` | `schema`, `text-format` (Responses API `text.format`) or `response-format` (Chat Completions). |
| `optional-properties` | `error` | What to do with `a?: T`: `error`, or `nullable` (Pydantic `a: T \| None = None`). |
| `default-values` | `error` | Non-null defaults are outside the documented OpenAI subset. `error`; `omit` (leave out the `default` keyword); or `emit` (as Pydantic does, only with `target-profile: none`). |
| `mixed-enums` | `pydantic` | Enums and literal unions whose values have different types. `pydantic`: as Pydantic emits them, an `enum` without `type`, which the OpenAI profiles reject. `typed-union`: one typed `anyOf` branch per value type, which is what a Pydantic enum with a custom JSON schema produces. |
| `scalar-encodings` | `pydantic` | `pydantic`: `bytes`, `numeric`/`decimal` and non-default encodings are errors, because Pydantic's defaults differ from TypeSpec's wire format. `wire`: see [Wire encodings](#wire-encodings). |
| `api-version` | latest | The version of a `@typespec/versioning` namespace to describe. |
| `visibility` | — | `Read`, `Create`, `Update`, `Delete` or `Query`: keep only the properties visible in that lifecycle phase, at every depth. Without it, visibility is ignored, with a warning. |
| `emit-all-models` | `false` | Emit every concrete model, not only `@structuredOutput` roots. |
| `roots` | — | Write only these roots. See [Selecting roots](#selecting-roots). |
| `exclude-roots` | — | Do not write these roots. See [Selecting roots](#selecting-roots). |
| `file-layout` | `single` | Where root schema files go. See [File layout](#file-layout). |

### Wire encodings

With `scalar-encodings: wire`, each of these gets a documented Pydantic annotation:

* base64 and base64url `bytes`: strings with a canonical base64 pattern;
* booleans with `@encode(string)`: the strings `"true"` and `"false"`;
* decimals: JSON numbers.

### Selecting roots

The roots are the `@structuredOutput` models, or every model with `emit-all-models`. `roots` and
`exclude-roots` choose which roots are written as schema files. Each entry is a type name or a
namespace; a namespace includes its sub-namespaces. Use TypeSpec identifier spelling for Unicode
or backtick-escaped names.

A root that is left out:

* stays a definition (`$defs`) in the schemas that reference it, identical to what it would be
  without the selection, and is validated there;
* is not generated at all if nothing references it.

For example, `exclude-roots` can skip the `@structuredOutput` models of an imported library.

It is an error (`root-selection`) when:

* an entry is not a TypeSpec namespace or type name;
* an entry selects no root;
* an entry of `roots` selects only roots that are absent in the selected API version;
* the selection leaves no root.

### File layout

| `file-layout` | Path of a root schema file |
|---|---|
| `single` | `<Root>.json` |
| `per-namespace` | `shop/catalog/<Root>.json` |
| `per-source-file` | `catalog/products/<Root>.json`, after the project `.tsp` file that declares the root |

Only the directories differ: file names, schema contents, `$defs` and key order are the same in
every layout.

* Directory names are lower-case `[a-z0-9_]`. Windows device names (`con`, `nul`, …) get a
  trailing `_`.
* Namespaces or files whose directory names would be the same are numbered, in sorted order.
* Roots outside any namespace, or outside the project, stay at the top level.
* Root names are unique across all directories.
* When the layout changes, the files and emptied directories of the previous layout are removed.

## How schemas are produced and checked

1. **Pydantic representation.** The emitter builds what Pydantic would build, from the TypeSpec
   program. It reimplements Pydantic's naming of definitions and renaming of colliding names,
   root unpacking, removal of unused definitions and key sorting.
2. **Strict transformation.** In `strict` mode, it applies a port of the SDK's
   `_ensure_strict_json_schema`, including its `$ref` unravelling and key order.
3. **Target validation.** A separate check validates the result against the
   [OpenAI profile](../../docs/openai-profile.md):
   * the keywords allowed for each type, and the supported formats;
   * the root is an object, without `anyOf`;
   * every property is required, and every object has `additionalProperties: false`;
   * every `$ref` resolves;
   * the size limits: 5,000 properties, 10 nesting levels, 120,000 characters of names and
     enum/const values, 1,000 enum values, and the 250-value/15,000-character rule.

   Each violation is reported at the TypeSpec declaration that produced it.

**Closed models** (`...Record<never>`, which the official JSON Schema and OpenAPI emitters also
treat as closed) are Pydantic models with `ConfigDict(extra="forbid")`. `additionalProperties:
false` comes first, as Pydantic sorts it, in both schema modes. The Go emitter rejects undeclared
properties of these models. A field or array item of type `Record<never>` becomes an empty,
closed `EmptyRecord` model.

Every decorator on a type that is emitted must be supported. An unsupported one (such as
`@JsonSchema.uniqueItems`) is an error, so no constraint is lost. When compilation fails, schemas
from an earlier run are removed.

## Tests

* `test/fixtures/*`: TypeSpec/Pydantic pairs, compared with committed output of Pydantic 2.14.4
  and openai 3.59.0 in both schema modes. They include ports of the models in the OpenAI SDK's
  own `test_pydantic.py`. Further fixtures must be rejected with the expected diagnostics.
* `test/oracle.test.ts`: the keywords of each property match the official `@typespec/json-schema`
  emitter.
* `npm run refresh:pydantic-fixtures` (at the repository root) regenerates the reference output
  with `tools/pydantic-reference/generate.py`. It needs Python; the tests do not.
* `npm run test:openai` (optional, needs `OPENAI_API_KEY`) submits the emitted schemas to the
  OpenAI API. Each is reported as accepted, rejected or unverified (authentication, quota or
  infrastructure problems). It exits 0 only if all are accepted. See
  [openai-profile.md](../../docs/openai-profile.md).
