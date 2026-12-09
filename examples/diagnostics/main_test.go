package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
)

// send posts a body through the service and returns the status and the "text" lines of the
// problem document.
func send(t *testing.T, body string) (int, []string) {
	t.Helper()
	req := httptest.NewRequest("POST", "/orders", strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	newHandler().ServeHTTP(rec, req)
	if rec.Code == http.StatusCreated {
		return rec.Code, nil
	}
	var doc struct {
		Status      int `json:"status"`
		Diagnostics []struct {
			Text string `json:"text"`
		} `json:"diagnostics"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &doc); err != nil || doc.Status != rec.Code {
		t.Fatalf("%d %s: %v", rec.Code, rec.Body, err)
	}
	var lines []string
	for _, d := range doc.Diagnostics {
		lines = append(lines, d.Text)
	}
	return rec.Code, lines
}

func expect(t *testing.T, body string, want ...string) {
	t.Helper()
	code, got := send(t, body)
	if code != http.StatusBadRequest || !slices.Equal(got, want) {
		t.Fatalf("status %d\ngot\n%s\nwant\n%s", code, strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

func TestProblemsInSourceOrder(t *testing.T) {
	expect(t, `{"items":[{"type":"book","version":2,"isbn":"x","quantity":500,"colour":"red"},{"type":"toy"}],"priority":"high"}`,
		`items[0].quantity (book v2): must be at most 100, got 500`,
		`items[0].colour (book v2): is not a field of book v2 (fields: type, version, isbn, quantity, format), got "colour"`,
		`items[1].type: must be "book" or "gift", got "toy"`,
		`priority: must be an integer or null, got "high"`,
	)
}

func TestRetiredVersionHint(t *testing.T) {
	// Everything at or below items[0] (a version 1 book) is replaced by one hint; items[1] and
	// the rest are reported as generated.
	expect(t, `{"items":[{"type":"book","version":1,"isbn":5,"quantity":0,"colour":"red"},{"type":"book","version":2,"isbn":"x","quantity":0},{"type":"gift","message":"hi","wrap":true}],"priority":"high"}`,
		`items[0].version (book v1): is retired; send version 2, got 1`,
		`items[1].quantity (book v2): must be at least 1, got 0`,
		`items[2].wrap (gift): is not a field of gift (fields: type, message), got "wrap"`,
		`priority: must be an integer or null, got "high"`,
	)
	// A valid version 1 order is still accepted: the hint only changes how rejections read.
	if code, _ := send(t, `{"items":[{"type":"book","version":1,"isbn":"x","quantity":1}]}`); code != http.StatusCreated {
		t.Fatalf("status %d", code)
	}
}

func TestLegacyBodies(t *testing.T) {
	// Quantities as strings are accepted...
	if code, _ := send(t, bom+`{"items":[{"type":"book","version":2,"isbn":"x","quantity":"3"}]}`); code != http.StatusCreated {
		t.Fatalf("status %d", code)
	}
	// ...and reported as the client wrote them, although the decoder received numbers in a
	// re-encoded body.
	expect(t, bom+`{"priority":"soon", "items":[{"type":"book","version":2,"isbn":"x","quantity":"0"}]}`,
		`priority: must be an integer or null, got "soon"`,
		`items[0].quantity (book v2): must be at least 1, got "0"`,
	)
}

func TestPositions(t *testing.T) {
	// Offsets count the client's bytes, the byte order mark included.
	body := bom + `{"items":[],"priority":"x"}`
	req := httptest.NewRequest("POST", "/orders", strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	newHandler().ServeHTTP(rec, req)
	var doc struct {
		Diagnostics []struct {
			Text  string `json:"text"`
			Value struct {
				Offset int `json:"offset"`
			} `json:"value"`
		} `json:"diagnostics"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &doc); err != nil || len(doc.Diagnostics) != 2 {
		t.Fatalf("%s", rec.Body)
	}
	if d := doc.Diagnostics[1]; d.Text != `priority: must be an integer or null, got "x"` || d.Value.Offset != strings.Index(body, `"x"`) {
		t.Fatalf("%+v", d)
	}
}

// bom is the byte order mark legacy clients send.
var bom = string(rune(0xFEFF))
