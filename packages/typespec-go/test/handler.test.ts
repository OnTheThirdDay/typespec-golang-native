/**
 * The boundary of the verified handler steps (verified/HandlerSpec.dfy, verified/Handler.dfy).
 *
 * That the steps of a handler do what HandlerSpec.Expected says is proven relative to the model of
 * the Go code printed for each step. This test sends requests to generated handlers for every
 * combination of outcomes (authentication, each input, the constraints, the application's reply,
 * the server options) and compares what happens with HandlerSpec.Expected.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { beforeAll, describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";
import dafny from "../src/verified/dafny.generated.js";
import { type HandlerOp, planHandler, toOp } from "../src/verified/handler.js";

const { _dafny, Spec, HandlerSpec } = dafny;

const SPEC = `
import "@typespec/http";
import "@typespec/http/streams";
using Http;
using Http.Streams;
@service namespace S;
model Item { @maxValue(10) n: int32; r?: float64; }
@useAuth(BearerAuth) @route("/plain/{id}") @get
op plain(@path id: int32, @query limit: int32, @header trace: int32, @query @maxValue(10) size?: int32 = 7): Item;
@useAuth(NoAuth | BearerAuth) @route("/expand/v{id}.json") @post
op expand(@path id: int32, @query limit: int32, @query size?: int32 = 7, @body item: Item): Item;
@route("/typed/{id}") @post
op typed(@path id: int32, @header contentType: "application/json" | "application/x-item+json", @query size?: int32 = 7, @body item: Item): Item;
@useAuth(BearerAuth) @route("/upload/{id}") @post
op upload(@path id: int32, @query @maxValue(10) size?: int32 = 7, stream: JsonlStream<Item>): JsonlStream<Item> | { @statusCode _: 202; @body item: Item };
`;

/** The operations of SPEC as the proofs see them: written by hand. inputs: the parameters that can fail. */
const OPS: Record<string, HandlerOp & { inputs: (string | undefined)[]; security: "none" | "required" | "optional" }> = {
  Plain: { params: ["simple", "query", "simple", "query"], inputs: ["id", "limit", "trace", undefined], body: "none", streamsResponse: false, security: "required" },
  Expand: { params: ["expansion", "query", "query"], inputs: ["id", "limit", undefined], body: "whole", streamsResponse: false, security: "optional" },
  Typed: { params: ["simple", "contentType", "query"], inputs: ["id", undefined, undefined], body: "whole", streamsResponse: false, security: "none" },
  Upload: { params: ["simple", "query"], inputs: ["id", undefined], body: "stream", streamsResponse: true, security: "required" },
};

// unencodable: a body that json.Marshal refuses (a NaN); its check of finite floats fails too.
type Reply = "error" | "none" | "valid" | "invalid" | "unencodable" | "stream";

interface World {
  op: string;
  collect: boolean;
  validate: boolean;
  hook: "missing" | "accepts" | "rejects";
  path: boolean;
  query: boolean;
  contentType: boolean;
  inputs: boolean[];
  body: boolean;
  valid: boolean;
  items: boolean;
  reply: Reply;
}

/** Every combination that differs for the operation. */
function worlds(): World[] {
  const both = [true, false];
  const out: World[] = [];
  for (const [op, o] of Object.entries(OPS)) {
    const query = o.params.includes("query");
    for (const collect of both)
      for (const hook of o.security === "none" ? (["missing"] as const) : (["missing", "accepts", "rejects"] as const))
        for (const path of o.params.includes("expansion") ? both : [true])
          for (const q of query ? both : [true])
            for (const contentType of o.body === "none" ? [true] : both)
              for (const inputs of o.inputs.reduce<boolean[][]>((rows, name) => rows.flatMap((r) => (name ? both : [true]).map((b) => [...r, b])), [[]]))
                for (const body of o.body === "whole" ? both : [true])
                  for (const valid of both) {
                    // The reply only matters once the application is called.
                    const served = path && q && contentType && body && valid && inputs.every(Boolean);
                    for (const items of served && o.body === "stream" ? both : [true])
                      for (const reply of served ? (["error", "none", "valid", "invalid", "unencodable", ...(o.streamsResponse ? ["stream"] : [])] as Reply[]) : (["valid"] as Reply[]))
                        for (const validate of served ? both : [false]) out.push({ op, collect, validate, hook, path, query: q, contentType, inputs, body, valid, items, reply });
                  }
  }
  return out;
}

const GO = `package gen

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"

	"example.com/gen/tsgo"
)

type world struct {
	Op                       string
	Collect, Validate        bool
	Hook                     string
	Path, Query, ContentType bool
	Inputs                   []bool
	Body, Valid, Items       bool
	Reply                    string
}

// app is the application: it records the request it gets and gives the reply of the world.
type app struct {
	w      world
	events *[]string
}

func good(want bool, v, bad string) string {
	if want {
		return v
	}
	return bad
}

func seven(x *int32) bool { return x != nil && *x == 7 }

// called describes the request: its parameters (by index), its body, its defaults, its validity.
func (a app) called(params []bool, body, defaults bool, err error) {
	var got []string
	for i, ok := range params {
		if ok {
			got = append(got, fmt.Sprint(i))
		}
	}
	*a.events = append(*a.events, fmt.Sprintf("Called([%s],%v,%v,%v)", strings.Join(got, ","), body, defaults, err == nil))
}

func (a app) item() Item {
	if a.w.Reply == "unencodable" {
		nan := math.NaN()
		return Item{N: 1, R: &nan}
	}
	return Item{N: map[bool]int32{true: 1, false: 99}[a.w.Reply == "valid"]}
}

func (a app) Plain(_ context.Context, r PlainRequestObject) (PlainResponseObject, error) {
	a.called([]bool{r.ID == 5, r.Limit == 6, r.Trace == 7, seven(r.Size)}, false, seven(r.Size), r.Validate())
	switch a.w.Reply {
	case "error":
		return nil, errors.New("failed")
	case "none":
		return nil, nil
	}
	return Plain200JSONResponse{Body: a.item()}, nil
}

func (a app) Expand(_ context.Context, r ExpandRequestObject) (ExpandResponseObject, error) {
	a.called([]bool{r.ID == 5, r.Limit == 6, seven(r.Size)}, r.Body.N == 1, seven(r.Size), r.Validate())
	switch a.w.Reply {
	case "error":
		return nil, errors.New("failed")
	case "none":
		return nil, nil
	}
	return Expand200JSONResponse{Body: a.item()}, nil
}

func (a app) Typed(_ context.Context, r TypedRequestObject) (TypedResponseObject, error) {
	a.called([]bool{r.ID == 5, r.ContentTypeParam == "application/x-item+json", seven(r.Size)}, r.Body.N == 1, seven(r.Size), r.Validate())
	switch a.w.Reply {
	case "error":
		return nil, errors.New("failed")
	case "none":
		return nil, nil
	}
	return Typed200JSONResponse{Body: a.item()}, nil
}

func (a app) Upload(_ context.Context, r UploadRequestObject) (UploadResponseObject, error) {
	n := 0
	for item, err := range r.Body {
		if err == nil && item.N == 1 {
			n++
		}
	}
	a.called([]bool{r.ID == 5, seven(r.Size)}, n == 1, seven(r.Size), r.Validate())
	switch a.w.Reply {
	case "error":
		return nil, errors.New("failed")
	case "none":
		return nil, nil
	case "stream":
		// An invalid item: it is written exactly when the stream is not validated.
		return Upload200StreamResponse{Body: slices.Values([]Item{{N: 99}})}, nil
	}
	return Upload202JSONResponse{Body: a.item()}, nil
}

func describe(err error) []string {
	if m, ok := err.(*tsgo.MultiError); ok {
		var out []string
		for _, e := range m.Errors {
			out = append(out, describe(e)...)
		}
		return out
	}
	var e *tsgo.RequestError
	if !errors.As(err, &e) {
		return []string{"unknown: " + err.Error()}
	}
	switch {
	case e.Kind == tsgo.ErrUnauthenticated:
		return []string{"Unauthenticated"}
	case e.Kind == tsgo.ErrValidation:
		return []string{"Invalid"}
	case e.Kind == tsgo.ErrContentType:
		return []string{"BadContentType"}
	case e.Kind == tsgo.ErrParameter && e.Name == "":
		return []string{"BadQuery"}
	case e.Kind == tsgo.ErrParameter:
		return []string{"BadParam(" + e.Name + ")"}
	}
	return []string{"BadBody"}
}

func serve(w world) []string {
	events := []string{}
	called := func() bool { return len(events) > 0 && strings.HasPrefix(events[0], "Called") }
	opts := ServerOptions{
		CollectErrors: w.Collect, ValidateResponses: w.Validate,
		RequestErrorHandler: func(_ http.ResponseWriter, _ *http.Request, err error) {
			found := describe(err)
			switch {
			case called():
				events = append(events, "BadStream")
			case found[0] == "Unauthenticated" || found[0] == "Invalid":
				events = append(events, strings.Join(found, "+"))
			default:
				// Constraint violations come after the failures of the inputs.
				if i := slices.Index(found, "Invalid"); i >= 0 && i == len(found)-1 {
					found = found[:i]
				}
				events = append(events, "BadRequest("+strings.Join(found, ",")+")")
			}
		},
		ResponseErrorHandler: func(_ http.ResponseWriter, _ *http.Request, err error) {
			switch {
			case w.Reply == "stream":
				events = append(events, "Streamed(true)")
			case strings.Contains(err.Error(), "invalid response"):
				events = append(events, "InvalidResponse")
			default:
				events = append(events, "Failed")
			}
		},
	}
	if w.Hook != "missing" {
		opts.Authenticate = func(ctx context.Context, _ *http.Request, _ tsgo.OperationInfo) (context.Context, error) {
			if w.Hook == "rejects" {
				return nil, errors.New("no")
			}
			return ctx, nil
		}
	}
	h := &strictHandler{ssi: app{w, &events}, opts: opts.Resolve()}
	// Each input has its own value (id 5, limit 6, trace 7), so a value bound to the field of
	// another parameter of the same type is seen.
	input := func(i int) string { return good(i >= len(w.Inputs) || w.Inputs[i], fmt.Sprint(5+i), "x") }
	query := ""
	if w.Op == "Plain" || w.Op == "Expand" {
		query = "limit=" + input(1)
	}
	if !w.Valid && (w.Op == "Plain" || w.Op == "Upload") {
		query += "&size=99"
	}
	if !w.Query {
		query += "&bad=%zz"
	}
	path := map[string]string{"Plain": "/plain/" + input(0), "Expand": "/expand/v" + input(0) + ".json", "Typed": "/typed/" + input(0), "Upload": "/upload/" + input(0)}[w.Op]
	if !w.Path {
		path = "/elsewhere"
	}
	body := ""
	if w.Op != "Plain" {
		body = good(w.Body, "{\\"n\\":"+good(w.Valid || w.Op == "Upload", "1", "99")+"}", "{")
		if !w.Items {
			body += "\\n{\\"n\\":99}"
		}
	}
	r := httptest.NewRequest("POST", path, strings.NewReader(body))
	r.URL.RawQuery = query
	if w.Op != "Plain" {
		r.Header.Set("Content-Type", good(w.ContentType, map[string]string{"Expand": "application/json", "Typed": "application/x-item+json", "Upload": "application/jsonl"}[w.Op], "image/png"))
	} else {
		r.Header.Set("trace", input(2))
	}
	rec := httptest.NewRecorder()
	map[string]http.HandlerFunc{"Plain": h.handlePlain, "Expand": h.handleExpand, "Typed": h.handleTyped, "Upload": h.handleUpload}[w.Op](rec, r)
	switch {
	case len(events) == 0 && rec.Code == 404:
		events = append(events, "NotFound")
	case len(events) == 1 && called() && w.Reply == "stream" && strings.Contains(rec.Body.String(), "99"):
		events = append(events, "Streamed(false)")
	case len(events) == 1 && called() && rec.Body.Len() > 0:
		events = append(events, "Written")
	case len(events) == 0 || rec.Body.Len() > 0:
		events = append(events, "unexpected: "+rec.Body.String())
	}
	return events
}

func TestBoundary(t *testing.T) {
	data, err := os.ReadFile("input.json")
	if err != nil {
		t.Fatal(err)
	}
	var worlds []world
	if err := json.Unmarshal(data, &worlds); err != nil {
		t.Fatal(err)
	}
	out := make([]string, len(worlds))
	for i, w := range worlds {
		out[i] = strings.Join(serve(w), " ")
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

function toWorld(w: World): any {
  const o = OPS[w.op];
  const hook = w.hook === "missing" ? Spec.Option.create_None() : Spec.Option.create_Some(w.hook === "accepts");
  const reply = w.reply === "error" ? HandlerSpec.Reply.create_Error() : w.reply === "none" ? HandlerSpec.Reply.create_NoResponse() : HandlerSpec.Reply.create_Response(w.reply !== "invalid" && w.reply !== "unencodable", w.reply === "stream", w.reply !== "unencodable");
  return HandlerSpec.World.create_World(w.collect, w.validate, HandlerSpec.Auth.create_Auth(o.security !== "none", o.security === "optional", hook), w.path, w.query, w.contentType, _dafny.Seq.of(...w.inputs), w.body, w.valid, w.items, reply);
}

/** A HandlerSpec.Event in the notation of the Go test. */
function show(e: any, op: string): string {
  const failure = (f: any) => (f.is_BadParam ? `BadParam(${OPS[op].inputs[f.dtor_i.toNumber()]})` : ["BadQuery", "BadContentType", "BadBody"].find((k) => f[`is_${k}`])!);
  if (e.is_BadRequest) return `BadRequest(${[...e.dtor_failures.Elements].map(failure).join(",")})`;
  if (e.is_Streamed) return `Streamed(${e.dtor_validated})`;
  if (e.is_Called) {
    const r = e.dtor_request;
    const params = [...r.dtor_params.Elements].map((x: any) => x.toNumber()).sort((a, b) => a - b);
    return `Called([${params.join(",")}],${r.dtor_body},${r.dtor_defaults},${r.dtor_validated})`;
  }
  return ["NotFound", "Unauthenticated", "Invalid", "BadStream", "Failed", "InvalidResponse", "Written", "Broken"].find((k) => e[`is_${k}`])!;
}

describe("the steps of a handler against Go", () => {
  let got: string[];
  beforeAll(async () => {
    const { diagnostics, dir } = await generateGoPackage(SPEC, "handler-boundary");
    expect(diagnostics.map((d) => d.message)).toEqual([]);
    writeFileSync(join(dir, "boundary_test.go"), GO);
    writeFileSync(join(dir, "input.json"), JSON.stringify(worlds().map((w) => Object.fromEntries(Object.entries(w).map(([k, v]) => [k === "contentType" ? "ContentType" : k[0].toUpperCase() + k.slice(1), v])))));
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toContain("ok");
    got = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
  });

  it("do what the specification demands, for every combination of outcomes", () => {
    const wrong: string[] = [];
    const answers = new Set<string>();
    worlds().forEach((w, i) => {
      const events = [...HandlerSpec.__default.Expected(toOp(OPS[w.op]), toWorld(w)).Elements].map((e) => show(e, w.op));
      const want = events.join(" ");
      answers.add(events.at(-1)!.replace(/\(.*/, ""));
      if (got[i] !== want) wrong.push(`${JSON.stringify(w)}: Go ${got[i]}, want ${want}`);
    });
    expect(wrong.slice(0, 10)).toEqual([]);
    expect([...answers].sort()).toEqual(["BadRequest", "BadStream", "Failed", "Invalid", "InvalidResponse", "NotFound", "Streamed", "Unauthenticated", "Written"]);
  });

  it("are planned in this order", () => {
    const kinds = planHandler({ params: ["query", "expansion"], body: "stream", streamsResponse: true }).map((s) => (s.kind === "Bind" ? `Bind ${s.param}` : s.kind));
    expect(kinds).toEqual(["Authenticate", "LimitBody", "MatchPath", "ParseQuery", "Negotiate", "Bind 0", "Bind 1", "OpenStream", "ApplyDefaults", "Report", "Validate", "Call", "FinishStream", "CheckError", "CheckResponse", "ValidateResponse", "StreamResponse", "WriteResponse"]);
  });
});
