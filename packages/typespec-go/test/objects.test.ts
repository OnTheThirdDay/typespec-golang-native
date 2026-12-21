/**
 * The boundary of the verified object codecs (verified/ObjectSpec.dfy, verified/Objects.dfy).
 *
 * That generated UnmarshalJSON methods give exactly the value the JSON means, and that writing
 * keeps it, is proven relative to a model of the runtime. This test generates random models,
 * decodes random JSON with them, also JSON with missing, repeated, null, undeclared and mistyped
 * members, and compares what Go accepts and writes back with ObjectSpec.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import BigNumber from "bignumber.js";
import { beforeAll, describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";
import dafny from "../src/verified/dafny.generated.js";

const { _dafny, Spec, UnionSpec: U, ObjectSpec: S, Objects } = dafny;

type T = { k: "int" | "text" } | { k: "named"; d: number } | { k: "items" | "entries" | "orNull"; of: T };
interface P {
  name: string;
  json: string;
  optional: boolean;
  content: T | "never" | { literal: string };
  /** Only visible when reading: not part of the type of request bodies. */
  invisible: boolean;
}
type D = { k: "list"; of: T } | { k: "model"; props: P[]; extra: "open" | "closed" | T };

// ------------------------------------------------------------------------------------------- JSON

/** JSON that keeps the order and the repetition of members. */
type J = null | number | string | { a: J[] } | { o: [string, J][] };

function jsonText(j: J): string {
  if (j === null || typeof j !== "object") return JSON.stringify(j);
  if ("a" in j) return `[${j.a.map(jsonText).join(",")}]`;
  return `{${j.o.map(([k, v]) => `${JSON.stringify(k)}:${jsonText(v)}`).join(",")}}`;
}

const nat = (n: number) => new BigNumber(n);
const str = (s: string) => _dafny.Seq.UnicodeFromString(s);
const seq = (xs: any[]) => _dafny.Seq.of(...xs);
const list = (s: any): any[] => [...s.Elements];
const some = (x: any) => Spec.Option.create_Some(x);
const none = Spec.Option.create_None();

function toDafny(j: J): any {
  const X = U.Json;
  if (j === null) return X.create_JNull();
  if (typeof j === "number") return X.create_JNumber(new _dafny.BigRational(nat(j)));
  if (typeof j === "string") return X.create_JString(str(j));
  if ("a" in j) return X.create_JArray(seq(j.a.map(toDafny)));
  return X.create_JObject(seq(j.o.map(([k, v]) => _dafny.Tuple.of(str(k), toDafny(v)))));
}

function fromDafny(j: any): J {
  if (j.is_JNull) return null;
  if (j.is_JNumber) return Number(j.dtor_r.num.toString()) / Number(j.dtor_r.den.toString());
  if (j.is_JString) return j.dtor_s.toVerbatimString(false);
  if (j.is_JArray) return { a: list(j.dtor_items).map(fromDafny) };
  return { o: list(j.dtor_members).map((m): [string, J] => [m[0].toVerbatimString(false), fromDafny(m[1])]) };
}

// ----------------------------------------------------------------------------------- random models

let state = 7;
const rnd = (n: number): number => {
  state = (Math.imul(state, 1103515245) + 12345) >>> 0;
  return (state >>> 8) % n;
};
const chance = (percent: number): boolean => rnd(100) < percent;

const COUNT = 4; // declarations per group
const GROUPS = 60;

/** A type that only contains declarations from `from` on, or also others in collections (`loops`). */
function randomType(from: number, boxed: boolean, loops = true, depth = 0): T {
  const low = boxed ? 0 : from;
  const pick = rnd(depth > 1 ? 5 : 9);
  if (pick < 1) return { k: "text" };
  if (pick < 2) return { k: "int" };
  if (pick < 5) return low < COUNT ? { k: "named", d: low + rnd(COUNT - low) } : { k: "int" };
  if (pick < 6) return { k: "items", of: randomType(from, loops, loops, depth + 1) };
  if (pick < 7) return { k: "entries", of: randomType(from, loops, loops, depth + 1) };
  const of = randomType(from, boxed, loops, depth + 1);
  return of.k === "orNull" ? of : { k: "orNull", of };
}

function randomGroup(): D[] {
  return Array.from({ length: COUNT }, (_, i): D => {
    if (i > 0 && chance(15)) return { k: "list", of: randomType(i + 1, false, false) };
    const props = Array.from({ length: 1 + rnd(5) }, (_, n): P => {
      const name = "p" + n;
      const json = chance(25) ? `wire-${n}` : name;
      const special = rnd(10);
      if (special === 0) return { name, json, optional: true, content: "never", invisible: false };
      if (special === 1) return { name, json, optional: false, content: { literal: "c" + n }, invisible: false };
      const optional = chance(60);
      return { name, json, optional, content: randomType(i + 1, optional), invisible: chance(12) };
    });
    // @typespec/http never returns for a body whose additional properties contain the body itself.
    return { k: "model", props, extra: chance(40) ? "open" : chance(30) ? "closed" : randomType(i + 1, false, false) };
  });
}

const groups = Array.from({ length: GROUPS }, randomGroup);

function typeText(g: number, t: T): string {
  switch (t.k) {
    case "int":
      return "int32";
    case "text":
      return "string";
    case "named":
      return `G${g}D${t.d}`;
    case "items":
      return `(${typeText(g, t.of)})[]`;
    case "entries":
      return `Record<${typeText(g, t.of)}>`;
    case "orNull":
      return `${typeText(g, t.of)} | null`;
  }
}

function spec(): string {
  const models = groups.flatMap((ds, g) =>
    ds.map((d, i) => {
      if (d.k === "list") return `model G${g}D${i} is Array<${typeText(g, d.of)}>;`;
      const props = d.props.map((p) => {
        const type = p.content === "never" ? "never" : "literal" in p.content ? JSON.stringify(p.content.literal) : typeText(g, p.content as T);
        const encoded = p.json === p.name ? "" : `@encodedName("application/json", ${JSON.stringify(p.json)}) `;
        return `  ${p.invisible ? "@visibility(Lifecycle.Read) " : ""}${encoded}${p.name}${p.optional ? "?" : ""}: ${type};`;
      });
      if (d.extra === "closed") props.push("  ...Record<never>;");
      else if (d.extra !== "open") props.push(`  ...Record<${typeText(g, d.extra)}>;`);
      return `model G${g}D${i} {\n${props.join("\n")}\n}\n@route("/g${g}d${i}") @post op g${g}d${i}(@body body: G${g}D${i}): void;`;
    }),
  );
  return `import "@typespec/http";\nusing Http;\n@service namespace S;\n${models.join("\n")}\n`;
}

// ------------------------------------------------------------------------------------------ Dafny

const INT = 0;
const TEXT = 1;
const LITERAL = 2;

function type(t: T): any {
  const X = S.Type;
  switch (t.k) {
    case "int":
      return X.create_Leaf(nat(INT));
    case "text":
      return X.create_Leaf(nat(TEXT));
    case "named":
      return X.create_Named(nat(t.d));
    case "items":
      return X.create_Items(type(t.of));
    case "entries":
      return X.create_Entries(type(t.of));
    case "orNull":
      return X.create_OrNull(type(t.of));
  }
}

/** Leaf values: the numbers, and the texts as numbers. */
const texts: string[] = [];
const idOf = (s: string): number => (texts.includes(s) ? texts.indexOf(s) : texts.push(s) - 1);
const atom = (n: number) => S.Val.create_Atom(nat(n));

const env = S.Env.create_Env(
  (codec: any, j: any) => {
    const v = fromDafny(j);
    if (codec.toNumber() === INT) return typeof v === "number" && Number.isInteger(v) ? some(atom(v)) : none;
    return typeof v === "string" ? some(atom(idOf(v))) : none;
  },
  (codec: any, v: any) => some(toDafny(codec.toNumber() === INT ? v.dtor_id.toNumber() : texts[v.dtor_id.toNumber()])),
  (es: any) => seq(list(es).sort((a, b) => (a[0].toVerbatimString(false) < b[0].toVerbatimString(false) ? -1 : 1))),
);

function decls(ds: D[]): any {
  return seq(
    ds.map((d) => {
      if (d.k === "list") return S.Decl.create_List(type(d.of));
      const props = d.props
        .filter((p) => !p.invisible)
        .map((p) => {
          const content =
            p.content === "never" ? S.Content.create_Never()
            : "literal" in p.content ? S.Content.create_Constant(nat(LITERAL), atom(idOf(p.content.literal)))
            : S.Content.create_Holds(type(p.content as T));
          return S.Prop.create_Prop(str(p.json), p.optional, false, content);
        });
      const extra = d.extra === "open" ? S.Extra.create_Dropped() : d.extra === "closed" ? S.Extra.create_Refused() : S.Extra.create_Kept(type(d.extra));
      return S.Decl.create_Object(seq(props), extra, seq(d.props.filter((p) => p.invisible).map((p) => str(p.json))));
    }),
  );
}

// ------------------------------------------------------------------------------------ random JSON

/** JSON of a type, with a defect now and then. */
function randomJson(ds: D[], t: T, depth: number): J {
  if (chance(3)) return [null, 5, "odd", { a: [] }, { o: [] }][rnd(5)] as J;
  switch (t.k) {
    case "int":
      return rnd(50);
    case "text":
      return "t" + rnd(5);
    case "orNull":
      return depth > 4 || chance(35) ? null : randomJson(ds, t.of, depth + 1);
    case "items":
      return { a: Array.from({ length: depth > 3 ? 0 : rnd(3) }, () => randomJson(ds, t.of, depth + 1)) };
    case "entries":
      return { o: Array.from({ length: depth > 3 ? 0 : rnd(3) }, (_, i) => [(chance(5) ? "k0" : "k" + (9 - i)) as string, randomJson(ds, t.of, depth + 1)]) };
    case "named":
      return randomOf(ds, t.d, depth + 1);
  }
}

function randomOf(ds: D[], i: number, depth: number): J {
  const d = ds[i];
  if (d.k === "list") return randomJson(ds, { k: "items", of: d.of }, depth);
  const o: [string, J][] = [];
  for (const p of d.props) {
    const here = p.content === "never" || p.invisible ? chance(8) : p.optional ? depth <= 4 && chance(50) : !chance(2);
    if (!here) continue;
    const value = p.content === "never" ? 1 : "literal" in p.content ? (chance(95) ? p.content.literal : "other") : randomJson(ds, p.content as T, depth);
    o.push([p.json, value]);
    if (chance(1)) o.push([p.json, value]);
  }
  if (depth <= 4 && (d.extra === "closed" ? chance(6) : chance(40))) {
    for (const k of ["z", "x", "p0", "wire-1"].slice(rnd(4))) {
      if (!o.some(([name]) => name === k) && (k.length === 1 || chance(20))) o.push([k, typeof d.extra === "object" ? randomJson(ds, d.extra, depth) : 1]);
    }
  }
  return { o: o.sort(() => rnd(3) - 1) };
}

// ------------------------------------------------------------------------------------------- tests

/** Whether the Go type of request bodies differs from the declared model. */
function hasInvisible(ds: D[], i: number, seen = new Set<number>()): boolean {
  if (seen.has(i)) return false;
  seen.add(i);
  const visit = (t: T): boolean => (t.k === "named" ? hasInvisible(ds, t.d, seen) : "of" in t && visit(t.of));
  const d = ds[i];
  if (d.k === "list") return visit(d.of);
  return d.props.some((p) => p.invisible) || d.props.some((p) => typeof p.content === "object" && "k" in p.content && visit(p.content)) || (typeof d.extra === "object" && visit(d.extra));
}

const models = groups.flatMap((ds, g) => ds.flatMap((d, i) => (d.k === "model" ? [{ ds, i, go: `G${g}D${i}${hasInvisible(ds, i) ? "Create" : ""}` }] : [])));

const GO = `package gen

import (
	"encoding/json"
	"os"
	"testing"
)

func again[T any](data []byte) string {
	var x T
	if err := json.Unmarshal(data, &x); err != nil {
		return "refused"
	}
	out, err := any(x).(json.Marshaler).MarshalJSON()
	if err != nil {
		return "not written: " + err.Error()
	}
	return string(out)
}

var types = map[string]func([]byte) string{
${models.map((m) => `	"${m.go}": again[${m.go}],`).join("\n")}
}

func TestBoundary(t *testing.T) {
	data, err := os.ReadFile("input.json")
	if err != nil {
		t.Fatal(err)
	}
	var rows [][2]string
	if err := json.Unmarshal(data, &rows); err != nil {
		t.Fatal(err)
	}
	out := make([]string, len(rows))
	for i, r := range rows {
		out[i] = types[r[0]]([]byte(r[1]))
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

describe("the JSON of models against the specification", () => {
  const rows = models.flatMap((m) => Array.from({ length: 40 }, () => ({ ...m, json: randomOf(m.ds, m.i, 0) })));
  let got: string[];

  beforeAll(async () => {
    const { diagnostics, dir } = await generateGoPackage(spec(), "objects-boundary", { "invisible-properties": "ignore" });
    expect(diagnostics.map((d) => d.message)).toEqual([]);
    writeFileSync(join(dir, "boundary_test.go"), GO);
    writeFileSync(join(dir, "input.json"), JSON.stringify(rows.map((r) => [r.go, jsonText(r.json)])));
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toContain("ok");
    got = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
  });

  it("accepts the same JSON and writes back what the model writes", () => {
    const generated = new Map(groups.map((ds) => [ds, { ds: decls(ds), gen: Objects.__default.Gen(decls(ds), false) }]));
    let refused = 0;
    rows.forEach(({ ds, i, go, json }, n) => {
      const m = generated.get(ds)!;
      const v = S.__default.DeclMeaning(m.ds, env, m.ds.Elements[i], toDafny(json));
      let want = "refused";
      if (v.is_Some) {
        const back = S.__default.Marshal(m.gen, env, m.gen.Elements[i], v.dtor_value);
        expect(back.is_Some).toBe(true);
        want = jsonText(fromDafny(back.dtor_value));
      } else refused++;
      expect(got[n], `${go} ${jsonText(json)}`).toBe(want);
    });
    expect(refused).toBeGreaterThan(rows.length / 20);
    expect(refused).toBeLessThan(rows.length / 2);
  });
});

describe("names of additional properties", () => {
  it("cannot be those of declared, forbidden or invisible properties", async () => {
    const { diagnostics, dir } = await generateGoPackage(
      `import "@typespec/http";
using Http;
@service namespace S;
model W { @visibility(Lifecycle.Read) id: string; @encodedName("application/json", "n") name: string; gone?: never; ...Record<string>; }
@route("/w") @post op c(@body w: W): void;
`,
      "objects-names",
      { "invisible-properties": "ignore" },
    );
    expect(diagnostics.map((d) => d.message)).toEqual([]);
    writeFileSync(
      join(dir, "names_test.go"),
      `package gen

import "testing"

func TestNames(t *testing.T) {
	for name, good := range map[string]bool{"id": false, "n": false, "gone": false, "name": true, "other": true} {
		w := WCreate{Name: "x", AdditionalProperties: map[string]string{name: "y"}}
		if _, err := w.MarshalJSON(); (err == nil) != good {
			t.Errorf("MarshalJSON with %q: %v", name, err)
		}
		if err := w.Validate(); (err == nil) != good {
			t.Errorf("Validate with %q: %v", name, err)
		}
	}
}
`,
    );
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toContain("ok");
  });
});

describe("the model of JSON Merge Patch", () => {
  // RFC 7396, appendix A: original, patch, result.
  const cases: [string, string, string][] = [
    ['{"a":"b"}', '{"a":"c"}', '{"a":"c"}'],
    ['{"a":"b"}', '{"b":"c"}', '{"a":"b","b":"c"}'],
    ['{"a":"b"}', '{"a":null}', "{}"],
    ['{"a":"b","b":"c"}', '{"a":null}', '{"b":"c"}'],
    ['{"a":["b"]}', '{"a":"c"}', '{"a":"c"}'],
    ['{"a":"c"}', '{"a":["b"]}', '{"a":["b"]}'],
    ['{"a":{"b":"c"}}', '{"a":{"b":"d","c":null}}', '{"a":{"b":"d"}}'],
    ['{"a":[{"b":"c"}]}', '{"a":[1]}', '{"a":[1]}'],
    ['["a","b"]', '["c","d"]', '["c","d"]'],
    ['{"a":"b"}', '["c"]', '["c"]'],
    ['{"a":"foo"}', "null", "null"],
    ['{"a":"foo"}', '"bar"', '"bar"'],
    ['{"e":null}', '{"a":1}', '{"e":null,"a":1}'],
    ["[1,2]", '{"a":"b","c":null}', '{"a":"b"}'],
    ["{}", '{"a":{"bb":{"ccc":null}}}', '{"a":{"bb":{}}}'],
  ];
  const parse = (x: any): J => (Array.isArray(x) ? { a: x.map(parse) } : x && typeof x === "object" ? { o: Object.entries(x).map(([k, v]) => [k, parse(v)]) } : x);

  it.each(cases)("%s patched with %s", (target, patch, want) => {
    const r = S.__default.Patched(some(toDafny(parse(JSON.parse(target)))), toDafny(parse(JSON.parse(patch))));
    expect(JSON.parse(jsonText(fromDafny(r)))).toEqual(JSON.parse(want));
  });
});
