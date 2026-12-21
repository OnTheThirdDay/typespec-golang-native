package tsgo

import (
	"bytes"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
)

// The safety of streams, checked on the Go code against a reference written from what the
// functions promise. The seeds run with every go test; go test -fuzz=FuzzRequestJSONL (and
// FuzzWriteStream) searches further.

// What the application must see of a JSON Lines body: the items of its lines in order, blank
// lines skipped, up to the first line that does not decode or fails prepare, which is reported
// once, with its 1-based line number, and ends the items.
type jsonlEvent struct {
	item int64
	line int // 0: an item; else the line of the failure
}

func jsonlReference(body []byte, prepare func(*int64) error) []jsonlEvent {
	var out []jsonlEvent
	for i, raw := range strings.Split(string(body), "\n") {
		raw = strings.Trim(raw, " \t\r\n")
		if raw == "" {
			continue
		}
		v, err := IntCodec[int64]().Decode([]byte(raw))
		if err == nil {
			err = prepare(&v)
		}
		if err != nil {
			return append(out, jsonlEvent{line: i + 1})
		}
		out = append(out, jsonlEvent{item: v})
	}
	return out
}

func nonNegative(v *int64) error {
	if *v < 0 {
		return errors.New("negative")
	}
	return nil
}

func FuzzRequestJSONL(f *testing.F) {
	for _, s := range []string{"1\n2\n3", "1\n\n2\n", "1\nx\n3", "-1\n2", "", "\n\n", "1\r\n2\r\n", " 4 \n\t5", "1\n2\n-3\n4", "7"} {
		for _, stop := range []uint8{0, 1, 2, 9} {
			f.Add([]byte(s), stop)
		}
	}
	f.Fuzz(func(t *testing.T, body []byte, stop uint8) {
		want := jsonlReference(body, nonNegative)
		var firstFailure *jsonlEvent
		for i := range want {
			if want[i].line != 0 {
				firstFailure = &want[i]
			}
		}

		// Read to the end: exactly the reference events, and nothing after a failure.
		seq, finish := RequestJSONL(bytes.NewReader(body), IntCodec[int64](), nonNegative)
		var got []jsonlEvent
		for v, err := range seq {
			if err != nil {
				var line int
				if _, scan := fmt.Sscanf(lineOf(err), "line %d", &line); scan != nil {
					t.Fatalf("%q: failure without a line number: %v", body, err)
				}
				got = append(got, jsonlEvent{line: line})
				continue
			}
			got = append(got, jsonlEvent{item: v})
		}
		if fmt.Sprint(got) != fmt.Sprint(want) {
			t.Fatalf("%q: read %v, want %v", body, got, want)
		}
		if err := finish(); (err != nil) != (firstFailure != nil) {
			t.Fatalf("%q: finish after reading everything: %v", body, err)
		}

		// Stop after some events: finish reads the rest and reports the first failure of the body.
		seq, finish = RequestJSONL(bytes.NewReader(body), IntCodec[int64](), nonNegative)
		n := 0
		for _, err := range seq {
			if err != nil || n >= int(stop) {
				break
			}
			n++
		}
		err := finish()
		if (err != nil) != (firstFailure != nil) {
			t.Fatalf("%q: finish after %d items: %v, want a failure %v", body, n, err, firstFailure != nil)
		}
		if err != nil && !strings.Contains(err.Error(), "line "+strconv.Itoa(firstFailure.line)+":") {
			t.Fatalf("%q: finish reported %v, want line %d", body, err, firstFailure.line)
		}
	})
}

func lineOf(err error) string {
	s := err.Error()
	if i := strings.Index(s, "line "); i >= 0 {
		return s[i:]
	}
	return s
}

// A ResponseWriter that records the calls and fails the write numbered failWrite (1-based).
type recordingWriter struct {
	header      http.Header
	statuses    []int
	frames      [][]byte
	failWrite   int
	writes      int
	afterStatus bool // every write came after the status
}

func (w *recordingWriter) Header() http.Header    { return w.header }
func (w *recordingWriter) WriteHeader(status int) { w.statuses = append(w.statuses, status) }
func (w *recordingWriter) Write(b []byte) (int, error) {
	w.writes++
	w.afterStatus = w.afterStatus && len(w.statuses) > 0
	if w.writes == w.failWrite {
		return 0, errors.New("connection reset")
	}
	w.frames = append(w.frames, append([]byte(nil), b...))
	return len(b), nil
}

func FuzzWriteStream(f *testing.F) {
	for _, n := range []uint8{0, 1, 3} {
		for _, failEncode := range []int8{-1, 0, 1, 2} {
			for _, failWrite := range []int8{0, 1, 2} {
				f.Add(n, failEncode, failWrite, false)
				f.Add(n, failEncode, failWrite, true)
			}
		}
	}
	f.Fuzz(func(t *testing.T, n uint8, failEncode, failWrite int8, eager bool) {
		n %= 8
		items := func(yield func(int) bool) {
			for i := range int(n) {
				if !yield(i) {
					return
				}
			}
		}
		encode := func(i int) ([]byte, error) {
			if i == int(failEncode) {
				return nil, errors.New("invalid item")
			}
			return []byte(strconv.Itoa(i) + "\n"), nil
		}
		w := &recordingWriter{header: http.Header{}, failWrite: int(failWrite), afterStatus: true}
		r := httptest.NewRequest(http.MethodGet, "/", nil)
		err := writeStream(w, r, 201, "application/jsonl", items, encode, eager)

		// The reference: the items before the first that fails to encode are written in order;
		// a failing write ends the stream.
		var want []string
		var wantErr bool
		for i := range int(n) {
			if i == int(failEncode) {
				wantErr = true
				break
			}
			if len(want)+1 == int(failWrite) {
				wantErr = true
				break
			}
			want = append(want, strconv.Itoa(i)+"\n")
		}
		var got []string
		for _, fr := range w.frames {
			got = append(got, string(fr))
		}
		if fmt.Sprint(got) != fmt.Sprint(want) {
			t.Fatalf("n=%d failEncode=%d failWrite=%d eager=%v: wrote %q, want %q", n, failEncode, failWrite, eager, got, want)
		}
		if len(w.statuses) > 1 || !w.afterStatus {
			t.Fatalf("statuses %v, every write after the status: %v", w.statuses, w.afterStatus)
		}
		if (err != nil) != wantErr {
			t.Fatalf("n=%d failEncode=%d failWrite=%d eager=%v: error %v, want one %v", n, failEncode, failWrite, eager, err, wantErr)
		}
		committed := len(w.statuses) == 1
		var c committedError
		switch {
		case err == nil && (!committed || w.statuses[0] != 201 || w.header.Get("Content-Type") != "application/jsonl"):
			t.Fatalf("a stream that ended well: statuses %v, Content-Type %q", w.statuses, w.header.Get("Content-Type"))
		case err != nil && committed != errors.As(err, &c):
			// After the status, a failure must abort the connection; before it, the handler can
			// still answer with an error.
			t.Fatalf("failure %v with the status written %v", err, committed)
		case err != nil && !committed && !eager && w.writes > 0:
			t.Fatalf("a write without a status")
		}
	})
}
