# Shared packages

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
