# Changelog

All notable changes to `@onthethirdday/typespec-structured-output` are recorded here. The package
follows [Semantic Versioning](https://semver.org/). While the major version is 0, a minor release
can contain breaking changes; a patch release does not.

Changes to emitted schemas are called out, including changes of the
[Pydantic compatibility profile](https://github.com/OnTheThirdDay/typespec-golang-native/blob/master/docs/pydantic-compatibility-profile.md)
version.

## [0.1.4] - 2026-12-23

No changes to the emitter or emitted schemas. The links of the README now work on npm, and the
notes on testing moved to [docs/testing.md](docs/testing.md).

## [0.1.3] - 2026-12-20

No changes to the emitter or emitted schemas. The README is rewritten to be shorter and plainer.

## [0.1.2] - 2026-12-09

No changes to emitted schemas. The emitter accepts the `TypeSpecGo.@label` and
`TypeSpecGo.@objectName` decorators of `@onthethirdday/typespec-go` 0.2.0 (diagnostic labels and
object names for Go) instead of rejecting them as unsupported, so specifications can use both
emitters.

## [0.1.1] - 2026-11-29

No changes to the emitter or emitted schemas. This release is the first one published through
npm trusted publishing (OIDC), with provenance.

## [0.1.0] - 2026-11-29

Initial public release, for TypeSpec 1.18 (`@typespec/compiler` ~1.18.0).

- JSON Schemas for OpenAI Structured Outputs from `@structuredOutput` models, structurally
  identical (including key order) to Pydantic 2.14.4 with openai-python 3.59.0, under
  compatibility profile version 3.
- Target profiles `openai`, `openai-fine-tuned` and `none`; schema modes `strict` (the SDK's
  strict transform) and `pydantic`; output as a plain schema, a Responses API `text.format` or a
  Chat Completions `response_format`.
- `@structuredOutput` and `@schemaName` decorators, root selection (`roots`, `exclude-roots`,
  `emit-all-models`), visibility and `@typespec/versioning` version selection.
- File layouts (`single`, `per-namespace`, `per-source-file`) with a manifest that removes stale
  outputs.
- Fail-closed diagnostics: a construct the target cannot represent exactly is reported at its
  declaration and nothing is written.
