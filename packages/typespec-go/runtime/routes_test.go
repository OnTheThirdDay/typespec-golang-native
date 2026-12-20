package tsgo

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// MatchesRoute agrees with http.ServeMux on every pattern and path of up to three segments (four
// for paths), percent-encoded segments included.
func TestMatchesRouteAgreesWithServeMux(t *testing.T) {
	sequences := func(inner, lasts []string, n int) (out []string) {
		prefixes := []string{""}
		for range n {
			var next []string
			for _, p := range prefixes {
				for _, l := range lasts {
					out = append(out, p+"/"+l)
				}
				for _, i := range inner {
					next = append(next, p+"/"+i)
				}
			}
			prefixes = next
		}
		return out
	}
	number := func(p string) string { // distinct wildcard names
		for _, name := range []string{"x", "y", "z"} {
			p = strings.Replace(p, "{}", "{"+name+"}", 1)
		}
		return p
	}
	paths := sequences([]string{"a", "%61", "c%2Fd"}, []string{"a", "%61", "c%2Fd", "b", ""}, 4)
	for _, pattern := range sequences([]string{"a", "{}"}, []string{"a", "%61", "c%2fd", "{}", "{rest...}", "{$}"}, 3) {
		pattern = number(pattern)
		mux := http.NewServeMux()
		matched := false
		mux.HandleFunc(pattern, func(http.ResponseWriter, *http.Request) { matched = true })
		for _, path := range paths {
			matched = false
			r := httptest.NewRequest("GET", path, nil)
			mux.ServeHTTP(httptest.NewRecorder(), r)
			if got := MatchesRoute(r.URL.EscapedPath(), pattern); got != matched {
				t.Errorf("MatchesRoute(%q, %q) = %v, ServeMux matches: %v", path, pattern, got, matched)
			}
		}
	}
	if MatchesRoute("*", "/{x}") || MatchesRoute("", "/{$}") {
		t.Error("a path without a leading slash matches")
	}
}
