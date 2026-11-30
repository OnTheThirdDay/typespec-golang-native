// Command pokeapi serves the language operations of the PokéAPI contract (main.tsp) from a fixed
// table. The contract has 102 operations; the others are not implemented here and respond 501
// Not Implemented.
//
//	tsp compile .            # generates ./api
//	go run . -addr :3003
//	curl http://127.0.0.1:3003/api/v2/language/9/
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log"
	"net/http"
	"runtime"
	"strings"

	"example.com/pokeapi/api"
	"example.com/pokeapi/api/tsgo"
)

// languages implements the language operations. The embedded interface is nil: calling another
// operation panics, which handler turns into 501 Not Implemented.
type languages struct {
	api.StrictServerInterface
	table []api.LanguageDetail
}

func newLanguages() *languages {
	return &languages{table: []api.LanguageDetail{
		language(9, "en", "us", "English"),
		language(5, "fr", "fr", "Français"),
		language(1, "ja-Hrkt", "jp", "日本語"),
	}}
}

func language(id int64, name, country, display string) api.LanguageDetail {
	return api.LanguageDetail{
		ID:       tsgo.NewInteger(id),
		Name:     name,
		Official: tsgo.Ptr(true),
		Iso639:   strings.SplitN(name, "-", 2)[0],
		Iso3166:  country,
		Names:    []api.LanguageName{{Name: display, Language: summary(id, name)}},
	}
}

func summary(id int64, name string) api.LanguageSummary {
	return api.LanguageSummary{Name: name, URL: fmt.Sprintf("https://pokeapi.co/api/v2/language/%d/", id)}
}

func (l *languages) LanguageList(_ context.Context, r api.LanguageListRequestObject) (api.LanguageListResponseObject, error) {
	offset, limit := int64(0), int64(20)
	if r.Offset != nil {
		offset = r.Offset.Big().Int64()
	}
	if r.Limit != nil {
		limit = r.Limit.Big().Int64()
	}
	if offset < 0 || limit < 0 {
		return nil, errBadPage
	}
	var matching []api.LanguageSummary
	for _, d := range l.table {
		if r.Q == nil || strings.Contains(d.Name, *r.Q) {
			matching = append(matching, summary(d.ID.Big().Int64(), d.Name))
		}
	}
	page := []api.LanguageSummary{}
	if offset < int64(len(matching)) {
		page = matching[offset:min(int64(len(matching)), offset+limit)]
	}
	next := tsgo.Null[string]()
	if offset+limit < int64(len(matching)) {
		next = tsgo.Value(fmt.Sprintf("https://pokeapi.co/api/v2/language/?offset=%d&limit=%d", offset+limit, limit))
	}
	return api.LanguageList200JSONResponse{Body: api.PaginatedLanguageSummaryList{
		Count:    tsgo.NewInteger(int64(len(matching))),
		Next:     &next,
		Previous: tsgo.Ptr(tsgo.Null[string]()),
		Results:  page,
	}}, nil
}

// LanguageRetrieve accepts an identifier or a name, as the contract's "id" parameter documents.
func (l *languages) LanguageRetrieve(_ context.Context, r api.LanguageRetrieveRequestObject) (api.LanguageRetrieveResponseObject, error) {
	for _, d := range l.table {
		if d.Name == r.ID || d.ID.String() == r.ID {
			return api.LanguageRetrieve200JSONResponse{Body: d}, nil
		}
	}
	return nil, errNotFound
}

// The contract declares only 200 responses; these handler errors are mapped by responseError.
var (
	errNotFound = errors.New("no such language")
	errBadPage  = errors.New("offset and limit must not be negative")
)

func responseError(w http.ResponseWriter, r *http.Request, err error) {
	switch {
	case errors.Is(err, errNotFound):
		http.Error(w, err.Error(), http.StatusNotFound)
	case errors.Is(err, errBadPage):
		http.Error(w, err.Error(), http.StatusBadRequest)
	default:
		tsgo.DefaultResponseErrorHandler(w, r, err)
	}
}

// handler serves the API; responses are validated against the contract (ValidateResponses).
func handler(l *languages) http.Handler {
	h := api.NewHandler(l, api.ServerOptions{ValidateResponses: true, ResponseErrorHandler: responseError})
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		defer func() {
			if p := recover(); p != nil {
				// A call through the nil embedded interface: an operation this example lacks.
				if err, ok := p.(runtime.Error); ok && strings.Contains(err.Error(), "nil pointer") {
					http.Error(w, "not implemented by this example", http.StatusNotImplemented)
					return
				}
				panic(p)
			}
		}()
		h.ServeHTTP(w, r)
	})
}

func main() {
	addr := flag.String("addr", "127.0.0.1:3003", "listen address")
	flag.Parse()
	log.Printf("PokéAPI languages on http://%s/api/v2/language/", *addr)
	log.Fatal(http.ListenAndServe(*addr, handler(newLanguages())))
}
