/**
 * The boundary of the verified validation (verified/ValidateSpec.dfy, verified/Validate.dfy).
 *
 * That the generated statements report the specified findings is proven, relative to the model
 * of those statements. This test compares the specification (ValidateSpec.DeclFindings) with
 * what generated Go really reports, for random types and random values: every violation, its
 * path, and the order. It covers what the proofs trust: how the emitter describes types to the
 * core (src/validation.ts), how it prints the statements, and the runtime's Validator.
 */
import { writeFileSync } from "node:fs";
import { join } from "node:path";
import BigNumber from "bignumber.js";
import { describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";
import dafny from "../src/verified/dafny.generated.js";

const { _dafny, Spec, ValidateSpec: V, Validate } = dafny;
const seq = (xs: any[]): any => _dafny.Seq.of(...xs);
const str = (s: string): any => _dafny.Seq.UnicodeFromString(s);
const nat = (n: number): any => new BigNumber(n);
const some = (x: any): any => Spec.Option.create_Some(x);
const none = Spec.Option.create_None();

/** Deterministic random numbers (mulberry32). */
function random(seed: number): (n: number) => number {
  return (n) => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return Math.floor((((t ^ (t >>> 14)) >>> 0) / 4294967296) * n);
  };
}

type T = { k: "string" } | { k: "array" | "record" | "null"; of: T } | { k: "ref"; name: string };
interface Prop {
  name: string;
  optional: boolean;
  /** @minLength of the property (string types only). */
  min?: number;
  type: T;
}
type Declared =
  | { k: "scalar"; min?: number }
  | { k: "list"; of: T; minItems?: number }
  | { k: "model"; props: Prop[]; additional?: T }
  | { k: "union"; envelope: boolean; variants: string[] };

const UNIONS = ["U0", "U1"];
const LISTS = ["L0", "L1"];
const SCALARS = ["S0", "S1"];

/** A random set of declarations (S0 and L0 always constrained), recursive through optional properties, arrays and records. */
function declarations(rnd: (n: number) => number): Map<string, Declared> {
  const models = Array.from({ length: 5 }, (_, i) => `M${i}`);
  const any = [...models, ...UNIONS, ...LISTS, ...SCALARS];
  const type = (depth: number, names: string[]): T => {
    const r = rnd(depth ? 8 : 4);
    if (r < 1 || !names.length) return { k: "string" };
    if (r < 4) return { k: "ref", name: names[rnd(names.length)] };
    // What is inside a collection can be empty, so it can refer to any declaration.
    if (r < 6) return { k: "array", of: type(depth - 1, any) };
    if (r < 7) return { k: "record", of: type(depth - 1, any) };
    const inner = type(depth - 1, any);
    return inner.k === "null" ? inner : { k: "null", of: inner };
  };
  const out = new Map<string, Declared>();
  for (const s of SCALARS) out.set(s, { k: "scalar", min: s === "S0" ? 2 : rnd(3) ? rnd(3) : undefined });
  for (const l of LISTS) out.set(l, { k: "list", of: type(2, any), minItems: l === "L0" ? 1 : rnd(2) ? rnd(3) : undefined });
  models.forEach((m, i) => {
    const props = Array.from({ length: rnd(5) }, (_, j): Prop => {
      const optional = rnd(2) === 0;
      const t = type(2, optional ? any : [...models.slice(0, i), ...LISTS, ...SCALARS]);
      const core = t.k === "null" ? t.of : t;
      const text = core.k === "string" || (core.k === "ref" && core.name.startsWith("S"));
      return { name: `p${j}`, optional, type: t, min: text && rnd(2) ? 1 + rnd(3) : undefined };
    });
    out.set(m, { k: "model", props, additional: rnd(3) ? undefined : type(1, any) });
  });
  UNIONS.forEach((u, i) => out.set(u, { k: "union", envelope: i === 0, variants: [models[rnd(5)], models[rnd(5)]] }));
  // Fields of the same Go type with different checks: a check printed for the wrong field shows.
  const str: T = { k: "string" };
  out.set("P", {
    k: "model",
    props: [
      { name: "p0", optional: false, type: str, min: 2 },
      { name: "p1", optional: false, type: str },
      { name: "p2", optional: true, type: str },
      { name: "p3", optional: true, type: str, min: 3 },
    ],
  });
  return out;
}

// ------------------------------------------------------------------------------ TypeSpec

const propertyText = (p: Prop) => `${p.min === undefined ? "" : `@minLength(${p.min}) `}${p.name}${p.optional ? "?" : ""}: ${typeText(p.type)};`;

function typeText(t: T): string {
  switch (t.k) {
    case "string":
      return "string";
    case "array":
      return `Array<${typeText(t.of)}>`;
    case "record":
      return `Record<${typeText(t.of)}>`;
    case "null":
      return `${typeText(t.of)} | null`;
    case "ref":
      return t.name;
  }
}

function typespec(ds: Map<string, Declared>): string {
  const out: string[] = [];
  for (const [name, d] of ds) {
    if (d.k === "scalar") out.push(`${d.min === undefined ? "" : `@minLength(${d.min}) `}scalar ${name} extends string;`);
    if (d.k === "list") out.push(`${d.minItems === undefined ? "" : `@minItems(${d.minItems}) `}model ${name} is Array<${typeText(d.of)}>;`);
    if (d.k === "model") out.push(`model ${name} { ${d.props.map(propertyText).join(" ")} ${d.additional ? `...Record<${typeText(d.additional)}>;` : ""} }`);
    if (d.k === "union") out.push(`@discriminated(#{ envelope: "object" }) union ${name} { a: ${d.variants[0]}, b: ${d.variants[1]} }`);
  }
  // Every declaration is used, so that it is generated.
  return out.join("\n") + `\nmodel All { ${[...ds.keys()].map((n) => `${n.toLowerCase()}?: ${n};`).join(" ")} }\n`;
}

// ------------------------------------------------------------------------------ specification

/** The declarations in Dafny, with the minimum each site checks. */
function specification(ds: Map<string, Declared>): { decls: any; names: string[]; mins: number[] } {
  const names = [...ds.keys()];
  const mins: number[] = [];
  const checked = (min: number | undefined, s: any) => (min === undefined ? s : V.Shape.create_Checked(nat(mins.push(min) - 1), s));
  const shape = (t: T): any => {
    switch (t.k) {
      case "string":
        return V.Shape.create_Unchecked();
      case "array":
        return V.Shape.create_Items(shape(t.of));
      case "record":
        return V.Shape.create_Entries(shape(t.of));
      case "null":
        return V.Shape.create_OrNull(shape(t.of));
      case "ref":
        return V.Shape.create_Named(nat(names.indexOf(t.name)));
    }
  };
  const member = (p: Prop) => {
    const s = p.type.k === "null" ? V.Shape.create_OrNull(checked(p.min, shape(p.type.of))) : checked(p.min, shape(p.type));
    return V.Member.create_Member(V.Step.create_Key(str(p.name)), p.optional, s);
  };
  const body = (d: Declared): any => {
    switch (d.k) {
      case "scalar":
        return V.Body.create_Alias(checked(d.min, V.Shape.create_Unchecked()));
      case "list":
        return V.Body.create_Alias(checked(d.minItems, V.Shape.create_Items(shape(d.of))));
      case "model":
        return V.Body.create_Object(seq(d.props.map(member)), seq(d.props.map((p) => str(p.name))), d.additional ? some(shape(d.additional)) : none);
      case "union":
        return V.Body.create_Union(seq(d.variants.map((n) => V.Variant.create_Variant(shape({ k: "ref", name: n }), seq([])))), seq([V.Step.create_Key(str("value"))]));
    }
  };
  const decls = seq([...ds.values()].map((d) => V.Decl.create_Decl(body(d), seq([]))));
  return { decls, names, mins };
}

// ------------------------------------------------------------------------------ values

/** A random value of a type as JSON text and as a ValidateSpec.Val; atoms hold string lengths. */
function value(ds: Map<string, Declared>, rnd: (n: number) => number, t: T, depth: number): { json: string; val: any } {
  const items = (of: T) => Array.from({ length: depth > 0 ? rnd(3) : 0 }, () => value(ds, rnd, of, depth - 1));
  switch (t.k) {
    case "string": {
      const n = rnd(4);
      return { json: JSON.stringify("é".repeat(n)), val: V.Val.create_Atom(nat(n)) };
    }
    case "array": {
      const xs = items(t.of);
      return { json: `[${xs.map((x) => x.json).join(",")}]`, val: V.Val.create_Array(seq(xs.map((x) => x.val))) };
    }
    case "record": {
      const xs = items(t.of);
      // Keys that a JSON Pointer escapes, in an order that is not sorted.
      const key = (i: number) => ["z/~", "a", "0"][i];
      return {
        json: `{${xs.map((x, i) => `${JSON.stringify(key(i))}:${x.json}`).join(",")}}`,
        val: V.Val.create_Dict(seq(xs.map((x, i) => _dafny.Tuple.of(str(key(i)), x.val)))),
      };
    }
    case "null": {
      if (depth <= 0 || !rnd(3)) return { json: "null", val: V.Val.create_Absent() };
      const x = value(ds, rnd, t.of, depth - 1);
      return { json: x.json, val: V.Val.create_Present(x.val) };
    }
    case "ref": {
      const x = declared(ds, rnd, ds.get(t.name)!, depth);
      return { json: x.json, val: V.Val.create_Of(x.val) };
    }
  }
}

function declared(ds: Map<string, Declared>, rnd: (n: number) => number, d: Declared, depth: number): { json: string; val: any } {
  switch (d.k) {
    case "scalar":
      return value(ds, rnd, { k: "string" }, depth);
    case "list":
      return value(ds, rnd, { k: "array", of: d.of }, depth);
    case "union": {
      const k = rnd(2);
      const x = value(ds, rnd, { k: "ref", name: d.variants[k] }, depth - 1);
      return { json: `{"kind":"${"ab"[k]}","value":${x.json}}`, val: V.Val.create_Case(nat(k + 1), x.val) };
    }
    case "model": {
      const json: string[] = [];
      const fields = d.props.map((p) => {
        if (p.optional && (depth <= 0 || !rnd(3))) return V.Val.create_Absent();
        const x = value(ds, rnd, p.type, depth - 1);
        json.push(`"${p.name}":${x.json}`);
        return p.optional ? V.Val.create_Present(x.val) : x.val;
      });
      const extra = d.additional && depth > 0 ? Array.from({ length: rnd(3) }, () => value(ds, rnd, d.additional!, depth - 1)) : [];
      extra.forEach((x, i) => json.push(`"x${9 - i}":${x.json}`));
      return { json: `{${json.join(",")}}`, val: V.Val.create_Struct(seq(fields), seq(extra.map((x, i) => _dafny.Tuple.of(str(`x${9 - i}`), x.val)))) };
    }
  }
}

const pointer = (path: any): string =>
  [...path.Elements].map((s: any) => "/" + (s.is_Key ? s.dtor_name.toVerbatimString(false).replace(/~/g, "~0").replace(/\//g, "~1") : String(s.dtor_i))).join("");

const GO = `package gen

import (
	"encoding/json"
	"os"
	"reflect"
	"testing"

	"example.com/gen/tsgo"
)

func TestFindings(t *testing.T) {
	data, err := os.ReadFile("cases.json")
	if err != nil {
		t.Fatal(err)
	}
	var cases []struct {
		Type, JSON string
		Want       []string
	}
	if err := json.Unmarshal(data, &cases); err != nil {
		t.Fatal(err)
	}
	for _, c := range cases {
		x := values[c.Type]()
		if err := json.Unmarshal([]byte(c.JSON), x); err != nil {
			t.Fatalf("%s %s: %v", c.Type, c.JSON, err)
		}
		v := tsgo.NewValidator()
		x.(tsgo.ValidatableWith).ValidateWith(v)
		got := []string{}
		if errs, ok := v.Err().(tsgo.ValidationErrors); ok {
			for _, e := range errs {
				got = append(got, e.Path)
			}
		}
		if !reflect.DeepEqual(got, c.Want) {
			t.Errorf("%s %s:\\n got %q\\nwant %q", c.Type, c.JSON, got, c.Want)
		}
	}
}
`;

describe("verified validation: the specification against generated Go", () => {
  it.each([1, 2, 3, 4, 5, 6])("reports the specified findings (random types %i)", async (seed) => {
    const rnd = random(seed);
    const ds = declarations(rnd);
    const { decls, names, mins } = specification(ds);
    const source = typespec(ds);
    const r = await generateGoPackage(source, `validation-${seed}`, { "ordered-records": true });
    expect(r.diagnostics.filter((d) => d.severity === "error").map((d) => d.message), source).toEqual([]);

    const found = (bad: boolean) => seq(bad ? [V.Finding.create_Finding(seq([]), V.What.create_Other(str("min")))] : []);
    // A constraint on a property of a named scalar checks the scalar's value.
    const size = (v: any): number => (v.is_Of ? size(v.dtor_d) : v.is_Array ? v.dtor_items.length : v.dtor_id.toNumber());
    const checks = (site: any, v: any) => found(size(v) < mins[site.toNumber()]);
    const open = seq(mins.map(() => V.Site.create_Open()));
    const methods = Validate.__default.GenMethods(Validate.__default.Needed(open, decls), decls);

    const cases = [];
    for (let i = 0; i < 1500; i++) {
      const k = rnd(names.length);
      const { json, val } = declared(ds, rnd, ds.get(names[k])!, 6);
      const want = V.__default.DeclFindings(decls, checks, decls.Elements[k], val, seq([]));
      // The proof, executed: the model of the generated method reports the same.
      const run = V.__default.RunMethod(methods, checks, methods.Elements[k], val, seq([]));
      expect(_dafny.areEqual(run, want), json).toBe(true);
      cases.push({ Type: names[k], JSON: json, Want: [...want.Elements].map((f: any) => pointer(f.dtor_path)) });
    }
    // The comparison is about something: many values are invalid, some at several places.
    expect(cases.filter((c) => c.Want.length > 0).length).toBeGreaterThan(100);
    expect(cases.filter((c) => c.Want.length > 1).length).toBeGreaterThan(25);

    writeFileSync(join(r.dir, "cases.json"), JSON.stringify(cases));
    writeFileSync(join(r.dir, "findings_test.go"), GO);
    writeFileSync(join(r.dir, "values_test.go"), `package gen\n\nvar values = map[string]func() any{\n${names.map((n) => `\t"${n}": func() any { return new(${n}) },`).join("\n")}\n}\n`);
    const test = runGo(r.dir, ["test", "-count=1", "./..."]);
    expect(test.ok, source + "\n" + test.output.slice(0, 5000)).toBe(true);
  });
});
