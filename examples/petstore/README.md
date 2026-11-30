# Petstore

A Go server for the Swagger Petstore contract: all 19 operations, with in-memory storage and
demo credentials. It uses JSON, URL-encoded forms (object-valued fields as JSON text, as OpenAPI
specifies), binary uploads, the header API key and OAuth2 bearer tokens.

```sh
npx tsp compile .     # generates ./api
go test ./...
go run . -addr 127.0.0.1:3002
curl -H 'api_key: demo-key' http://127.0.0.1:3002/api/v3/store/inventory
```

The tests cover the pet and image lifecycle, authentication before body decoding, form bodies,
orders and users ([main_test.go](main_test.go)).

## Source

[main.tsp](main.tsp) is the TypeSpec adaptation of the
[Swagger Petstore OpenAPI contract](https://github.com/swagger-api/swagger-petstore/blob/5cb909fc7780bc708151bce0014939acba8b212a/src/main/resources/openapi.yaml)
(Apache-2.0) made by
[typespec-axum-emitter](https://github.com/seddonm1/typespec-axum-emitter/blob/3a89699f3d5a91a018b45152a893bf2c6c94ad6f/examples/petstore/typespec/petstore.tsp)
(MIT, © 2026 Mike Seddon), copied unmodified from commit `3a89699f`. See
[THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md).
