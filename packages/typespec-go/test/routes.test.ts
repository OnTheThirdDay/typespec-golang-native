/**
 * The boundary of the verified route planner (verified/RouteSpec.dfy, verified/Routes.dfy).
 *
 * That a plan registers without a panic and selects the right operation is proven, relative to
 * RouteSpec's model of http.ServeMux. These tests compare that model with ServeMux itself:
 *  - Matches, on every path and pattern of up to three segments over a small alphabet;
 *  - Conflict, on every pair of those patterns and of the methods GET, HEAD and POST;
 *  - whole plans: random sets of operations, registered on a ServeMux and sent every request;
 *  - tsgo.MatchesRoute, the test of a plain template in a dispatcher (Server.PathTest), against
 *    Matches on the path ServeMux reads (TemplateSpec.MuxPath), escapes included.
 */
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import dafny from "../src/verified/dafny.generated.js";
import { type PatternSegment, patternOf, planRoutes, type RouteOp, type TemplateSegment } from "../src/verified/routes.js";
import BigNumber from "bignumber.js";
import { generateGoPackage, runGo } from "../src/testing/index.js";

const { _dafny, RouteSpec, Routes, TemplateSpec } = dafny;
const str = (s: string): any => _dafny.Seq.UnicodeFromString(s);

const verb = (v: string): any => (v === "GET" ? RouteSpec.Verb.create_Get() : v === "HEAD" ? RouteSpec.Verb.create_Head() : RouteSpec.Verb.create_Other(str(v)));

const lit = (text: string): TemplateSegment => ({ kind: "literal", text });
const variable: TemplateSegment = { kind: "variable" };
const rest: TemplateSegment = { kind: "rest" };

/** Every sequence of 1 to max elements, the last one from lasts. */
function sequences<T>(inner: T[], lasts: T[], max: number): T[][] {
  let prefixes: T[][] = [[]];
  const out: T[][] = [];
  for (let n = 1; n <= max; n++) {
    out.push(...prefixes.flatMap((p) => lasts.map((x) => [...p, x])));
    prefixes = prefixes.flatMap((p) => inner.map((x) => [...p, x]));
  }
  return out;
}

const templates = sequences([lit("a"), lit("b"), variable], [lit("a"), lit("b"), variable, rest, lit("")], 3);
const paths = sequences(["a", "b", "c"], ["a", "b", "c", ""], 4);

function print(p: PatternSegment[]): string {
  return "/" + p.map((s, i) => (s.kind === "variable" ? `{p${i}}` : s.kind === "rest" ? `{p${i}...}` : s.text || "{$}")).join("/");
}

function dafnyPattern(t: TemplateSegment[]): any {
  return _dafny.Seq.of(
    ...patternOf(t).map((s) => (s.kind === "variable" ? RouteSpec.Seg.create_Wild() : s.kind === "rest" ? RouteSpec.Seg.create_Rest() : RouteSpec.Seg.create_Lit(str(s.text)))),
  );
}

const dafnyPath = (p: string[]): any => _dafny.Seq.of(...p.map(str));

const GO = `package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
)

type server struct {
	Patterns []string
	Requests [][2]string
}

// run registers the patterns and returns, for each request, the index of the pattern ServeMux
// picks (-1: none), or nil when registering panics.
func run(s server) (picked []int) {
	defer func() {
		if recover() != nil {
			picked = nil
		}
	}()
	mux := http.NewServeMux()
	last := -1
	for i, p := range s.Patterns {
		mux.HandleFunc(p, func(http.ResponseWriter, *http.Request) { last = i })
	}
	picked = []int{}
	for _, r := range s.Requests {
		last = -1
		mux.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(r[0], r[1], nil))
		picked = append(picked, last)
	}
	return picked
}

func main() {
	var servers []server
	if err := json.NewDecoder(os.Stdin).Decode(&servers); err != nil {
		panic(err)
	}
	out := make([][]int, len(servers))
	for i, s := range servers {
		out[i] = run(s)
	}
	b, err := json.Marshal(out)
	if err != nil {
		panic(err)
	}
	fmt.Println(string(b))
}
`;

/** Runs the servers with Go: the picked pattern of each request, or null for a panic. */
function serveMux(servers: { Patterns: string[]; Requests: [string, string][] }[]): (number[] | null)[] {
  const dir = join(import.meta.dirname, ".tmp", "routes-servemux");
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "main.go"), GO);
  writeFileSync(join(dir, "go.mod"), "module example.com/routes\n\ngo 1.24\n");
  const out = execFileSync("go", ["run", "."], { cwd: dir, input: JSON.stringify(servers), encoding: "utf8", maxBuffer: 1 << 28, env: { ...process.env, GOWORK: "off" } });
  return JSON.parse(out);
}

/** A small deterministic generator (the tests must not depend on chance). */
function random(seed: number): (n: number) => number {
  let x = seed;
  return (n) => {
    x = (Math.imul(x, 1103515245) + 12345) & 0x7fffffff;
    return (x >>> 8) % n;
  };
}

describe("the model of http.ServeMux", () => {
  it("matches the paths ServeMux matches", () => {
    const requests = paths.map((p): [string, string] => ["GET", "/" + p.join("/")]);
    const got = serveMux(templates.map((t) => ({ Patterns: ["GET " + print(patternOf(t))], Requests: requests })));
    const wrong: string[] = [];
    templates.forEach((t, i) => {
      const pattern = dafnyPattern(t);
      paths.forEach((p, j) => {
        const want = RouteSpec.__default.Matches(pattern, dafnyPath(p));
        if ((got[i]![j] === 0) !== want) wrong.push(`${print(patternOf(t))} on ${requests[j][1]}: model ${want}`);
      });
    });
    expect(wrong).toEqual([]);
  });

  it("conflicts where ServeMux panics", () => {
    const pairs: { a: TemplateSegment[]; b: TemplateSegment[]; va: string; vb: string }[] = [];
    for (const [va, vb] of [["GET", "GET"], ["GET", "HEAD"], ["GET", "POST"]]) {
      for (const a of templates) for (const b of templates) pairs.push({ a, b, va, vb });
    }
    const got = serveMux(pairs.map(({ a, b, va, vb }) => ({ Patterns: [`${va} ${print(patternOf(a))}`, `${vb} ${print(patternOf(b))}`], Requests: [] })));
    const answers = RouteSpec.__default.VerbAnswers;
    const wrong: string[] = [];
    pairs.forEach(({ a, b, va, vb }, i) => {
      const [p, q] = [dafnyPattern(a), dafnyPattern(b)];
      const common = (answers(verb(va), verb(vb)) || answers(verb(vb), verb(va))) && Routes.__default.Overlap(p, q);
      const subsumes = (v: string, x: any, w: string, y: any) => answers(verb(v), verb(w)) && Routes.__default.Covers(x, y);
      const conflict = common && subsumes(va, p, vb, q) === subsumes(vb, q, va, p);
      if ((got[i] === null) !== conflict) wrong.push(`${va} ${print(patternOf(a))} and ${vb} ${print(patternOf(b))}: model ${conflict}`);
    });
    expect(wrong).toEqual([]);
  });

  it("serves random plans as specified", () => {
    const rnd = random(42);
    const verbs = ["GET", "GET", "HEAD", "POST"];
    const requests = ["GET", "HEAD", "POST"].flatMap((m) => paths.map((p) => ({ m, p })));
    const sets = Array.from({ length: 400 }, () =>
      Array.from({ length: 2 + rnd(6) }, (): RouteOp => ({ verb: verbs[rnd(verbs.length)], template: templates[rnd(templates.length)], conditions: 0 })),
    );
    const plans = sets.map((ops) => planRoutes(ops)!);
    const got = serveMux(
      plans.map((plan) => ({ Patterns: plan.map((r) => `${r.verb} ${print(r.pattern)}`), Requests: requests.map(({ m, p }): [string, string] => [m, "/" + p.join("/")]) })),
    );
    const wrong: string[] = [];
    let answered = 0;
    sets.forEach((ops, i) => {
      const dops = _dafny.Seq.of(...ops.map((o) => RouteSpec.Op.create_Op(verb(o.verb), _dafny.Seq.of(...o.template.map(dafnySegment)), new BigNumber(0))));
      const describeSet = () => ops.map((o) => `${o.verb} ${print(patternOf(o.template))}`).join(", ");
      if (got[i] === null) return void wrong.push(`${describeSet()}: registering panics`);
      requests.forEach(({ m, p }, j) => {
        const accepts = ops.map((o) => RouteSpec.__default.Matches(dafnyPattern(o.template), dafnyPath(p)));
        const req = RouteSpec.Request.create_Request(verb(m), dafnyPath(p));
        // The specification, read off RouteSpec: the candidate preferred to every other one.
        const candidates = ops.map((_, k) => k).filter((k) => accepts[k] && RouteSpec.__default.VerbAnswers(verb(ops[k].verb), verb(m)));
        const want = candidates.find((k) => candidates.every((x) => x === k || RouteSpec.__default.Preferred(dops, req, new BigNumber(k), new BigNumber(x))));
        const picked = got[i]![j];
        const ran = picked < 0 ? undefined : plans[i][picked].ops.find((k) => accepts[k]);
        if (want !== undefined) answered++;
        if (ran !== want) wrong.push(`${describeSet()}: ${m} /${p.join("/")} runs ${ran}, want ${want}`);
      });
    });
    expect(wrong).toEqual([]);
    expect(answered).toBeGreaterThan(10_000); // the sets overlap enough to mean something
  });
});

function dafnySegment(s: TemplateSegment): any {
  switch (s.kind) {
    case "literal":
      return RouteSpec.TSeg.create_TLit(str(s.text));
    case "variable":
      return RouteSpec.TSeg.create_TVar();
    case "rest":
      return RouteSpec.TSeg.create_TRest();
    case "mixed":
      return RouteSpec.TSeg.create_TMixed(new BigNumber(s.literals), s.spans);
  }
}

describe("the planner, through the glue", () => {
  const mixed = (literals: number, spans = false): TemplateSegment => ({ kind: "mixed", literals, spans });
  const op = (verb: string, template: TemplateSegment[], conditions = 0): RouteOp => ({ verb, template, conditions });

  it("registers independent routes directly", () => {
    expect(planRoutes([op("GET", [lit("a"), variable]), op("GET", [lit("a"), lit("b")]), op("POST", [lit("a"), variable])])).toEqual([
      { verb: "GET", pattern: [lit("a"), variable], ops: [0], direct: true },
      { verb: "GET", pattern: [lit("a"), lit("b")], ops: [1], direct: true },
      { verb: "POST", pattern: [lit("a"), variable], ops: [2], direct: true },
    ]);
  });

  it("converts mixed segments and conditions", () => {
    expect(planRoutes([op("GET", [lit("é"), variable]), op("GET", [lit("é"), mixed(5)]), op("GET", [lit("é"), variable], 1)])).toEqual([
      { verb: "GET", pattern: [lit("é"), variable], ops: [1, 2, 0], direct: false },
      { verb: "GET", pattern: [lit("é"), rest], ops: [1], direct: false },
    ]);
  });

  it("plans large services", () => {
    const ops = Array.from({ length: 1500 }, (_, i) => op("GET", [lit(`r${i >> 1}`), i & 1 ? variable : lit("list")]));
    expect(planRoutes(ops)).toHaveLength(1500);
  });
});

const MATCHES_GO = `package gen

import (
	"encoding/json"
	"os"
	"strings"
	"testing"

	"example.com/gen/tsgo"
)

func TestMatchesRoute(t *testing.T) {
	var in struct{ Patterns, Paths []string }
	b, err := os.ReadFile("input.json")
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(b, &in); err != nil {
		t.Fatal(err)
	}
	out := make([]string, len(in.Patterns))
	for i, p := range in.Patterns {
		var sb strings.Builder
		for _, path := range in.Paths {
			if tsgo.MatchesRoute(path, p) {
				sb.WriteByte('1')
			} else {
				sb.WriteByte('0')
			}
		}
		out[i] = sb.String()
	}
	b, _ = json.Marshal(out)
	if err := os.WriteFile("output.json", b, 0o644); err != nil {
		t.Fatal(err)
	}
}
`;

describe("tsgo.MatchesRoute", () => {
  it("matches as RouteSpec.Matches on the path ServeMux reads", async () => {
    // Literal texts as ServeMux compares them (bytes), with their escaped form in the pattern.
    const escaped: Record<string, string> = { a: "a", b: "b", "a b": "a%20b", "\u00c3\u00a9": "%C3%A9" };
    const lits = Object.keys(escaped).map(lit);
    const ts = sequences([...lits, variable], [...lits, variable, rest, lit("")], 3);
    // As GoServerGenerator.muxPath prints them.
    const mux = (t: TemplateSegment[]): string => {
      let n = 0;
      const p = patternOf(t);
      return "/" + p.map((s, i) => (s.kind === "variable" ? `{p${n++}}` : s.kind === "rest" ? `{p${n++}...}` : s.text === "" && i === p.length - 1 ? "{$}" : escaped[s.text])).join("/");
    };
    const segs = ["a", "%61", "b", "c", "", "a%20b", "%C3%A9", "%c3%a9", "%25", "%zz"];
    const raws = sequences(segs, segs, 3).map((p) => "/" + p.join("/"));
    const { diagnostics, dir } = await generateGoPackage(`import "@typespec/http";\nusing Http;\n@service namespace S;\n@route("/x") op x(): void;\n`, "matchesroute");
    expect(diagnostics.filter((d) => d.severity === "error").map((d) => d.message)).toEqual([]);
    writeFileSync(join(dir, "input.json"), JSON.stringify({ Patterns: ts.map(mux), Paths: raws }));
    writeFileSync(join(dir, "matches_test.go"), MATCHES_GO);
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toMatch(/^ok/m);
    const out: string[] = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
    const read = raws.map((raw) => TemplateSpec.__default.MuxPath(str(raw)));
    const problems: string[] = [];
    let compared = 0;
    ts.forEach((t, i) => {
      const pattern = dafnyPattern(t);
      raws.forEach((raw, k) => {
        if (read[k].is_None) return;
        compared++;
        const want = RouteSpec.__default.Matches(pattern, read[k].dtor_value);
        if ((out[i][k] === "1") !== want) problems.push(`${mux(t)} ${raw}: Go ${out[i][k] === "1"}, model ${want}`);
      });
    });
    expect(problems.slice(0, 20)).toEqual([]);
    expect(compared).toBeGreaterThan(100_000);
  }, 300_000);
});
