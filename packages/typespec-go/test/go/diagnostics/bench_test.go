package gen

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// Benchmarks of requests through the generated handler (go test -bench . -benchmem). They use
// only APIs that exist without the diagnostics option, so tools/diagnostics-bench.mjs runs them
// against packages generated with and without it, and with earlier releases.

type benchServer struct{}

func (benchServer) CreateOrder(context.Context, CreateOrderRequestObject) (CreateOrderResponseObject, error) {
	return CreateOrder204Response{}, nil
}
func (benchServer) CreateProfile(context.Context, CreateProfileRequestObject) (CreateProfileResponseObject, error) {
	return CreateProfile204Response{}, nil
}
func (benchServer) Batch(context.Context, BatchRequestObject) (BatchResponseObject, error) {
	return Batch204Response{}, nil
}
func (benchServer) Library(context.Context, LibraryRequestObject) (LibraryResponseObject, error) {
	return Library204Response{}, nil
}
func (benchServer) Search(context.Context, SearchRequestObject) (SearchResponseObject, error) {
	return Search204Response{}, nil
}
func (benchServer) PutShelf(context.Context, PutShelfRequestObject) (PutShelfResponseObject, error) {
	return PutShelf204Response{}, nil
}

const (
	benchValid   = `{"items":[{"kind":"book","quantity":5,"format":"paper"},{"kind":"gift","message":"hi"}],"priority":3}`
	benchInvalid = `{"items":[{"kind":"book","quantity":500,"colour":"red"},{"kind":"toy"}],"priority":"high"}`
)

// benchOrders repeats an item n times.
func benchOrders(item string, n int) string {
	return `{"items":[` + strings.TrimSuffix(strings.Repeat(item+",", n), ",") + `]}`
}

func benchServe(b *testing.B, opts ServerOptions, body string, want int) {
	h := NewHandler(benchServer{}, opts)
	b.ReportAllocs()
	b.SetBytes(int64(len(body)))
	for b.Loop() {
		req := httptest.NewRequest("POST", "/orders", strings.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code != want {
			b.Fatalf("status %d: %s", rec.Code, rec.Body)
		}
	}
}

func BenchmarkSuccess(b *testing.B) {
	benchServe(b, ServerOptions{CollectErrors: true}, benchValid, 204)
}

func BenchmarkSuccessLarge(b *testing.B) {
	benchServe(b, ServerOptions{CollectErrors: true}, benchOrders(`{"kind":"book","quantity":5,"format":"paper"}`, 500), 204)
}

func BenchmarkRejected(b *testing.B) {
	benchServe(b, ServerOptions{CollectErrors: true}, benchInvalid, 400)
}

func BenchmarkRejectedFailFast(b *testing.B) {
	benchServe(b, ServerOptions{}, benchInvalid, 400)
}

func BenchmarkRejectedLarge(b *testing.B) {
	benchServe(b, ServerOptions{CollectErrors: true}, benchOrders(`{"kind":"book","quantity":500}`, 500), 400)
}

func BenchmarkRejectedDetails(b *testing.B) {
	benchServe(b, ServerOptions{CollectErrors: true, ErrorDetails: true}, benchInvalid, 400)
}

var _ http.Handler = NewHandler(benchServer{}, ServerOptions{})
