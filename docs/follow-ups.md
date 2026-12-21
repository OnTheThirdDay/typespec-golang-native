# Follow-ups

Work deliberately left out of the 0.4.1 release. Each item says what is known and where to start.

## Performance

* **Deep nesting.** Decoding a recursive model costs size times depth: each nested value is
  split again by every level above it (0.9 s for a chain of 4,000 `Node`s). Two options:
  * an index of the containers built in the first pass, so nested values are not split again.
    It has to reach the decoder of each nested value, which `Codec` and `json.Unmarshaler` have
    no room for, so generated types would need another decoding method (printer and runtime);
  * a limit on the nesting depth of request bodies (System.Text.Json allows 64 by default,
    serde_json 128), which changes which requests are accepted.

  Measure with `chainJSON` from `tools/bench` at depths 100 to 4,000. See
  [docs/limitations.md](limitations.md).
* **Nested writes.** Each `MarshalJSON` returns its own bytes, which the enclosing object copies,
  so writing also costs size times depth. Encoding into a shared buffer needs an append form of
  `Codec.Encode`.
* **Remaining allocations.** A 200-item request allocates 1,698 times against 1,164 in plain
  `encoding/json` ([tools/bench/README.md](../tools/bench/README.md)): one reader and one
  validator child per object, and one slice per encoded value.

## Conformance

* **A real-world contract that uses XML, multipart, unions or streaming.** The official suite
  covers these features (843 scenarios), with wire, streaming and fuzz tests on top
  ([docs/conformance.md](conformance.md)), but none of the four real-world contracts
  uses them much. Candidates must be public, stable enough to pin, and exercise the feature in
  requests and responses.

## Independent audit

* **A review of the proofs and the trusted computing base by someone who did not write them.**
  Start from the trust layers in
  [packages/typespec-go/verified/README.md](../packages/typespec-go/verified/README.md) and the
  entries checked by `node tools/dafny/dafny.mjs audit`.

## Toolchain

* **Dafny and .NET.** Move off .NET 8 (end of life 2026-11-10) to a Dafny release that fixes the
  soundness bug of automatic induction. Steps and checks: [docs/dafny-migration.md](dafny-migration.md).
