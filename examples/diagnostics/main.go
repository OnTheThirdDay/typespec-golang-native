// Command orders serves the Orders contract (main.tsp) and answers invalid requests with one
// readable line per problem, in the order the client wrote them:
//
//	tsp compile .            # generates ./api (option diagnostics)
//	go run . -addr :3003
//	curl -s -H 'Content-Type: application/json' http://127.0.0.1:3003/orders \
//	  -d '{"items":[{"type":"book","version":2,"isbn":"x","quantity":500}],"priority":"high"}'
//
// It shows the three parts an application owns:
//
//   - Normalization: legacy clients send a byte order mark and quantities as strings. The
//     middleware normalizes the body before the generated decoder sees it (the decoder itself
//     never accepts either) and installs a diagnostic source over what the client sent, so
//     reports show the client's own values and positions.
//   - Application problems: items of the retired version 1 get one migration hint instead of
//     their field-by-field problems (a presentation choice: the request is rejected either way,
//     with the same status).
//   - The response: the default RFC 9457 document, plus the readable "diagnostics".
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"flag"
	"io"
	"log"
	"net/http"
	"strconv"

	"example.com/orders/api"
	"example.com/orders/api/tsgo"
)

type orders struct{}

func (orders) CreateOrder(_ context.Context, r api.CreateOrderRequestObject) (api.CreateOrderResponseObject, error) {
	return api.CreateOrder201JSONResponse{Body: r.Body}, nil
}

// The service shows clients the values they sent (values are withheld by default).
var diagnosticOptions = tsgo.DiagnosticOptions{ExposeValues: true, MaxValueBytes: 64}

// reportErrors is the RequestErrorHandler: the generated problems, with the application's own.
func reportErrors(w http.ResponseWriter, r *http.Request, err error) {
	rep := tsgo.DiagnoseRequest(r, err, diagnosticOptions)
	retired := map[int]bool{}
	for _, d := range rep.Generated() {
		// A problem inside an item identified as version 1: one hint at its version replaces
		// everything reported at or below the item (items[1] does not contain items[10]).
		for _, v := range d.Variants {
			if v.Variant == "BookV1" && len(v.Path) == 2 && !retired[v.Path[1].(int)] {
				retired[v.Path[1].(int)] = true
				item := v.Path
				rep.Add(tsgo.Diagnostic{
					Path:     append(item[:2:2], "version"),
					Variants: []tsgo.VariantContext{v},
					Message:  "is retired; send version 2",
				}, tsgo.Scope{Path: item, Subtree: true})
			}
		}
	}
	rep.WriteProblem(w)
}

// legacyBodies normalizes legacy request bodies: it strips a byte order mark and turns item
// quantities written as strings of digits into numbers, re-encoding the body (which also
// reorders keys and changes positions). The diagnostic source is what the client sent: the JSON
// after the mark, with offsets counted from the client's first byte. Paths are unchanged by the
// normalization, so the JSON source finds the client's own value at each one ("3", not 3).
func legacyBodies(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		original, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 1<<20))
		if err != nil {
			http.Error(w, "cannot read the request", http.StatusRequestEntityTooLarge)
			return
		}
		bom := 0
		if bytes.HasPrefix(original, []byte{0xEF, 0xBB, 0xBF}) {
			bom = 3
		}
		body := normalize(original[bom:])
		r.Body, r.ContentLength = io.NopCloser(bytes.NewReader(body)), int64(len(body))
		source := shifted{tsgo.JSONSource(original[bom:]), bom}
		next.ServeHTTP(w, r.WithContext(tsgo.WithDiagnosticSource(r.Context(), source)))
	})
}

// normalize rewrites {"items":[{"quantity":"3"}]} as {"items":[{"quantity":3}]}. Anything it
// does not understand is passed on unchanged, for the generated decoder to reject.
func normalize(b []byte) []byte {
	var order map[string]any
	d := json.NewDecoder(bytes.NewReader(b))
	d.UseNumber()
	if d.Decode(&order) != nil || d.More() {
		return b
	}
	items, _ := order["items"].([]any)
	changed := false
	for _, it := range items {
		item, _ := it.(map[string]any)
		if q, ok := item["quantity"].(string); ok {
			if _, err := strconv.ParseUint(q, 10, 31); err == nil {
				item["quantity"] = json.Number(q)
				changed = true
			}
		}
	}
	if !changed {
		return b
	}
	out, err := json.Marshal(order)
	if err != nil {
		return b
	}
	return out
}

// shifted is a diagnostic source whose positions are offset by the bytes removed before it.
type shifted struct {
	tsgo.DiagnosticSource
	by int
}

func (s shifted) Lookup(q tsgo.SourceRequest) tsgo.SourceValue {
	v := s.DiagnosticSource.Lookup(q)
	if v.Positioned {
		v.Offset += s.by
	}
	return v
}

func newHandler() http.Handler {
	return legacyBodies(api.NewHandler(orders{}, api.ServerOptions{CollectErrors: true, RequestErrorHandler: reportErrors}))
}

func main() {
	addr := flag.String("addr", ":3003", "listen address")
	flag.Parse()
	log.Printf("listening on %s", *addr)
	log.Fatal(http.ListenAndServe(*addr, newHandler()))
}
