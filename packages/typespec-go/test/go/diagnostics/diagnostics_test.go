package gen

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"example.com/gen/tsgo"
)

type server struct{ called bool }

func (s *server) CreateOrder(context.Context, CreateOrderRequestObject) (CreateOrderResponseObject, error) {
	s.called = true
	return CreateOrder204Response{}, nil
}

func (s *server) CreateProfile(context.Context, CreateProfileRequestObject) (CreateProfileResponseObject, error) {
	s.called = true
	return CreateProfile204Response{}, nil
}

func (s *server) Batch(context.Context, BatchRequestObject) (BatchResponseObject, error) {
	s.called = true
	return Batch204Response{}, nil
}

func (s *server) Library(context.Context, LibraryRequestObject) (LibraryResponseObject, error) {
	s.called = true
	return Library204Response{}, nil
}

func (s *server) Search(context.Context, SearchRequestObject) (SearchResponseObject, error) {
	s.called = true
	return Search204Response{}, nil
}

func (s *server) PutShelf(context.Context, PutShelfRequestObject) (PutShelfResponseObject, error) {
	s.called = true
	return PutShelf204Response{}, nil
}

var exposed = tsgo.DiagnosticOptions{ExposeValues: true}

// request builds a request; a body is sent as JSON.
func request(method, target, body string) *http.Request {
	req := httptest.NewRequest(method, target, strings.NewReader(body))
	if body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	return req
}

// serve handles a request with collected errors; with a nil wrap the generated handler serves
// it directly. It returns the status and the report of the request error (nil without one).
func serve(t *testing.T, s StrictServerInterface, wrap func(http.Handler) http.Handler, req *http.Request, opts tsgo.DiagnosticOptions) (int, *tsgo.Report) {
	t.Helper()
	var rep *tsgo.Report
	var h http.Handler = NewHandler(s, ServerOptions{CollectErrors: true, RequestErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) {
		rep = tsgo.DiagnoseRequest(r, err, opts)
		tsgo.DefaultRequestErrorHandler(w, r, err)
	}})
	if wrap != nil {
		h = wrap(h)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec.Code, rep
}

// post sends a JSON body; it returns the status and the report of the request error.
func post(t *testing.T, s StrictServerInterface, target, body string, opts tsgo.DiagnosticOptions) (int, *tsgo.Report) {
	t.Helper()
	return serve(t, s, nil, request("POST", target, body), opts)
}

// check posts a body that must be rejected with 400 without calling the handler, and compares
// the formatted problems.
func check(t *testing.T, target, body string, want ...string) *tsgo.Report {
	t.Helper()
	s := &server{}
	code, rep := post(t, s, target, body, exposed)
	if code != 400 || s.called || rep == nil {
		t.Fatalf("status %d, handler called %v", code, s.called)
	}
	expectLines(t, lines(rep, exposed), want...)
	return rep
}

func lines(rep *tsgo.Report, opts tsgo.DiagnosticOptions) []string {
	var out []string
	for _, d := range rep.Problems() {
		out = append(out, d.Format(opts))
	}
	return out
}

func expectLines(t *testing.T, got []string, want ...string) {
	t.Helper()
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Fatalf("got\n%s\nwant\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

func TestAcceptance(t *testing.T) {
	s := &server{}
	code, rep := post(t, s, "/orders", `{"items":[{"kind":"book","quantity":500,"colour":"red"},{"kind":"toy"}],"priority":"high"}`, exposed)
	if code != 400 || s.called {
		t.Fatalf("status %d, handler called %v", code, s.called)
	}
	expectLines(t, lines(rep, exposed),
		`items[0].quantity (book): must be at most 100, got 500`,
		`items[0].colour (book): is not a field of book (fields: kind, quantity, format), got "colour"`,
		`items[1].kind: must be "book" or "gift", got "toy"`,
		`priority: must be an integer or null, got "high"`,
	)
}
