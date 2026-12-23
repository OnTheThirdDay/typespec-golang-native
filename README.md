# TypeSpec emitters: native Go and OpenAI Structured Outputs

This repository has two independent [TypeSpec](https://typespec.io) 1.18 emitters.

| Package | npm | Output | Docs |
|---|---|---|---|
| [`@onthethirdday/typespec-go`](packages/typespec-go) | [![npm](https://img.shields.io/npm/v/@onthethirdday/typespec-go)](https://www.npmjs.com/package/@onthethirdday/typespec-go) | Go code: a strict HTTP server on `net/http` (Go ≥ 1.24), models, serialization (JSON, XML, multipart, forms, SSE, JSON Lines), defaults and validation. | [README](packages/typespec-go/README.md) · [Reference](packages/typespec-go/docs/README.md) · [Changelog](packages/typespec-go/CHANGELOG.md) |
| [`@onthethirdday/typespec-structured-output`](packages/typespec-structured-output) | [![npm](https://img.shields.io/npm/v/@onthethirdday/typespec-structured-output)](https://www.npmjs.com/package/@onthethirdday/typespec-structured-output) | JSON Schemas for OpenAI Structured Outputs, the same as Pydantic 2.14.4 with openai 3.59.0 produces. | [README](packages/typespec-structured-output/README.md) · [Changelog](packages/typespec-structured-output/CHANGELOG.md) |

Each package has its own version and changelog. [RELEASING.md](RELEASING.md) describes how they
are released.

When an emitter cannot represent something exactly, it reports an error at that declaration and
writes nothing. Output from an earlier run is removed.

## Quick start

```sh
npm ci            # Node >= 22
npm test          # builds, runs every suite (including go vet and go test), checks the feature matrix
```

[examples/widget-service](examples/widget-service) uses both emitters:

* `main.tsp`: the TypeSpec definition.
* `tspconfig.yaml`: emits the Go package to `api/` and the schemas to `schemas/`.
* `main.go`: implements the generated `StrictServerInterface`.

Two more examples use real-world contracts, imported from OpenAPI with
[typespec-axum-emitter](https://github.com/seddonm1/typespec-axum-emitter):

* [examples/petstore](examples/petstore): all 19 operations of the Swagger Petstore, with forms,
  uploads and authentication.
* [examples/pokeapi](examples/pokeapi): the 102 operations of PokéAPI.

`npm run test:real-world` also generates and checks the GitHub REST API (1,281 operations) and
OpenAI contracts, downloaded at a pinned commit.

## Documentation

* [Feature matrix](docs/feature-matrix.md) ([JSON](docs/feature-matrix.json)): each feature, its
  status in each emitter, and the tests that cover it.
* [Conformance testing](docs/conformance.md): the test suites and how to run them, the HTTP spec
  categories, the upstream scenarios that do not apply or are adjusted, and how to upgrade pinned
  upstream versions.
* [Known limitations](docs/limitations.md).
* [tests/cross-emitter](tests/cross-emitter) (`npm run test:cross`): checks that both emitters
  agree on the same specifications.
* [Pydantic compatibility profile](docs/pydantic-compatibility-profile.md) and
  [OpenAI target profile](docs/openai-profile.md).
* [Reuse assessment](docs/reuse-assessment.md): what was reused from the official JSON Schema
  emitter, Azure's Go emitter, ogen and oapi-codegen, and why the rest was not, with experiments
  in [experiments/](experiments).

## Reproducibility

These are pinned:

* TypeSpec and the npm dependencies, by exact versions and `package-lock.json`.
* The Go runtime module, by `go.sum`.
* The Python reference toolchain, by `tools/pydantic-reference/uv.lock`.

The Pydantic reference output is committed, so the tests need neither Python nor network access.
To regenerate it, install [uv](https://docs.astral.sh/uv/) and run
`npm run refresh:pydantic-fixtures`.

## License

MIT, see [LICENSE](LICENSE). Code copied or adapted from Azure typespec-go, ogen, oapi-codegen,
Pydantic and openai-python is credited in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
