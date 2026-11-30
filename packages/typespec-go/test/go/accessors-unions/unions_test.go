package gen

import (
	"context"
	"encoding/json"
	"io"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	"example.com/gen/tsgo"
)

// A validation hook in the generated package coexists with the accessors.
func (e Email) ValidateExtension(v *tsgo.Validator) {
	if !strings.Contains(e.Address, "@") {
		v.At("address").Add("email", "not an e-mail address")
	}
}

type srv struct{ seen Channel }

func (s *srv) Send(ctx context.Context, r SendRequestObject) (SendResponseObject, error) {
	s.seen = r.Body.Channel
	return Send200JSONResponse{Body: r.Body}, nil
}

func TestInlineDefaultsWithoutGetters(t *testing.T) {
	// default-getters is off: models have no getters, the union reads variant defaults inline.
	if _, ok := reflect.TypeOf(Email{}).MethodByName("GetPriority"); ok {
		t.Fatal("no model getters without default-getters")
	}
	var c Channel
	if err := json.Unmarshal([]byte(`{"kind":"email","address":"a@b"}`), &c); err != nil {
		t.Fatal(err)
	}
	if p, ok := c.GetPriority(); !ok || p != 5 {
		t.Fatalf("int64 default: %d %v", p, ok)
	}
	labels, ok := c.GetLabels()
	if !ok || strings.Join(labels.Keys(), ",") != "b,a" {
		t.Fatalf("ordered record default keeps its declared order: %v", labels.Keys())
	}
	labels.Set("c", "3")
	if again, _ := c.GetLabels(); again.Len() != 2 {
		t.Fatal("ordered record default shared between calls")
	}
	sms := NewChannelSms(Sms{Address: "+1"})
	if p, _ := sms.GetPriority(); p != 1 {
		t.Fatal("sms default")
	}
	if l, _ := sms.GetLabels(); strings.Join(l.Keys(), ",") != "z" {
		t.Fatal("sms labels")
	}
}

func TestNullableOptionalPolicy(t *testing.T) {
	// optional-properties: nullable: note is *tsgo.Nullable[string] (absent, null, value), and so
	// is its accessor; properties with a default stay non-nullable.
	for _, c := range []struct {
		in           string
		present, val bool
	}{
		{`{"kind":"sms","address":"x"}`, false, false},
		{`{"kind":"sms","address":"x","note":null}`, true, false},
		{`{"kind":"sms","address":"x","note":"n"}`, true, true},
	} {
		var ch Channel
		if err := json.Unmarshal([]byte(c.in), &ch); err != nil {
			t.Fatal(err)
		}
		note, ok := ch.GetNote()
		if !ok || (note != nil) != c.present || (note != nil && note.IsNull() == c.val) {
			t.Errorf("%s: %v %v", c.in, note, ok)
		}
	}
	var unset Channel
	if note, ok := unset.GetNote(); ok || note != nil {
		t.Fatal("unset union")
	}
}

func TestAccessorsInTheServer(t *testing.T) {
	s := &srv{}
	h := NewHandler(s, ServerOptions{})
	rec := httptest.NewRecorder()
	req := httptest.NewRequest("POST", "/send", strings.NewReader(`{"channel":{"kind":"email","address":"a@b"}}`))
	req.Header.Set("Content-Type", "application/json")
	h.ServeHTTP(rec, req)
	if rec.Code != 200 {
		b, _ := io.ReadAll(rec.Body)
		t.Fatalf("%d %s", rec.Code, b)
	}
	// The server applied the defaults; the accessor reads the same values.
	email, _ := s.seen.AsEmail()
	if email.Priority == nil || *email.Priority != 5 {
		t.Fatal("server defaults")
	}
	if p, _ := s.seen.GetPriority(); p != 5 {
		t.Fatal("accessor after ApplyDefaults")
	}
	// The hook still runs.
	rec = httptest.NewRecorder()
	req = httptest.NewRequest("POST", "/send", strings.NewReader(`{"channel":{"kind":"email","address":"nobody"}}`))
	req.Header.Set("Content-Type", "application/json")
	h.ServeHTTP(rec, req)
	if rec.Code != 400 {
		t.Fatalf("validation hook: %d", rec.Code)
	}
}
