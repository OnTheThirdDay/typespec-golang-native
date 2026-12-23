# typespec-go documentation

Reference documentation for [`@onthethirdday/typespec-go`](../README.md). Start with the
[README](../README.md) for installation and a quick start.

| Page | Contents |
|---|---|
| [Configuration](configuration.md) | Installation details, every emitter option, float and string formats, records, null in responses, file layout. |
| [Types and serialization](types.md) | How TypeSpec types map to Go, names, unions and how a variant is chosen, accessors, doc comments. |
| [Decoding, defaults and validation](validation.md) | What decoding, `ApplyDefaults` and `Validate` check, float bounds, patterns, numbers, visibility. |
| [Server](server.md) | The strict server interface, requests and responses, routing, parameters, bodies and streams. |
| [Errors and application checks](errors.md) | Error details, collected errors, validating what decoded, validation hooks, wrapped errors, HTTP status, limits. |
| [Diagnostics](diagnostics.md) | Readable messages for clients: fields, paths, messages, values and sources, order, union labels, application problems. |
| [Shared packages](shared-packages.md) | One Go package for declarations that several specifications share: `external`, the contract and its checks. |

Elsewhere:

* [Formal verification](../verified/README.md): what is proven, what is trusted and what is not.
* [Known limitations](../../../docs/limitations.md) and the [feature matrix](../../../docs/feature-matrix.md).
* [Conformance testing](../../../docs/conformance.md).
* [Benchmarks](../../../tools/bench/README.md).
* [Changelog](../CHANGELOG.md).
