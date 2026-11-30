# PokéAPI

The PokéAPI contract, 102 operations imported from its OpenAPI 3.1 description: the generated
router registers every operation, and this example implements the language operations from a
fixed table (the others respond 501). The contract's `@oneOf` unions, integer bounds, string
lengths and URL scalars are enforced.

```sh
npx tsp compile .     # generates ./api
go test ./...
go run . -addr 127.0.0.1:3003
curl http://127.0.0.1:3003/api/v2/language/9/
```

The tests cover the route table, string lengths in code points, URL validation, integer bounds,
the language operations and the rejection of invalid responses ([main_test.go](main_test.go)).

## Source

[main.tsp](main.tsp) is the TypeSpec import of the
[PokéAPI OpenAPI description](https://github.com/PokeAPI/pokeapi/blob/280fe87bf834e40dfc9bd72c7620d416c5bcbff5/openapi.yml)
made by
[typespec-axum-emitter](https://github.com/seddonm1/typespec-axum-emitter/blob/3a89699f3d5a91a018b45152a893bf2c6c94ad6f/examples/pokeapi/typespec/pokeapi.tsp)
(MIT, © 2026 Mike Seddon), copied unmodified from commit `3a89699f`. The PokéAPI description
is licensed under the BSD 3-Clause License in [LICENSE.md](LICENSE.md). Pokémon and Pokémon
character names are trademarks of Nintendo. See
[THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md).
