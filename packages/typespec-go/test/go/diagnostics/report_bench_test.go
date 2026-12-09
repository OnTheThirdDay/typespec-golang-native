package gen

import (
	"net/http"
	"testing"

	"example.com/gen/tsgo"
)

// Benchmarks of building and rendering diagnostics in the request error handler.

func benchReport(opts tsgo.DiagnosticOptions) func(http.ResponseWriter, *http.Request, error) {
	return func(w http.ResponseWriter, r *http.Request, err error) {
		for _, d := range tsgo.DiagnoseRequest(r, err, opts).Problems() {
			_ = d.Format(opts)
		}
		tsgo.DefaultRequestErrorHandler(w, r, err)
	}
}

func BenchmarkRejectedReport(b *testing.B) {
	benchServe(b, ServerOptions{CollectErrors: true, RequestErrorHandler: benchReport(exposed)}, benchInvalid, 400)
}

func BenchmarkRejectedReportLarge(b *testing.B) {
	benchServe(b, ServerOptions{CollectErrors: true, RequestErrorHandler: benchReport(exposed)}, benchOrders(`{"kind":"book","quantity":500}`, 500), 400)
}

func BenchmarkRejectedDiagnosticHandler(b *testing.B) {
	benchServe(b, ServerOptions{CollectErrors: true, RequestErrorHandler: tsgo.DiagnosticRequestErrorHandler(exposed)}, benchInvalid, 400)
}
