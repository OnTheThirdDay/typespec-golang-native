# Handler benchmarks

`node tools/bench/handlers.mjs` compares the handlers that typespec-go generates for
[`spec.tsp`](spec.tsp) with handwritten `net/http` handlers that do the same work
([`handlers_test.go`](handlers_test.go)):

- `POST /stores/{store}/orders`: a path parameter, a query parameter with a default and a
  maximum, an optional header, and a JSON body with required, optional and defaulted properties,
  a nested object and up to 200 items, each with constraints.
- `GET /stores/{store}/orders/{id}`: three parameters, a JSON reply.

Both handlers route with `http.ServeMux`, read and check the same things and write the same
JSON. Plain `encoding/json` lets through what the generated decoder refuses: repeated property
names, bytes that are not UTF-8, and escapes of unpaired surrogates. So there are two
handwritten handlers:

- **handwritten**: `encoding/json` and the checks of every constraint, required property and
  default. This is the usual handwritten handler.
- **handwritten-strict**: the same, and it also refuses what the generated decoder refuses
  (`strictCheck`). It gives the same guarantees.

`TestSameAnswers` checks that the generated and the strict handler give the same status for
valid, invalid and malformed requests (repeated names, invalid UTF-8, unpaired surrogates
included), and the same reply for valid ones.

| Benchmark | What it measures |
|---|---|
| `CreateSmall`, `CreateLarge` | A whole request with an order of 0 or 200 items: latency (ns/op), throughput (MB/s of body), memory. |
| `CreateItems` | The same with 0, 10, 50 and 200 items: how the cost grows with the size. |
| `Tree` | A recursive model nested 2, 8 and 32 deep: how the cost grows with the depth. |
| `CreateInvalid` | A request with violations, answered with 400. |
| `Read` | A request with parameters only. |
| `CreateLargeParallel` | Requests served at once on every CPU: ns/op is wall time per request. |
| `ValidateLarge` | The checks alone, on an order that is already read. |
| `DecodeLarge` | Reading the body alone: the decoder the generated handler uses, against `encoding/json`. |

## Results

Intel Core i5-14500 (20 threads), Windows 11, Go 1.26.7; the median of three runs. Times vary by
about 30% between runs on this machine (a desktop, not an isolated host); the ratios and the
allocation counts are steadier.

| Benchmark | Generated | Handwritten | Handwritten, strict |
|---|---|---|---|
| `CreateSmall` | 6.7 µs, 66 allocs | 5.1 µs, 46 allocs | 14.3 µs, 161 allocs |
| `CreateItems` 10 | 18 µs, 158 allocs | 13 µs, 101 allocs | 34 µs, 525 allocs |
| `CreateItems` 50 | 51 µs, 486 allocs | 35 µs, 307 allocs | 111 µs, 1,932 allocs |
| `CreateItems` 200 (6 KB) | 195 µs, 1,698 allocs | 125 µs, 1,164 allocs | 391 µs, 7,290 allocs |
| `Tree` depth 2 | 9.1 µs, 82 allocs | 7.1 µs, 60 allocs | 13.2 µs, 186 allocs |
| `Tree` depth 8 | 25 µs, 264 allocs | 17 µs, 162 allocs | 40 µs, 647 allocs |
| `Tree` depth 32 | 146 µs, 989 allocs | 58 µs, 553 allocs | 143 µs, 2,458 allocs |
| `CreateInvalid` | 14.2 µs, 83 allocs | 8.3 µs, 52 allocs | 14.1 µs, 169 allocs |
| `Read` | 3.2 µs, 39 allocs | 2.8 µs, 27 allocs | 2.8 µs, 27 allocs |
| `CreateLargeParallel` | 122 µs, 1,701 allocs | 51 µs, 1,169 allocs | 169 µs, 7,301 allocs |
| `ValidateLarge` | 16.9 µs, 403 allocs | 13.2 µs, 500 allocs | |
| `DecodeLarge` | 64 µs, 623 allocs | 77 µs, 631 allocs | 331 µs, 6,756 allocs |

With a valid JSON body the generated handler is faster than the strict handwritten one, except at
depth 32, where they are even. A refused body (`CreateInvalid`) costs the same as in the strict
handler. The generated handler costs 1.3 to 2.5 times as much as plain `encoding/json`, which
checks less, and 1.15 times as much for a request with parameters only (`Read`).

### What changed

| Benchmark | Before | After |
|---|---|---|
| `ValidateLarge` | 129 µs, 3,619 allocs | 16.9 µs, 403 allocs |
| `DecodeLarge` | 597 µs, 9,983 allocs | 64 µs, 623 allocs |
| `CreateLarge` | 1,150 µs, 15,937 allocs | 195–310 µs, 1,698 allocs |
| `CreateSmall` | 19.2 µs, 287 allocs | 6.7 µs, 66 allocs |

- **Validation**: `Validator.At` built the JSON Pointer of every position with `fmt.Sprint`,
  escaping and concatenation, also for checks that pass. It is now built only when a violation
  or a hook needs it.
- **Decoding**: `tsgo.NewObjectReader` read each object with a new `json.Decoder`, copied every
  property into a `json.RawMessage` and kept two maps. It now splits the object in one pass over
  the bytes (`runtime/fastjson.go`), keeps each property as a span of the input, and holds up to
  eight properties without a map. Arrays are split the same way. Plain integers, plain strings
  and the syntax check of numbers no longer go through `math/big` or `encoding/json`. Anything
  else (errors, escaped keys, very deep nesting) goes to the previous code, so what is accepted
  and every error stay the same. `runtime/fastjson_test.go` checks this against `encoding/json`
  and the previous code, with random and fuzzed input.

- **Writing**: strings and property names went through a new `json.Encoder` each, even when
  they need no escaping, and so did every property name of every object written. Those are now
  written as they are; anything that needs escaping goes to the previous code, so the bytes are
  the same (`TestFastStringEncode`, `FuzzFastStringEncode`). An object reader holds four
  properties inline instead of eight, which halves its size for small objects. Run one after the
  other in the same session, against the runtime before this change, requests take 13 to 35% less
  time, 21 to 37% fewer bytes and about half the allocations.

### What is left

- **Deep nesting**: each nested value is split again by every level above it, so the cost grows
  with depth times size. That matters only for recursive models, where a client chooses the
  depth: a chain of 4,000 nested `Node`s (104 KB) takes about 0.9 s against 38 ms for the strict
  handwritten handler; before the decoder change it took 2.6 s, with `encoding/json` doing the
  same rescans. Writing has the same shape, as each nested `MarshalJSON` copies its children's
  bytes into its own. An index of the containers built in the first pass would make it linear,
  but it has to reach the decoder of each nested value, which the `Codec` and
  `json.Unmarshaler` interfaces have no room for: generated types would need another decoding
  method. A limit on the nesting depth of request bodies would bound the cost instead.
