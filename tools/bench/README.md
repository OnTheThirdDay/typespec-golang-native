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
| `CreateSmall` | 13.9 µs, 102 allocs | 8.9 µs, 46 allocs | 15.2 µs, 161 allocs |
| `CreateItems` 10 | 26 µs, 277 allocs | 15 µs, 101 allocs | 39 µs, 525 allocs |
| `CreateItems` 50 | 82 µs, 925 allocs | 42 µs, 307 allocs | 129 µs, 1,932 allocs |
| `CreateItems` 200 (6 KB) | 309 µs, 3,338 allocs | 151 µs, 1,164 allocs | 469 µs, 7,290 allocs |
| `Tree` depth 2 | 12.6 µs, 118 allocs | 7.8 µs, 60 allocs | 15.3 µs, 186 allocs |
| `Tree` depth 8 | 37 µs, 408 allocs | 20 µs, 162 allocs | 47 µs, 647 allocs |
| `Tree` depth 32 | 220 µs, 1,565 allocs | 81 µs, 553 allocs | 181 µs, 2,458 allocs |
| `CreateInvalid` | 12.1 µs, 82 allocs | 7.8 µs, 52 allocs | 14.6 µs, 169 allocs |
| `Read` | 6.0 µs, 63 allocs | 3.7 µs, 27 allocs | 3.9 µs, 27 allocs |
| `CreateLargeParallel` | 157 µs, 3,345 allocs | 65 µs, 1,169 allocs | 201 µs, 7,301 allocs |
| `ValidateLarge` | 20.6 µs, 403 allocs | 16.2 µs, 500 allocs | |
| `DecodeLarge` | 93 µs, 622 allocs | 88 µs, 631 allocs | 408 µs, 6,756 allocs |

With a JSON body, the generated handler is faster than the strict handwritten one, except for
deep nesting. It costs 1.5 to 2.7 times as much as plain `encoding/json`, which checks less, and
1.6 times as much for a request with parameters only (`Read`), where both handwritten handlers
do the same.

### What changed

| Benchmark | Before | After |
|---|---|---|
| `ValidateLarge` | 129 µs, 3,619 allocs | 20.6 µs, 403 allocs |
| `DecodeLarge` | 597 µs, 9,983 allocs | 93 µs, 622 allocs |
| `CreateLarge` | 1,150 µs, 15,937 allocs | 309–360 µs, 3,338 allocs |
| `CreateSmall` | 19.2 µs, 287 allocs | 13.9 µs, 102 allocs |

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

### What is left

- **Writing the reply**: in `CreateLarge`, decoding and validation take about 115 µs of the
  309–360. Most of the rest is writing the response (`MarshalJSON` through `tsgo.ObjectWriter`).
- **Deep nesting**: each nested object still splits its own bytes again, so the cost grows with
  depth times size (`Tree` at depth 32). An index of the containers, built in the first pass,
  would remove that.
