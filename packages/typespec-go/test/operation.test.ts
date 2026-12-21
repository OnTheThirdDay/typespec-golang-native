/**
 * The model of a whole operation (verified/OperationSpec.dfy) against generated Go.
 *
 * Operation.OperationCorrect proves that a handler does what OperationSpec.Expected says, with the
 * values, relative to a model of how the generated handler passes values between its steps: the
 * header readers give the parameters, the body is decoded, ApplyDefaults fills in the defaults of
 * every field, ValidateWith checks the result, the application gets exactly that, and a client
 * reads the response that MarshalJSON writes. This test sends raw requests to a generated handler
 * and compares what the application gets, the violations of refused requests, and the JSON a
 * client reads with the outcomes the TypeSpec declarations call for, written out by hand. It also
 * covers an optional body (absent, empty, null, malformed, untyped), the items of a JSON Lines
 * body, and a response that cannot be encoded.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { beforeAll, describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";

// The default of level breaks its own constraint: a request that leaves level out is refused,
// which shows that the defaults are filled in before the constraints are checked.
const SPEC = `
import "@typespec/http";
import "@typespec/http/streams";
using Http;
using Http.Streams;
@service namespace S;
model Inner { @minValue(1) level?: int32 = 0; note?: string; }
model Payload { @maxLength(3) name: string; count?: int32 = 2; inner?: Inner; @maxItems(2) tags?: string[]; ratio?: float64; }
@route("/echo") @post
op echo(@header @maxItems(3) tags: string[], @header mode?: string = "fast", @header scale?: float32, @body body: Payload): Payload;
@route("/maybe") @post op maybe(@body body?: Payload): void;
@route("/lines") @post op lines(stream: JsonlStream<Inner>): void;
`;

interface Case {
  /** The operation: echo (the default), maybe or lines. */
  op?: "maybe" | "lines";
  /** The Content-Type header ("" for none); application/json, or application/jsonl for lines. */
  contentType?: string;
  /** The field lines of each header, as sent. */
  headers: Record<string, string[]>;
  body: string;
  /** What happens: the request the application gets and the response a client reads, or the refusal. */
  want: string;
}

// Go writes the keys of the record in order.
const called = (tags: string[], mode: string, body: object) => `Called ${JSON.stringify({ body, mode, tags })} Written ${JSON.stringify(body)}`;

const CASES: Case[] = [
  // Defaults of a parameter and of the body; a list header split over lines, with empty elements.
  { headers: { tags: ["a, b", " ,c "] }, body: `{"name":"ab"}`, want: called(["a", "b", "c"], "fast", { name: "ab", count: 2 }) },
  { headers: { tags: ["a,,b", ""] }, body: `{"name":"ab"}`, want: called(["a", "b"], "fast", { name: "ab", count: 2 }) },
  { headers: { tags: [" , "] }, body: `{"name":"ab"}`, want: called([], "fast", { name: "ab", count: 2 }) },
  // Values that are set stay, at every depth.
  { headers: { tags: ["x"], mode: ["slow"] }, body: `{"name":"ab","count":5,"inner":{"level":3}}`, want: called(["x"], "slow", { name: "ab", count: 5, inner: { level: 3 } }) },
  { headers: { tags: ["x"] }, body: `{"name":"","count":0,"tags":[],"inner":{"level":1,"note":""}}`, want: called(["x"], "fast", { name: "", count: 0, inner: { level: 1, note: "" }, tags: [] }) },
  // A default inside a value that is set is filled in, then checked.
  { headers: { tags: ["x"] }, body: `{"name":"ab","inner":{}}`, want: "Invalid /body/inner/level:minimum" },
  // Every violation, in order: the parameters, then the body, in the order of its properties.
  { headers: { tags: ["1,2,3,4"] }, body: `{"name":"abcd","tags":["1","2","3"],"inner":{"note":"n"}}`, want: "Invalid /header:tags:maxItems /body/name:maxLength /body/inner/level:minimum /body/tags:maxItems" },
  { headers: { tags: ["1,2", "3,4"] }, body: `{"name":"ab"}`, want: "Invalid /header:tags:maxItems" },
  // Inputs that cannot be read.
  { headers: { tags: ["x"], mode: ["a", "b"] }, body: `{"name":"ab"}`, want: "BadRequest mode" },
  { headers: {}, body: `{"name":"ab"}`, want: "BadRequest tags" },
  // A float parameter is a JSON number: no NaN, no infinity, nothing out of the range of float32.
  { headers: { tags: ["x"], scale: ["1.5"] }, body: `{"name":"ab"}`, want: called(["x"], "fast", { name: "ab", count: 2 }) },
  ...["NaN", "nan", "Inf", "+Inf", "-Infinity", "infinity", "1e39", "-3.5e38", "1e400"].map((s): Case => ({ headers: { tags: ["x"], scale: [s] }, body: `{"name":"ab"}`, want: "BadRequest scale" })),
  { headers: { tags: ["x"] }, body: `{`, want: "BadRequest body" },
  { headers: { tags: ["x"] }, body: `{"count":1}`, want: "BadRequest body" },
  { headers: { tags: ["x"] }, body: `{"name":"ab","inner":null}`, want: "BadRequest body" },
  { headers: { tags: ["x"] }, body: `{"name":"ab","count":"1"}`, want: "BadRequest body" },
  // A response that cannot be encoded (the application sets ratio to NaN): reported, nothing written.
  { headers: { tags: ["x"] }, body: `{"name":"nan"}`, want: `Called {"body":{"name":"nan","count":2},"mode":"fast","tags":["x"]} Failed` },
  // An optional body: absent only without a Content-Type and without bytes.
  { op: "maybe", headers: {}, contentType: "", body: "", want: "Called null Written" },
  { op: "maybe", headers: {}, body: `{"name":"ab"}`, want: `Called {"name":"ab","count":2} Written` },
  { op: "maybe", headers: {}, body: "", want: "BadRequest body" },
  { op: "maybe", headers: {}, body: "null", want: "BadRequest body" },
  { op: "maybe", headers: {}, body: "{", want: "BadRequest body" },
  { op: "maybe", headers: {}, contentType: "", body: `{"name":"ab"}`, want: "BadRequest content-type" },
  { op: "maybe", headers: {}, contentType: "text/plain", body: `{"name":"ab"}`, want: "BadRequest content-type" },
  { op: "maybe", headers: {}, body: `{"name":"ab","inner":{}}`, want: "Invalid /body/inner/level:minimum" },
  // The items of a JSON Lines body: with their defaults, checked, up to the first failure.
  { op: "lines", headers: {}, body: `{"level":3}\n\n  {"level":1,"note":"n"}  \n`, want: `Called [{"level":3},{"level":1,"note":"n"}] Written` },
  { op: "lines", headers: {}, body: `{"level":3}\n{}\n{"level":4}`, want: `Called [{"level":3},error] BadStream` },
  { op: "lines", headers: {}, body: `{"level":3}\n{\n{"level":4}`, want: `Called [{"level":3},error] BadStream` },
  { op: "lines", headers: {}, body: `{"level":"3"}`, want: `Called [error] BadStream` },
  { op: "lines", headers: {}, body: ``, want: `Called [] Written` },
];

const GO = `package gen

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"example.com/gen/tsgo"
)

type input struct {
	Op          string
	ContentType string
	Headers     map[string][]string
	Body        string
}

// app records the request it gets and returns its body.
type app struct{ events *[]string }

func (a app) Echo(_ context.Context, r EchoRequestObject) (EchoResponseObject, error) {
	mode := "<unset>"
	if r.Mode != nil {
		mode = *r.Mode
	}
	b, err := json.Marshal(map[string]any{"tags": r.Tags, "mode": mode, "body": r.Body})
	if err != nil {
		return nil, err
	}
	*a.events = append(*a.events, "Called "+string(b))
	if r.Body.Name == "nan" {
		nan := math.NaN()
		r.Body.Ratio = &nan
	}
	return Echo200JSONResponse{Body: r.Body}, nil
}

func (a app) Maybe(_ context.Context, r MaybeRequestObject) (MaybeResponseObject, error) {
	b, err := json.Marshal(r.Body)
	if err != nil {
		return nil, err
	}
	*a.events = append(*a.events, "Called "+string(b))
	return Maybe204Response{}, nil
}

// Lines reads every item it is given.
func (a app) Lines(_ context.Context, r LinesRequestObject) (LinesResponseObject, error) {
	var got []string
	for item, err := range r.Body {
		if err != nil {
			got = append(got, "error")
			continue
		}
		b, _ := json.Marshal(item)
		got = append(got, string(b))
	}
	*a.events = append(*a.events, "Called ["+strings.Join(got, ",")+"]")
	return Lines204Response{}, nil
}

// refusal describes why a request was refused: its violations, or the inputs that were not read.
func refusal(err error) string {
	var v tsgo.ValidationErrors
	if errors.As(err, &v) {
		var out []string
		for _, e := range v {
			out = append(out, e.Path+":"+e.Constraint)
		}
		return "Invalid " + strings.Join(out, " ")
	}
	var e *tsgo.RequestError
	if errors.As(err, &e) && e.Kind == tsgo.ErrParameter {
		return "BadRequest " + e.Name
	}
	if errors.As(err, &e) && e.Kind == tsgo.ErrContentType {
		return "BadRequest content-type"
	}
	if errors.As(err, &e) && e.Kind == tsgo.ErrBody {
		return "BadRequest body"
	}
	return "unknown: " + err.Error()
}

func serve(in input) string {
	events := []string{}
	opts := tsgo.ServerOptions{
		ValidateResponses: false,
		RequestErrorHandler: func(_ http.ResponseWriter, _ *http.Request, err error) {
			if len(events) > 0 {
				events = append(events, "BadStream") // after the application ran
				return
			}
			events = append(events, refusal(err))
		},
		ResponseErrorHandler: func(_ http.ResponseWriter, _ *http.Request, err error) {
			events = append(events, "Failed")
		},
	}
	h := &strictHandler{ssi: app{&events}, opts: opts.Resolve()}
	op := in.Op
	if op == "" {
		op = "echo"
	}
	r := httptest.NewRequest("POST", "/"+op, strings.NewReader(in.Body))
	if in.ContentType != "" {
		r.Header.Set("Content-Type", in.ContentType)
	}
	for name, lines := range in.Headers {
		for _, line := range lines {
			r.Header.Add(name, line)
		}
	}
	rec := httptest.NewRecorder()
	map[string]http.HandlerFunc{"echo": h.handleEcho, "maybe": h.handleMaybe, "lines": h.handleLines}[op](rec, r)
	body := strings.TrimSpace(rec.Body.String())
	switch {
	case len(events) == 1 && strings.HasPrefix(events[0], "Called") && op == "echo":
		events = append(events, "Written "+body)
	case len(events) == 1 && strings.HasPrefix(events[0], "Called") && rec.Code == 204:
		events = append(events, "Written")
	case body != "" && strings.HasSuffix(events[len(events)-1], "Failed"):
		events = append(events, "unexpected body: "+body)
	}
	return strings.Join(events, " ")
}

func TestOperation(t *testing.T) {
	data, err := os.ReadFile("input.json")
	if err != nil {
		t.Fatal(err)
	}
	var inputs []input
	if err := json.Unmarshal(data, &inputs); err != nil {
		t.Fatal(err)
	}
	out := make([]string, len(inputs))
	for i, in := range inputs {
		out[i] = serve(in)
	}
	b, err := json.Marshal(out)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile("output.json", b, 0o644); err != nil {
		t.Fatal(err)
	}
}
`;

describe("a whole operation against Go", () => {
  let got: string[];
  beforeAll(async () => {
    const { diagnostics, dir } = await generateGoPackage(SPEC, "operation-boundary");
    expect(diagnostics.map((d) => d.message)).toEqual([]);
    writeFileSync(join(dir, "operation_test.go"), GO);
    const media = (c: Case) => c.contentType ?? (c.op === "lines" ? "application/jsonl" : "application/json");
    writeFileSync(join(dir, "input.json"), JSON.stringify(CASES.map((c) => ({ Op: c.op ?? "", ContentType: media(c), Headers: c.headers, Body: c.body }))));
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toContain("ok");
    got = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
  });

  it("gives the application the meaning of the request with its defaults, refuses it for every violation, and writes what a client reads back", () => {
    const show = (c: Case, outcome: string) => `${c.op ?? "echo"} ${JSON.stringify(c.contentType)} ${JSON.stringify(c.headers)} ${c.body}: ${outcome}`;
    expect(CASES.map((c, i) => show(c, got[i]))).toEqual(CASES.map((c) => show(c, c.want)));
  });
});
