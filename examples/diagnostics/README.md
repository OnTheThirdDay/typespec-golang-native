# Diagnostics

An order service that answers invalid requests with one readable line per problem, in the order
the client wrote them, using the `diagnostics` emitter option ([main.tsp](main.tsp),
[tspconfig.yaml](tspconfig.yaml)).

```sh
npx tsp compile .     # generates ./api
go test ./...
go run . -addr 127.0.0.1:3003
curl -s -H 'Content-Type: application/json' http://127.0.0.1:3003/orders \
  -d '{"items":[{"type":"book","version":2,"isbn":"x","quantity":500,"colour":"red"},{"type":"toy"}],"priority":"high"}'
```

The response is the default RFC 9457 problem document with `diagnostics` added:

```text
items[0].quantity (book v2): must be at most 100, got 500
items[0].colour (book v2): is not a field of book v2 (fields: type, version, isbn, quantity, format), got "colour"
items[1].type: must be "book" or "gift", got "toy"
priority: must be an integer or null, got "high"
```

[main.go](main.go) shows what the application owns:

- **Normalization with a custom diagnostic source.** Legacy clients send a byte order mark and
  quantities as strings. Middleware strips the mark and re-encodes the body with numbers before
  the generated decoder sees it (the decoder itself accepts neither), and installs
  `tsgo.WithDiagnosticSource` over what the client sent: reports show `got "0"`, not `got 0`,
  with offsets counted from the client's first byte.
- **Application problems with subtree replacement.** Items of the retired version 1 get one
  hint (`items[0].version (book v1): is retired; send version 2, got 1`) that replaces every
  generated problem at or below the item. The request is rejected either way, with the same
  status; the generated problems stay available through `Report.Generated`.
- **Exposure.** The service opts in to showing clients their values (`ExposeValues`), bounded
  to 64 bytes each.

The tests ([main_test.go](main_test.go)) cover these through the real handler.
