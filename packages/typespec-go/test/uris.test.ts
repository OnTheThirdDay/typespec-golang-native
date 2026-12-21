/**
 * The boundary of the verified parameter binding (verified/UriSpec.dfy, verified/Uris.dfy).
 *
 * That the generated server reads back the values a client wrote is proven relative to a model of
 * RFC 6570, of Go's regular expressions and of the runtime's readers. These tests compare
 *  - the model of RFC 6570 with the examples of the RFC;
 *  - whole servers for random templates with it: values expanded by the model must arrive, and
 *    templates are only refused when two choices of values have the same path;
 *  - the readers with it, also on texts that no client writes;
 *  - the owner of every name of a query with UriSpec.Owns.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { beforeAll, describe, expect, it } from "vitest";
import BigNumber from "bignumber.js";
import { generateGoPackage, runGo } from "../src/testing/index.js";
import dafny from "../src/verified/dafny.generated.js";
import { type PathElem, type PathVar, type QueryReader, blends, planPath, sharedNames, toElems, toReaders, type UriOp } from "../src/verified/uris.js";

const { _dafny, Spec, UriSpec: S } = dafny;
const D = S.__default;

const str = (s: string) => _dafny.Seq.UnicodeFromString(s);
const seq = (xs: any[]) => _dafny.Seq.of(...xs);
const list = (s: any): any[] => [...s.Elements];
const text = (s: any): string => s.toVerbatimString(false);

/** A value of a variable: a text, the items of an array, or the fields of an object. */
type V = string | string[] | [string, string][];

const isPairs = (v: V): v is [string, string][] => Array.isArray(v) && Array.isArray(v[0]);
/** Go strings are bytes; the model represents a byte as a character below 256. */
const bytes = (s: string) => Buffer.from(s, "utf8").toString("latin1");
const unbytes = (s: string) => Buffer.from(s, "latin1").toString("utf8");

function toValue(v: V): any {
  if (typeof v === "string") return S.Value.create_Scalar(str(bytes(v)));
  if (isPairs(v)) return S.Value.create_Pairs(seq(v.map(([k, x]) => _dafny.Tuple.of(str(bytes(k)), str(bytes(x))))));
  return S.Value.create_Many(seq(v.map((x) => str(bytes(x)))));
}

function fromValue(v: any): V {
  if (v.is_Scalar) return unbytes(text(v.dtor_s));
  if (v.is_Many) return list(v.dtor_items).map((x) => unbytes(text(x)));
  return list(v.dtor_pairs).map((p): [string, string] => [unbytes(text(p[0])), unbytes(text(p[1]))]);
}

const toValues = (vs: (V | undefined)[]) => seq(vs.map((v) => (v === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(toValue(v)))));
const toVar = (v: PathVar) => list(toElems([v]))[0].dtor_v;

let state = 0;
const random = () => ((state = (Math.imul(state ^ (state >>> 15), state | 1) + 0x6d2b79f5) | 0) >>> 0) / 2 ** 32;
const pick = <T>(xs: readonly T[]): T => xs[Math.floor(random() * xs.length)];
const times = <T>(n: number, f: (i: number) => T): T[] => Array.from({ length: n }, (_, i) => f(i));

// ------------------------------------------------------------------------------------ RFC 6570

describe("UriSpec.Expand", () => {
  const keys: [string, string][] = [["semi", ";"], ["dot", "."], ["comma", ","]];
  const values: Record<string, V> = { var: "value", hello: "Hello World!", half: "50%", empty: "", path: "/foo/bar", x: "1024", who: "fred", list: ["red", "green", "blue"], keys, v: "6", base: "http://example.com/home/" };
  // Sections 3.2.2, 3.2.3, 3.2.5, 3.2.6 and 3.2.7 of the RFC.
  const examples: [string, string][] = [
    ["{var}", "value"], ["{hello}", "Hello%20World%21"], ["{half}", "50%25"], ["{empty}", ""], ["{list}", "red,green,blue"], ["{list*}", "red,green,blue"],
    ["{keys}", "semi,%3B,dot,.,comma,%2C"], ["{keys*}", "semi=%3B,dot=.,comma=%2C"],
    ["{+var}", "value"], ["{+hello}", "Hello%20World!"], ["{+half}", "50%25"], ["{+base}", "http://example.com/home/"], ["{+path}", "/foo/bar"],
    ["{+list}", "red,green,blue"], ["{+list*}", "red,green,blue"], ["{+keys}", "semi,;,dot,.,comma,,"], ["{+keys*}", "semi=;,dot=.,comma=,"],
    ["{.who}", ".fred"], ["{.half}", ".50%25"], ["{.empty}", "."], ["{.list}", ".red,green,blue"], ["{.list*}", ".red.green.blue"],
    ["{.keys}", ".semi,%3B,dot,.,comma,%2C"], ["{.keys*}", ".semi=%3B.dot=..comma=%2C"],
    ["{/who}", "/fred"], ["{/half}", "/50%25"], ["{/list}", "/red,green,blue"], ["{/list*}", "/red/green/blue"],
    ["{/keys}", "/semi,%3B,dot,.,comma,%2C"], ["{/keys*}", "/semi=%3B/dot=./comma=%2C"],
    ["{;who}", ";who=fred"], ["{;half}", ";half=50%25"], ["{;empty}", ";empty"], ["{;v}", ";v=6"], ["{;list}", ";list=red,green,blue"], ["{;list*}", ";list=red;list=green;list=blue"],
    ["{;keys}", ";keys=semi,%3B,dot,.,comma,%2C"], ["{;keys*}", ";semi=%3B;dot=.;comma=%2C"],
  ];
  it.each(examples)("%s gives %s", (template, want) => {
    const [, op, name, star] = /^\{([+./;]?)(\w+)(\*?)\}$/.exec(template)!;
    const value = values[name];
    const v: PathVar = { op: op as UriOp, name, explode: !!star, optional: false, shape: typeof value === "string" ? "one" : isPairs(value) ? "fields" : "items" };
    expect(text(D.Expand(toVar(v), toValue(value)))).toBe(want);
  });
});

// -------------------------------------------------------------------------------------- servers

const DIGITS = "0123456789";
/** Types of scalar texts: their characters, and values of them. */
const texts = {
  string: { tsp: "string", chars: undefined, values: ["a", "b", "a.b", "a-b", "x,y", "p/q", "50%", "é", "k=v", ";s", " ", "~_", "a;b=1"] },
  uint32: { tsp: "uint32", chars: DIGITS, values: ["0", "1", "12", "307"] },
  int32: { tsp: "int32", chars: DIGITS + "-", values: ["-1", "0", "7", "-20"] },
  format: { tsp: "Format", chars: "jsonxml", values: ["json", "xml"] },
} as const;
type TextType = keyof typeof texts;
interface Variable extends PathVar {
  type: TextType;
}
interface Case {
  template: string;
  elems: (PathElem | Variable)[];
  vars: Variable[];
}

const isVar = (e: PathElem | Variable): e is Variable => "op" in e;

function randomCase(index: number, scalars = false): Case {
  const elems: (PathElem | Variable)[] = [{ lit: `/r${index}` + pick(["/", "/", "", ".", "-"]) }];
  const vars: Variable[] = [];
  const n = pick([1, 1, 2, 2, 3]);
  for (let i = 0; i < n; i++) {
    // ServeMux redirects paths with empty segments: no {/x} after a slash.
    const last = elems.at(-1)!;
    const op = pick("lit" in last && last.lit.endsWith("/") ? (["", "", "", "+", ".", ";"] as const) : (["", "", "", "+", ".", "/", ";"] as const));
    const shape = scalars ? "one" : pick(["one", "one", "one", "items", "fields"] as const);
    const type = pick(Object.keys(texts) as TextType[]);
    const v: Variable = { op, name: ["a", "ab", "c"][i], explode: random() < 0.4, optional: !scalars && random() < 0.2, shape, type, chars: shape === "fields" ? undefined : texts[type].chars };
    elems.push(v);
    vars.push(v);
    const lit = pick(["", "/", "/", "/x/", "-", ".", ":", ".json", "/end"]);
    if (lit && (i < n - 1 || random() < 0.4)) elems.push({ lit });
  }
  const template = elems.map((e) => (isVar(e) ? `{${e.op}${e.name}${e.explode ? "*" : ""}}` : "lit" in e ? e.lit : "")).join("");
  return { template, elems, vars };
}

function randomText(v: PathVar, type: TextType): string {
  for (;;) {
    const s = pick(texts[type].values);
    if (D.Carries(toVar(v).dtor_op, str(bytes(s)))) return s;
  }
}

function randomValue(v: Variable): V | undefined {
  if (v.optional && random() < 0.4) return undefined;
  if (v.shape === "one") return randomText(v, v.type);
  if (v.shape === "items") return times(pick([1, 1, 2, 3]), () => randomText(v, v.type));
  const keys = ["k", "m.n", "é", "a", "p,q"].filter((k) => D.Carries(toVar(v).dtor_op, str(bytes(k))));
  return keys.filter(() => random() < 0.5).concat("z").map((k): [string, string] => [k, randomText(v, v.type)]);
}

const tspType = (v: Variable) => (v.shape === "items" ? `${texts[v.type].tsp}[]` : v.shape === "fields" ? `Record<${texts[v.type].tsp}>` : texts[v.type].tsp);
const operation = (c: Case, i: number) => `@route(${JSON.stringify(c.template)}) @get op r${i}(${c.vars.map((v) => `@path ${v.name}${v.optional ? "?" : ""}: ${tspType(v)}`).join(", ")}): void;`;
const header = `import "@typespec/http";\nusing Http;\n@service namespace S;\nenum Format { json, xml }\n`;

/** JSON of the bound request, as Go marshals it: numbers as numbers, records as objects. */
function goJson(v: V | undefined, type: TextType): unknown {
  if (v === undefined) return null;
  const one = (s: string) => (type === "uint32" || type === "int32" ? Number(s) : s);
  if (typeof v === "string") return one(v);
  return isPairs(v) ? Object.fromEntries(v.map(([k, x]) => [k, one(x)])) : v.map(one);
}

const GO = `package gen

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"net/url"
	"os"
	"testing"

	tsgo "example.com/gen/tsgo"
)

type app struct{ bound any }

HANDLERS

func TestBoundary(t *testing.T) {
	data, _ := os.ReadFile("input.json")
	var in struct {
		Paths []string
		Reads []struct{ Raw, Op, Name, Shape string; Explode bool }
	}
	if err := json.Unmarshal(data, &in); err != nil {
		t.Fatal(err)
	}
	out := struct{ Paths []any; Reads []any }{}
	a := &app{}
	h := NewHandler(a, ServerOptions{})
	for _, p := range in.Paths {
		a.bound = nil
		rec := httptest.NewRecorder()
		req := httptest.NewRequest("GET", "/", nil)
		u, err := url.Parse(p)
		if err != nil {
			t.Fatal(err)
		}
		req.URL = u
		h.ServeHTTP(rec, req)
		if rec.Code != 204 {
			a.bound = rec.Body.String()
		}
		out.Paths = append(out.Paths, a.bound)
	}
	for _, r := range in.Reads {
		var v any
		var err error
		switch r.Shape {
		case "one":
			v, err = tsgo.ParseExpansionValue(r.Raw, r.Op, r.Name, tsgo.StringText)
		case "items":
			v, err = tsgo.SplitExpansion(r.Raw, r.Op, r.Name, r.Explode)
		default:
			v, err = tsgo.SplitExpansionPairs(r.Raw, r.Op, r.Name, r.Explode)
		}
		if err != nil {
			v = nil
		}
		out.Reads = append(out.Reads, v)
	}
	b, _ := json.Marshal(out)
	os.WriteFile("output.json", b, 0o644)
}
`;

describe("path parameters", () => {
  state = 20261221;
  const cases = times(420, randomCase);
  const refused = cases.filter((c) => !planPath(c.elems));
  const accepted = cases.filter((c) => planPath(c.elems) && !c.vars.some((v) => blends(v)));
  const requests = accepted.flatMap((c) =>
    times(8, () => c.vars.map(randomValue))
      // An expansion that is empty is an undefined variable.
      .filter((vs) => D.HasValues(toElems(c.elems), toValues(vs)))
      .map((vs) => ({ c, vs, path: text(D.Path(toElems(c.elems), toValues(vs))) }))
      // ServeMux redirects a path with an empty, "." or ".." segment, before any operation sees it.
      .filter((r) => !r.path.split("?")[0].split("/").slice(1).some((seg) => seg === "" || seg === "." || seg === "..")),
  );
  const alphabet = ["p", "p", "=", ";", ".", "/", ",", "%", "%4", "%41", "%2C", "a", "é", "+"];
  const reads = times(6000, () => {
    const v: PathVar = { op: pick(["", "+", ".", "/", ";"] as const), name: "p", explode: random() < 0.5, optional: false, shape: pick(["one", "items", "fields"] as const) };
    const prefix = random() < 0.8 ? text(D.First(toVar(v).dtor_op)) + (v.op === ";" && random() < 0.8 ? "p" + pick(["=", "=", ""]) : "") : "";
    return { v, raw: prefix + times(Math.floor(random() * 7), () => pick(alphabet)).join("") };
  });
  let got: { Paths: unknown[]; Reads: (V | null)[] };

  beforeAll(async () => {
    const { diagnostics, dir } = await generateGoPackage(header + accepted.map(operation).join("\n"), "uris-boundary");
    expect(diagnostics.map((d) => d.message)).toEqual([]);
    const handlers = accepted.map((_, i) => `func (a *app) R${i}(_ context.Context, r R${i}RequestObject) (R${i}ResponseObject, error) {\n\ta.bound = r\n\treturn R${i}204Response{}, nil\n}`);
    writeFileSync(join(dir, "boundary_test.go"), GO.replace("HANDLERS", handlers.join("\n")));
    writeFileSync(join(dir, "input.json"), JSON.stringify({ Paths: requests.map((r) => r.path), Reads: reads.map(({ v, raw }) => ({ Raw: raw, Op: v.op, Name: v.name, Shape: v.shape, Explode: v.explode })) }));
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.ok, r.output).toBe(true);
    got = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
  }, 600_000);

  it("arrive as the client wrote them", () => {
    expect(accepted.length).toBeGreaterThan(120);
    expect(requests.length).toBeGreaterThan(700);
    const wrong = requests.flatMap((r, i) => {
      const want = Object.fromEntries(r.c.vars.map((v, k) => [v.name.toUpperCase().replace("AB", "Ab"), goJson(r.vs[k], v.type)]));
      const same = (a: unknown, b: unknown): boolean => JSON.stringify(sortKeys(a)) === JSON.stringify(sortKeys(b));
      return same(got.Paths[i], want) ? [] : [{ template: r.c.template, path: r.path, want, got: got.Paths[i] }];
    });
    expect(wrong).toEqual([]);
  });

  // The check is sufficient, not necessary: it refuses some templates that could be read in one
  // way, such as `{/a*}{b}` with letters in `a` and digits in `b`. Templates as APIs write them are
  // accepted, and most refusals are confirmed by two choices of values with the same path.
  it("are accepted as APIs write them", () => {
    const v = (name: string, op: UriOp, type: TextType, extra: Partial<Variable> = {}): Variable => ({ op, name, explode: false, optional: false, shape: "one", type, chars: texts[type].chars, ...extra });
    const templates: (PathElem | Variable)[][] = [
      [{ lit: "/users/" }, v("a", "", "string"), { lit: "/repos/" }, v("ab", "", "string")],
      [{ lit: "/files/" }, v("a", "", "string"), { lit: ".json" }],
      [{ lit: "/files/" }, v("a", "", "string"), { lit: "." }, v("ab", "", "format")],
      [{ lit: "/v" }, v("a", "", "uint32"), { lit: "." }, v("ab", "", "uint32"), { lit: "/items" }],
      [{ lit: "/range/" }, v("a", "", "uint32"), { lit: "-" }, v("ab", "", "uint32")],
      [{ lit: "/users/" }, v("a", "", "string"), { lit: ":activate" }],
      [{ lit: "/scopes/" }, v("a", "+", "string"), { lit: "/providers/" }, v("ab", "", "string")],
      [{ lit: "/items" }, v("a", ";", "string"), v("ab", ";", "uint32", { optional: true })],
      [{ lit: "/items/" }, v("a", "", "uint32"), v("ab", ";", "string", { optional: true })],
      [{ lit: "/a" }, v("a", "/", "string"), v("ab", "/", "string", { optional: true })],
      [{ lit: "/a" }, v("a", ".", "string"), { lit: "/b" }, v("ab", "/", "string", { shape: "items", explode: true })],
      [{ lit: "/tags/" }, v("a", "", "string", { shape: "items" }), { lit: "/" }, v("ab", "", "int32")],
    ];
    expect(templates.filter((es) => !planPath(es)).map((es) => es.map((e) => ("lit" in e ? e.lit : `{${e.op}${e.name}}`)).join(""))).toEqual([]);
  });

  it("with required scalars are mostly refused because two choices of values have the same path", () => {
    const scalars = times(600, (i) => randomCase(i, true)).filter((c) => !planPath(c.elems));
    expect(scalars.length).toBeGreaterThan(40);
    const confirmed = scalars.filter((c) => {
      const seen = new Map<string, string>();
      for (let i = 0; i < 6000; i++) {
        const vs = c.vars.map((v) => randomCollisionValue(v, c));
        if (!D.HasValues(toElems(c.elems), toValues(vs))) continue;
        const path = text(D.Path(toElems(c.elems), toValues(vs)));
        const key = JSON.stringify(vs.map((x) => x ?? null));
        if (seen.has(path) && seen.get(path) !== key) return true;
        seen.set(path, key);
      }
      return false;
    });
    // About half: the others can be read in one way, but are refused (see docs/limitations.md).
    expect(confirmed.length / scalars.length).toBeGreaterThan(0.5);
  });

  it("are refused by the emitter", async () => {
    const some = refused.filter((c) => !c.vars.some((v) => v.optional && (v.op === "" || v.op === "+"))).slice(0, 25);
    const { diagnostics } = await generateGoPackage(header + some.map(operation).join("\n"), "uris-refused");
    expect(diagnostics.filter((d) => /cannot be told apart/.test(d.message))).toHaveLength(some.length);
  });

  it("are read as the model reads them, also when no client writes them", () => {
    const wrong = reads.flatMap(({ v, raw }, i) => {
      const r = D.Receive(toVar(v), str(bytes(raw)));
      const want = r.is_None ? null : fromValue(r.dtor_value);
      return JSON.stringify(want) === JSON.stringify(got.Reads[i]) ? [] : [{ v, raw, want, got: got.Reads[i] }];
    });
    expect(wrong.slice(0, 5)).toEqual([]);
    expect(got.Reads.filter((x) => x !== null).length).toBeGreaterThan(1500);
    expect(got.Reads.filter((x) => x === null).length).toBeGreaterThan(1000);
  });
});

/** Values likely to collide: short texts over the characters that separate variables. */
function randomCollisionValue(v: Variable, c: Case): V | undefined {
  // Pieces of the template's own text, which a value must contain to stand for another variable.
  const pieces = c.elems.flatMap((e) => ("lit" in e ? [e.lit, ...e.lit.split("")] : [e.op, "json", "xml", "1", "-1"])).filter((x) => x);
  if (v.optional && random() < 0.4) return undefined;
  const one = (type: TextType): string => {
    if (type === "format") return pick(texts.format.values);
    const chars = type === "uint32" ? ["1", "2"] : type === "int32" ? ["-1", "1"] : ["a", ".", "-", "1", ";", "/", "x", ":", ",", "=", ...pieces];
    return times(pick([1, 1, 2, 3, 4]), () => pick(chars)).join("");
  };
  if (v.shape === "one") return one(v.type);
  if (v.shape === "items") return times(pick([1, 2]), () => one(v.type));
  return times(pick([1, 2]), (): [string, string] => [pick(["a", "ab", "c", "1", "", "a.a"]), one(v.type)]);
}

function sortKeys(x: unknown): unknown {
  if (Array.isArray(x)) return x.map(sortKeys);
  if (x && typeof x === "object") return Object.fromEntries(Object.entries(x).sort(([a], [b]) => (a < b ? -1 : 1)).map(([k, v]) => [k, sortKeys(v)]));
  return x;
}

describe("path variables named like the literal text of the route", () => {
  it("are read from their own segment", async () => {
    const { diagnostics, dir } = await generateGoPackage(
      header + `@route("/users/{users}/tags/{tags}") @get op a(@path users: string, @path tags: string[]): void;\n@route("/files/{+files}") @get op b(@path files: string): void;`,
      "uris-names",
    );
    expect(diagnostics).toEqual([]);
    writeFileSync(
      join(dir, "names_test.go"),
      `package gen

import (
	"context"
	"net/http/httptest"
	"reflect"
	"testing"
)

type app struct{ t *testing.T }

func (a app) A(_ context.Context, r ARequestObject) (AResponseObject, error) {
	if r.Users != "7" || !reflect.DeepEqual(r.Tags, []string{"x,y", "z"}) {
		a.t.Errorf("bound %+v", r)
	}
	return A204Response{}, nil
}

func (a app) B(_ context.Context, r BRequestObject) (BResponseObject, error) {
	if r.Files != "a/b c" {
		a.t.Errorf("bound %+v", r)
	}
	return B204Response{}, nil
}

func TestNames(t *testing.T) {
	for _, p := range []string{"/users/7/tags/x%2Cy,z", "/files/a/b%20c"} {
		rec := httptest.NewRecorder()
		NewHandler(app{t}, ServerOptions{}).ServeHTTP(rec, httptest.NewRequest("GET", p, nil))
		if rec.Code != 204 {
			t.Errorf("%s: %d %s", p, rec.Code, rec.Body)
		}
	}
}
`,
    );
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.ok, r.output).toBe(true);
  }, 300_000);
});

// ---------------------------------------------------------------------------------------- query

describe("query parameters", () => {
  const names = ["a", "b", "c", "d", "e"];
  interface Q {
    readers: QueryReader[];
    literals: string[];
  }
  const randomQuery = (): Q => ({
    literals: random() < 0.3 ? ["fixed"] : [],
    readers: times(pick([1, 2, 2, 3]), (): QueryReader => (random() < 0.3 ? { name: pick(names) } : { fields: names.filter(() => random() < 0.3), rest: pick(["kept", "refused", "ignored", "ignored"] as const) })),
  });
  state = 7;
  const all = times(260, randomQuery);
  const refused = all.filter((q) => sharedNames(q.readers));
  const accepted = all.filter((q) => !sharedNames(q.readers));
  const operation = (q: Q, i: number) => {
    const models = q.readers.map((r, k) => ("name" in r ? "" : `model M${i}_${k} { ${r.fields.map((f) => `${f}?: string;`).join(" ")} ${r.rest === "kept" ? "...Record<string>;" : r.rest === "refused" ? "...Record<never>;" : ""} }`)).join("\n");
    const params = q.readers.map((r, k) => ("name" in r ? `@query(${JSON.stringify(r.name)}) p${k}?: string` : `@query(#{explode: true}) p${k}?: M${i}_${k}`));
    return `${models}\n@route("/q${i}${q.literals.length ? "?fixed=1" : ""}") @get op q${i}(${params.join(", ")}): void;`;
  };

  it("read the names they own, and refuse the others when they are closed", async () => {
    expect(accepted.length).toBeGreaterThan(60);
    const { diagnostics, dir } = await generateGoPackage(header + accepted.map(operation).join("\n"), "uris-query");
    expect(diagnostics.map((d) => d.message)).toEqual([]);
    const queries = accepted.flatMap((q, i) => times(12, () => ({ q, i, keys: [...q.literals, ...[...names, "u", "w"].filter(() => random() < 0.35)] })));
    writeFileSync(join(dir, "input.json"), JSON.stringify(queries.map((x) => `/q${x.i}?` + x.keys.map((k) => `${k}=${k === "fixed" ? "1" : "v"}`).join("&"))));
    const handlers = accepted.map((_, i) => `func (a *app) Q${i}(_ context.Context, r Q${i}RequestObject) (Q${i}ResponseObject, error) {\n\ta.bound = r\n\treturn Q${i}204Response{}, nil\n}`);
    writeFileSync(
      join(dir, "query_test.go"),
      `package gen

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"os"
	"testing"
)

type app struct{ bound any }

${handlers.join("\n")}

func TestQuery(t *testing.T) {
	data, _ := os.ReadFile("input.json")
	var targets []string
	json.Unmarshal(data, &targets)
	out := []any{}
	a := &app{}
	h := NewHandler(a, ServerOptions{})
	for _, target := range targets {
		a.bound = nil
		h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest("GET", target, nil))
		out = append(out, a.bound)
	}
	b, _ := json.Marshal(out)
	os.WriteFile("output.json", b, 0o644)
}
`,
    );
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.ok, r.output).toBe(true);
    const got: (Record<string, unknown> | null)[] = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
    let refusals = 0;
    const wrong = queries.flatMap(({ q, keys }, n) => {
      const rs = toReaders(q.readers);
      const literals = seq(q.literals.map(str));
      const owned = (i: number) => keys.filter((k) => D.Owns(rs, literals, new BigNumber(i), str(k)));
      const bad = q.readers.some((_, i) => keys.some((k) => D.Refuses(rs, literals, new BigNumber(i), str(k))));
      if (bad) refusals++;
      const want = bad ? null : Object.fromEntries(q.readers.map((x, i) => [`P${i}`, !owned(i).length ? null : "name" in x ? "v" : Object.fromEntries(owned(i).map((k) => [k, "v"]))]));
      return JSON.stringify(sortKeys(got[n])) === JSON.stringify(sortKeys(want)) ? [] : [{ q, keys, want, got: got[n] }];
    });
    expect(wrong.slice(0, 3)).toEqual([]);
    expect(refusals).toBeGreaterThan(30);
  }, 600_000);

  it("are refused when two of them read the same name", async () => {
    expect(refused.length).toBeGreaterThan(40);
    const some = refused.slice(0, 20);
    const { diagnostics } = await generateGoPackage(header + some.map(operation).join("\n"), "uris-query-refused");
    expect(diagnostics.filter((d) => /read the same names/.test(d.message))).toHaveLength(some.length);
  });
});

describe("query lists that are not exploded (tsgo.DecodeQueryList)", () => {
  // Raw texts of keys and items: bad escapes, + for a space, escaped commas, ampersands and
  // equals signs, and multi-byte characters (valid UTF-8 only: the string codec refuses the rest).
  const keys = ["a", "b", "%61", "a+b", "a%20b", "%zz", "", "a=b", "%3D"];
  const items = ["x", "", "%2C", "x%2Cy", "+", "%2B", "%zz", "%25", "%C3%A9", "%26", "y%3Dz"];
  // Its own seed, put back after: the cases of the tests above are drawn later, when they run.
  const saved = state;
  state = 11;
  const raws = times(3000, () =>
    times(pick([0, 1, 1, 2, 3]), () => {
      const key = pick(keys);
      return random() < 0.15 ? key : `${key}=${times(pick([1, 1, 2, 3]), () => pick(items)).join(",")}`;
    }).join("&"),
  );
  // Lists written by a client (RFC 6570 {?a}), among the fields of other parameters.
  const texts = ["x", "", ",", "a,b", " ", "+", "%", "&", "=", "é", "x y"];
  const written = times(500, () => {
    const xs = times(pick([1, 2, 3]), () => pick(texts));
    const others = times(pick([0, 1, 2]), () => `${pick(["b", "c", "a%20b"])}=${pick(["1", "x%2Cy", ""])}`);
    const field = text(D.QueryListField(str(bytes("a")), seq(xs.map((x) => str(bytes(x))))));
    const at = Math.floor(random() * (others.length + 1));
    return { xs, raw: [...others.slice(0, at), field, ...others.slice(at)].join("&") };
  });
  state = saved;

  let got: (string[] | "absent" | "error")[];
  beforeAll(async () => {
    const { diagnostics, dir } = await generateGoPackage(`${header}@route("/x") @get op x(): void;`, "uris-query-list");
    expect(diagnostics.map((d) => d.message)).toEqual([]);
    writeFileSync(join(dir, "input.json"), JSON.stringify([...raws, ...written.map((w) => w.raw)]));
    writeFileSync(
      join(dir, "list_test.go"),
      `package gen

import (
	"encoding/json"
	"os"
	"testing"

	"example.com/gen/tsgo"
)

func TestQueryList(t *testing.T) {
	data, _ := os.ReadFile("input.json")
	var raws []string
	json.Unmarshal(data, &raws)
	out := []any{}
	for _, raw := range raws {
		xs, present, err := tsgo.DecodeQueryList(raw, "a", tsgo.StringText)
		switch {
		case err != nil:
			out = append(out, "error")
		case !present:
			out = append(out, "absent")
		default:
			out = append(out, append([]string{}, xs...))
		}
	}
	b, _ := json.Marshal(out)
	os.WriteFile("output.json", b, 0o644)
}
`,
    );
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.ok, r.output).toBe(true);
    got = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
  });

  it("read raw queries as UriSpec.GoReadQueryList says", () => {
    const show = (r: any) => (r.is_LAbsent ? "absent" : r.is_LError ? "error" : list(r.dtor_items).map((x: any) => unbytes(text(x))));
    const wrong = raws.flatMap((raw, i) => {
      const want = show(D.GoReadQueryList(str(bytes(raw)), str(bytes("a"))));
      return JSON.stringify(got[i]) === JSON.stringify(want) ? [] : [`${raw}: Go ${JSON.stringify(got[i])}, model ${JSON.stringify(want)}`];
    });
    expect(wrong.slice(0, 10)).toEqual([]);
    const kinds = new Set(got.slice(0, raws.length).map((g) => (typeof g === "string" ? g : "items")));
    expect([...kinds].sort()).toEqual(["absent", "error", "items"]);
  });

  it("read back every list a client writes (Uris.QueryListReadBack)", () => {
    const wrong = written.flatMap((w, i) => (JSON.stringify(got[raws.length + i]) === JSON.stringify(w.xs) ? [] : [`${w.raw}: Go ${JSON.stringify(got[raws.length + i])}, want ${JSON.stringify(w.xs)}`]));
    expect(wrong.slice(0, 10)).toEqual([]);
  });
});
