# Handler benchmarks

`node tools/bench/handlers.mjs` compares the handlers that typespec-go generates for
[`spec.tsp`](spec.tsp) with handwritten `net/http` handlers that do the same work
([`handlers_test.go`](handlers_test.go)):

- `POST /stores/{store}/orders`: a path parameter, a query parameter with a default and a
  maximum, an optional header, and a JSON body with required, optional and defaulted properties,
  a nested object and up to 200 items, each with constraints.
- `GET /stores/{store}/orders/{id}`: three parameters, a JSON reply.

Both handlers route with `http.ServeMux`, read and check the same things and write the same
JSON. `TestSameAnswers` checks that they give the same status for valid, invalid and malformed
requests, and the same order for valid ones. The handwritten handler uses `encoding/json`; it
does not refuse repeated property names, and it reads numbers as `encoding/json` does. The
generated handler refuses repeated names and reads numbers exactly, so it does more work.

| Benchmark | What it measures |
|---|---|
| `CreateSmall`, `CreateLarge` | A whole request with an order of 0 or 200 items: latency (ns/op), throughput (MB/s of body), memory. |
| `CreateInvalid` | A request with violations, answered with 400. |
| `Read` | A request with parameters only. |
| `CreateLargeParallel` | Requests served at once on every CPU: ns/op is wall time per request. |
| `ValidateLarge` | The checks alone, on an order that is already read. |
| `DecodeLarge` | Reading the body alone: the decoder the generated handler uses, against `encoding/json`. |

## Results

Intel Core i5-14500 (20 threads), Windows 11, Go 1.26.7. The median of three runs;
"generated" is after lazy validator paths (below).

| Benchmark | Generated | Handwritten | Ratio |
|---|---|---|---|
| `CreateSmall` | 20 µs, 16.7 KB, 259 allocs | 8.8 µs, 7.4 KB, 46 allocs | 2.3× |
| `CreateLarge` (200 items, 6 KB) | 0.95 ms, 765 KB, 12,716 allocs | 0.12 ms, 55 KB, 1,166 allocs | 8× |
| `CreateInvalid` | 20 µs, 19.6 KB, 257 allocs | 6.7 µs, 7.7 KB, 52 allocs | 3× |
| `Read` | 4.1 µs, 7.8 KB, 71 allocs | 2.7 µs, 6.3 KB, 27 allocs | 1.5× |
| `CreateLargeParallel` | 248 µs (25 MB/s), 765 KB, 12,725 allocs | 55 µs (112 MB/s), 64 KB, 1,173 allocs | 4.5× |
| `ValidateLarge` | 20 µs, 38.6 KB, 403 allocs | 12.9 µs, 9.9 KB, 500 allocs | 1.6× |
| `DecodeLarge` | 597 µs, 565 KB, 9,983 allocs | 77 µs, 16 KB, 631 allocs | 7.7× |

Times vary by about 30% between runs on this machine (a desktop, not an isolated host); the
ratios and the allocation counts are steadier.

### What changed, and what is left

- **Validation** was 129 µs and 3,619 allocations for the large order: `Validator.At` built the
  JSON Pointer of every position with `fmt.Sprint`, escaping and concatenation, also for checks
  that pass. The pointer is now built only when a violation or a hook needs it: 20 µs and 403
  allocations.
- **Decoding** is now most of the cost. `tsgo.NewObjectReader` reads each object with a new
  `json.Decoder`, copies every property value into a `json.RawMessage`, and the value is then
  read again by its own codec, so the bytes of a nested value are scanned once per level. The
  scanner also allocates an error for the end of every value. A reader that scans the body once
  and hands each codec its span would remove most of it; integers read through `math/big`
  (`exactRat`) are the next cost.
