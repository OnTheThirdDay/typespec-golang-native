package gen

// Generated handlers (NewHandler) against handwritten net/http handlers that do the same work
// for tools/bench/spec.tsp: route, read the parameters, read the JSON body with its required
// properties, fill in the defaults, check the constraints, call the application, write the JSON
// reply. Run by tools/bench/handlers.mjs.
//
// The handwritten handlers use encoding/json and check what a careful hand would: required
// properties, types, defaults and every declared constraint. Plain encoding/json lets through what
// the generated decoder refuses: repeated property names, bytes that are not UTF-8, and escapes
// of unpaired surrogates (it keeps the last value, or puts U+FFFD). The strict handwritten handler
// refuses these too (strictCheck), so it gives the same guarantees; the plain one is the usual
// handwritten handler. (The generated decoder also reads integers spelled 1.0 or 1e2, which
// encoding/json refuses for an int32; no request here uses them.)

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"unicode/utf8"

	"example.com/gen/tsgo"
)

// ------------------------------------------------------------------ the application

type app struct{}

func (app) Create(_ context.Context, r CreateRequestObject) (CreateResponseObject, error) {
	return Create200JSONResponse{Body: r.Body}, nil
}

func (app) Read(_ context.Context, r ReadRequestObject) (ReadResponseObject, error) {
	return Read200JSONResponse{Body: Order{ID: r.Store, Quantity: r.ID, Price: 9.5, Address: Address{Street: "1 Main St", City: "Springfield"}}}, nil
}

func (app) Tree(_ context.Context, r TreeRequestObject) (TreeResponseObject, error) {
	return Tree200JSONResponse{Body: r.Body}, nil
}

// ------------------------------------------------------------------ handwritten

type hNode struct {
	Name     *string  `json:"name"`
	Children *[]hNode `json:"children,omitempty"`
}

func validateNode(n *hNode, path string, vs *violations) {
	vs.length(path+"/name", n.Name, 1, 16)
	if n.Children != nil {
		if len(*n.Children) > 8 {
			vs.add(path+"/children", "maxItems")
		}
		for i := range *n.Children {
			validateNode(&(*n.Children)[i], path+"/children/"+strconv.Itoa(i), vs)
		}
	}
}

type hItem struct {
	SKU   *string `json:"sku"`
	Count *int32  `json:"count"`
}

type hAddress struct {
	Street *string `json:"street"`
	City   *string `json:"city"`
	Zip    *string `json:"zip,omitempty"`
}

type hOrder struct {
	ID       *string   `json:"id"`
	Quantity *int32    `json:"quantity"`
	Price    *float64  `json:"price"`
	Items    *[]hItem  `json:"items,omitempty"`
	Address  *hAddress `json:"address"`
	Note     *string   `json:"note,omitempty"`
	Priority *int32    `json:"priority,omitempty"`
}

type violation struct {
	Path    string `json:"path"`
	Keyword string `json:"keyword"`
}

type violations []violation

func (vs *violations) add(path, keyword string) { *vs = append(*vs, violation{path, keyword}) }

func (vs *violations) length(path string, s *string, min, max int) {
	if s == nil {
		vs.add(path, "required")
		return
	}
	n := utf8.RuneCountInString(*s)
	if n < min {
		vs.add(path, "minLength")
	}
	if n > max {
		vs.add(path, "maxLength")
	}
}

func (vs *violations) between(path string, x *int32, min, max int32) {
	if x == nil {
		vs.add(path, "required")
		return
	}
	if *x < min {
		vs.add(path, "minimum")
	}
	if *x > max {
		vs.add(path, "maximum")
	}
}

func validateOrder(o *hOrder, vs *violations) {
	vs.length("/body/id", o.ID, 1, 40)
	vs.between("/body/quantity", o.Quantity, 1, 1000)
	if o.Price == nil {
		vs.add("/body/price", "required")
	}
	if o.Items != nil {
		if len(*o.Items) > 200 {
			vs.add("/body/items", "maxItems")
		}
		for i := range *o.Items {
			it := &(*o.Items)[i]
			p := "/body/items/" + strconv.Itoa(i)
			vs.length(p+"/sku", it.SKU, 1, 32)
			vs.between(p+"/count", it.Count, 1, 1000)
		}
	}
	if o.Address == nil {
		vs.add("/body/address", "required")
	} else {
		vs.length("/body/address/street", o.Address.Street, 0, 64)
		vs.length("/body/address/city", o.Address.City, 0, 32)
	}
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	b, err := json.Marshal(v)
	if err != nil {
		http.Error(w, "cannot encode the response", http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	w.Write(b)
}

func refuse(w http.ResponseWriter, vs violations) {
	writeJSON(w, http.StatusBadRequest, map[string]any{"errors": vs})
}

// strictCheck refuses repeated property names, bytes that are not UTF-8 and strings that decode
// to U+FFFD (encoding/json's replacement for unpaired surrogate escapes; a literal U+FFFD is
// refused too, which the generated decoder accepts).
func strictCheck(data []byte) error {
	if !utf8.Valid(data) {
		return errors.New("not UTF-8")
	}
	type frame struct {
		keys      map[string]bool // nil in an array
		expectKey bool
	}
	var stack []*frame
	dec := json.NewDecoder(bytes.NewReader(data))
	for {
		tok, err := dec.Token()
		if err == io.EOF {
			return nil
		}
		if err != nil {
			return err
		}
		var top *frame
		if len(stack) > 0 {
			top = stack[len(stack)-1]
		}
		switch v := tok.(type) {
		case json.Delim:
			switch v {
			case '{':
				stack = append(stack, &frame{keys: map[string]bool{}, expectKey: true})
			case '[':
				stack = append(stack, &frame{})
			default:
				stack = stack[:len(stack)-1]
				if len(stack) > 0 && stack[len(stack)-1].keys != nil {
					stack[len(stack)-1].expectKey = true
				}
			}
			continue
		case string:
			if strings.ContainsRune(v, utf8.RuneError) {
				return errors.New("invalid Unicode")
			}
			if top != nil && top.keys != nil && top.expectKey {
				if top.keys[v] {
					return errors.New("repeated property " + v)
				}
				top.keys[v] = true
				top.expectKey = false
				continue
			}
		}
		if top != nil && top.keys != nil {
			top.expectKey = true
		}
	}
}

func handwritten(strict bool) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("POST /stores/{store}/orders", func(w http.ResponseWriter, r *http.Request) {
		var vs violations
		store := r.PathValue("store")
		limit := int32(10)
		if s, ok := r.URL.Query()["limit"]; ok {
			x, err := strconv.ParseInt(s[0], 10, 32)
			if err != nil || len(s) > 1 {
				refuse(w, violations{{"/query/limit", "type"}})
				return
			}
			limit = int32(x)
		}
		if limit > 100 {
			vs.add("/query/limit", "maximum")
		}
		var trace *string
		if t := r.Header.Values("trace"); len(t) == 1 {
			trace = &t[0]
		} else if len(t) > 1 {
			refuse(w, violations{{"/header/trace", "type"}})
			return
		}
		if ct := r.Header.Get("Content-Type"); ct != "application/json" && !strings.HasPrefix(ct, "application/json;") {
			http.Error(w, "unsupported media type", http.StatusUnsupportedMediaType)
			return
		}
		data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 1<<20))
		if err != nil {
			refuse(w, violations{{"/body", "read"}})
			return
		}
		if strict {
			if err := strictCheck(data); err != nil {
				refuse(w, violations{{"/body", "type"}})
				return
			}
		}
		var o hOrder
		if err := json.Unmarshal(data, &o); err != nil {
			refuse(w, violations{{"/body", "type"}})
			return
		}
		if o.Priority == nil {
			p := int32(3)
			o.Priority = &p
		}
		validateOrder(&o, &vs)
		if len(vs) > 0 {
			refuse(w, vs)
			return
		}
		_, _ = store, trace
		writeJSON(w, http.StatusOK, o)
	})
	mux.HandleFunc("POST /tree", func(w http.ResponseWriter, r *http.Request) {
		if ct := r.Header.Get("Content-Type"); ct != "application/json" && !strings.HasPrefix(ct, "application/json;") {
			http.Error(w, "unsupported media type", http.StatusUnsupportedMediaType)
			return
		}
		data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 1<<20))
		if err != nil {
			refuse(w, violations{{"/body", "read"}})
			return
		}
		if strict {
			if err := strictCheck(data); err != nil {
				refuse(w, violations{{"/body", "type"}})
				return
			}
		}
		var n hNode
		if err := json.Unmarshal(data, &n); err != nil {
			refuse(w, violations{{"/body", "type"}})
			return
		}
		var vs violations
		validateNode(&n, "/body", &vs)
		if len(vs) > 0 {
			refuse(w, vs)
			return
		}
		writeJSON(w, http.StatusOK, n)
	})
	mux.HandleFunc("GET /stores/{store}/orders/{id}", func(w http.ResponseWriter, r *http.Request) {
		store := r.PathValue("store")
		id, err := strconv.ParseInt(r.PathValue("id"), 10, 32)
		if err != nil {
			refuse(w, violations{{"/path/id", "type"}})
			return
		}
		verbose := false
		if s, ok := r.URL.Query()["verbose"]; ok {
			if verbose, err = strconv.ParseBool(s[0]); err != nil || len(s) > 1 || (s[0] != "true" && s[0] != "false") {
				refuse(w, violations{{"/query/verbose", "type"}})
				return
			}
		}
		_ = verbose
		street, city, price, quantity := "1 Main St", "Springfield", 9.5, int32(id)
		writeJSON(w, http.StatusOK, hOrder{ID: &store, Quantity: &quantity, Price: &price, Address: &hAddress{Street: &street, City: &city}})
	})
	return mux
}

// ------------------------------------------------------------------ requests

func orderJSON(items int) []byte {
	var b strings.Builder
	b.WriteString(`{"id":"order-1234","quantity":3,"price":19.99,"address":{"street":"1 Main St","city":"Springfield","zip":"12345"},"note":"leave at the door"`)
	if items > 0 {
		b.WriteString(`,"items":[`)
		for i := 0; i < items; i++ {
			if i > 0 {
				b.WriteByte(',')
			}
			fmt.Fprintf(&b, `{"sku":"SKU-%05d","count":%d}`, i, i%9+1)
		}
		b.WriteByte(']')
	}
	b.WriteByte('}')
	return []byte(b.String())
}

// treeJSON is a chain of nodes depth deep, each with two leaves beside the next node.
func treeJSON(depth int) []byte {
	var b strings.Builder
	for i := 0; i < depth; i++ {
		fmt.Fprintf(&b, `{"name":"node-%d","children":[{"name":"leaf-a"},{"name":"leaf-b"}`, i)
		if i < depth-1 {
			b.WriteByte(',')
		}
	}
	for i := 0; i < depth; i++ {
		b.WriteString("]}")
	}
	return []byte(b.String())
}

var (
	small   = orderJSON(0)
	large   = orderJSON(200)
	invalid = []byte(`{"id":"","quantity":0,"price":1,"address":{"street":"s","city":"c"},"items":[{"sku":"","count":0}]}`)
)

// recorder is a ResponseWriter that keeps only the status and the size, so that the
// benchmarks measure the handlers and not httptest.ResponseRecorder.
type recorder struct {
	h      http.Header
	status int
	n      int
}

func (r *recorder) Header() http.Header         { return r.h }
func (r *recorder) WriteHeader(status int)      { r.status = status }
func (r *recorder) Write(b []byte) (int, error) { r.n += len(b); return len(b), nil }
func (r *recorder) reset()                      { clear(r.h); r.status, r.n = 200, 0 }

func generated() http.Handler { return NewHandler(app{}, ServerOptions{}) }

func request(method, target string, body []byte) *http.Request {
	r := httptest.NewRequest(method, target, bytes.NewReader(body))
	if body != nil {
		r.Header.Set("Content-Type", "application/json")
	}
	r.Header.Set("trace", "abc")
	return r
}

// ------------------------------------------------------------------ the same answers

// Both handlers answer the same requests with the same status, and the replies to valid requests
// decode to the same order.
func TestSameAnswers(t *testing.T) {
	cases := []struct {
		method, target string
		body           []byte
	}{
		{"POST", "/stores/s1/orders", small},
		{"POST", "/stores/s1/orders?limit=50", large},
		{"POST", "/stores/s1/orders?limit=500", small},
		{"POST", "/stores/s1/orders", invalid},
		{"POST", "/stores/s1/orders", []byte(`{"id":"x"}`)},
		{"POST", "/stores/s1/orders", []byte(`{`)},
		{"POST", "/stores/s1/orders?limit=x", small},
		{"POST", "/tree", treeJSON(5)},
		{"POST", "/tree", []byte(`{"name":"a","children":[{"name":""}]}`)},
		{"GET", "/stores/s1/orders/42", nil},
		{"GET", "/stores/s1/orders/42?verbose=true", nil},
		{"GET", "/stores/s1/orders/x", nil},
		{"POST", "/stores/s1/orders", []byte(`{"id":"a","id":"b","quantity":1,"price":1,"address":{"street":"s","city":"c"}}`)},
		{"POST", "/stores/s1/orders", []byte(`{"id":"a","quantity":1,"price":1,"address":{"street":"s","city":"c","city":"d"}}`)},
		{"POST", "/stores/s1/orders", []byte("{\"id\":\"\xff\",\"quantity\":1,\"price\":1,\"address\":{\"street\":\"s\",\"city\":\"c\"}}")},
		{"POST", "/stores/s1/orders", []byte(`{"id":"\ud800","quantity":1,"price":1,"address":{"street":"s","city":"c"}}`)},
	}
	g, h := generated(), handwritten(true)
	for _, c := range cases {
		gr, hr := httptest.NewRecorder(), httptest.NewRecorder()
		g.ServeHTTP(gr, request(c.method, c.target, c.body))
		h.ServeHTTP(hr, request(c.method, c.target, c.body))
		if gr.Code != hr.Code {
			t.Errorf("%s %s %.40s: generated %d, handwritten %d (%s)", c.method, c.target, c.body, gr.Code, hr.Code, gr.Body)
			continue
		}
		if gr.Code == 200 {
			var a, b any
			json.Unmarshal(gr.Body.Bytes(), &a)
			json.Unmarshal(hr.Body.Bytes(), &b)
			if fmt.Sprint(a) != fmt.Sprint(b) {
				t.Errorf("%s %s: generated %s, handwritten %s", c.method, c.target, gr.Body, hr.Body)
			}
		}
	}
}

// ------------------------------------------------------------------ benchmarks

func serve(b *testing.B, h http.Handler, method, target string, body []byte, want int) {
	w := &recorder{h: http.Header{}}
	b.ReportAllocs()
	b.SetBytes(int64(len(body)))
	for b.Loop() {
		w.reset()
		h.ServeHTTP(w, request(method, target, body))
		if w.status != want {
			b.Fatalf("status %d", w.status)
		}
	}
}

func both(b *testing.B, method, target string, body []byte, want int) {
	b.Run("generated", func(b *testing.B) { serve(b, generated(), method, target, body, want) })
	b.Run("handwritten", func(b *testing.B) { serve(b, handwritten(false), method, target, body, want) })
	b.Run("handwritten-strict", func(b *testing.B) { serve(b, handwritten(true), method, target, body, want) })
}

func BenchmarkCreateSmall(b *testing.B) { both(b, "POST", "/stores/s1/orders?limit=50", small, 200) }
func BenchmarkCreateLarge(b *testing.B) { both(b, "POST", "/stores/s1/orders?limit=50", large, 200) }
func BenchmarkCreateInvalid(b *testing.B) {
	both(b, "POST", "/stores/s1/orders", invalid, 400)
}
// Bodies of 0 to 200 items: how the cost grows with the size.
func BenchmarkCreateItems(b *testing.B) {
	for _, n := range []int{0, 10, 50, 200} {
		b.Run(fmt.Sprintf("items=%d", n), func(b *testing.B) { both(b, "POST", "/stores/s1/orders", orderJSON(n), 200) })
	}
}

// Nested values 2 to 32 deep: how the cost grows with the depth.
func BenchmarkTree(b *testing.B) {
	for _, d := range []int{2, 8, 32} {
		b.Run(fmt.Sprintf("depth=%d", d), func(b *testing.B) { both(b, "POST", "/tree", treeJSON(d), 200) })
	}
}

func BenchmarkRead(b *testing.B) { both(b, "GET", "/stores/s1/orders/42?verbose=true", nil, 200) }

// Requests served at once on every CPU: throughput (ns/op is the wall time per request).
func BenchmarkCreateLargeParallel(b *testing.B) {
	for _, c := range []struct {
		name string
		h    http.Handler
	}{{"generated", generated()}, {"handwritten", handwritten(false)}, {"handwritten-strict", handwritten(true)}} {
		b.Run(c.name, func(b *testing.B) {
			b.ReportAllocs()
			b.SetBytes(int64(len(large)))
			b.RunParallel(func(pb *testing.PB) {
				w := &recorder{h: http.Header{}}
				for pb.Next() {
					w.reset()
					c.h.ServeHTTP(w, request("POST", "/stores/s1/orders", large))
				}
			})
		})
	}
}

// The checks alone, on an order with 200 items that has already been read and defaulted.
func BenchmarkValidateLarge(b *testing.B) {
	b.Run("generated", func(b *testing.B) {
		o, err := tsgo.JSONCodec[Order]().Decode(large)
		if err != nil {
			b.Fatal(err)
		}
		o.ApplyDefaults()
		b.ReportAllocs()
		for b.Loop() {
			if err := o.Validate(); err != nil {
				b.Fatal(err)
			}
		}
	})
	b.Run("handwritten", func(b *testing.B) {
		var o hOrder
		if err := json.Unmarshal(large, &o); err != nil {
			b.Fatal(err)
		}
		b.ReportAllocs()
		for b.Loop() {
			var vs violations
			validateOrder(&o, &vs)
			if len(vs) > 0 {
				b.Fatal(vs)
			}
		}
	})
}

// Reading the body alone: the decoder the generated handler uses against encoding/json, and
// against encoding/json with strictCheck.
func BenchmarkDecodeLarge(b *testing.B) {
	b.Run("generated", func(b *testing.B) {
		b.ReportAllocs()
		b.SetBytes(int64(len(large)))
		for b.Loop() {
			if _, err := tsgo.JSONCodec[Order]().Decode(large); err != nil {
				b.Fatal(err)
			}
		}
	})
	b.Run("handwritten", func(b *testing.B) {
		b.ReportAllocs()
		b.SetBytes(int64(len(large)))
		for b.Loop() {
			var o hOrder
			if err := json.Unmarshal(large, &o); err != nil {
				b.Fatal(err)
			}
		}
	})
	b.Run("handwritten-strict", func(b *testing.B) {
		b.ReportAllocs()
		b.SetBytes(int64(len(large)))
		for b.Loop() {
			if err := strictCheck(large); err != nil {
				b.Fatal(err)
			}
			var o hOrder
			if err := json.Unmarshal(large, &o); err != nil {
				b.Fatal(err)
			}
		}
	})
}
