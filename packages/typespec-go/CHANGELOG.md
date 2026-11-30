# Changelog

All notable changes to `@onthethirdday/typespec-go` are recorded here. The package follows
[Semantic Versioning](https://semver.org/). While the major version is 0, a minor release can
contain breaking changes; a patch release does not.

Changes that affect generated code are called out, because regenerating with a new version can
change the generated Go API, its wire behaviour or its runtime. Packages that share declarations
(`export-contract`, `external`) must be regenerated with the same version.

## [0.1.2] - 2026-11-30

- Option `default-getters`: optional properties with a declared default get `Get<Field>() T`,
  which returns the stored value or a fresh copy of the default (an explicit null is kept).
- Option `union-accessors`: unions get `Get<Field>() (T, bool)` for each property that every
  variant has with the same Go type, nullability and presence, including nested, discriminated
  and polymorphic unions and shared package types. Other shared properties are listed in the
  union's doc comment.
- Both options are off by default; generated code without them is unchanged. They are
  representation options of shared packages, recorded in contracts only when enabled.

### Fixed

- Properties, parameters and response headers spelled like a generated method no longer produce
  Go that does not compile: a model property `validateWith` is now the field `ValidateWith_`, a
  `marshalResponseJSON` property of a model with response nulls is `MarshalResponseJSON_`, a
  `validateWith` parameter is `ValidateWithParam`, and a response header named like the
  variant's `Visit<Operation>Response` method gets the suffix `Header`. Fields that compiled
  before keep their names.

## [0.1.1] - 2026-11-29

No changes to the emitter, its runtime or generated code. This release is the first one
published through npm trusted publishing (OIDC), with provenance.

## [0.1.0] - 2026-11-29

Initial public release, for TypeSpec 1.18 (`@typespec/compiler` and `@typespec/http` ~1.18.0)
and Go ≥ 1.24.

- Go data models for TypeSpec models, enums, unions (including discriminated unions), records,
  arrays, tuples and scalars, with JSON and XML serialization, defaults and validation.
- A strict `net/http` server (`generate-server`) with typed request and response objects,
  parameter binding, content negotiation, JSON, XML, multipart, form, text, SSE and JSON Lines
  bodies, authentication hooks and collected request errors.
- A vendored runtime (`tsgo/`) that depends only on the Go standard library, or a shared runtime
  imported from another generated package (`runtime: import`).
- Shared packages: declarations generated once and imported by other specifications through
  `export-contract` and `external`, checked by contract format 4.
- File layouts (`single`, `per-namespace`, `per-source-file`) with a manifest that removes stale
  outputs, and deterministic, gofmt-clean output.
- Fail-closed diagnostics: a construct that cannot be represented exactly is reported at its
  declaration and nothing is written.
