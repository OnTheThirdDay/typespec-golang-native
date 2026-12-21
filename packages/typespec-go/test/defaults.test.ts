/**
 * The boundary of the verified defaults (verified/DefaultsSpec.dfy, verified/Defaults.dfy).
 *
 * That the ApplyDefaults methods fill in exactly the declared defaults is proven relative to the
 * model of the Go code printed for each statement, and to the description src/defaults.ts gives of
 * the types. This test describes random types to Dafny itself, runs the generated methods on random
 * values, and compares them with the model. Which defaults never end is decided here by looking for
 * cycles, not by ranks as in the proof.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import BigNumber from "bignumber.js";
import { beforeAll, describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";
import dafny from "../src/verified/dafny.generated.js";

const { _dafny, Spec, ValidateSpec: V, DefaultsSpec: S, Defaults } = dafny;

type T = { k: "int" } | { k: "named"; d: number } | { k: "items" | "entries" | "orNull"; of: T };
interface F {
  name: string;
  optional: boolean;
  t: T;
  default?: any;
}
type D =
  | { k: "model"; tag?: string; fields: F[]; extra?: T }
  | { k: "tuple"; items: T[] }
  | { k: "list"; of: T }
  | { k: "union"; object: T; array: T } // int32 | object | array
  | { k: "tagged"; variants: number[]; envelope: boolean }; // by the property "kind"

/** Declarations that only refer to each other. Declaration i of a group is the last one nobody has to contain. */
interface Group {
  name: string;
  ds: D[];
}

// --------------------------------------------------------------------------------- random types

let state = 1;
const rnd = (n: number): number => {
  state = (Math.imul(state, 1103515245) + 12345) >>> 0;
  return (state >>> 8) % n;
};
const chance = (percent: number): boolean => rnd(100) < percent;
const int: T = { k: "int" };

/** A type that contains only declarations from `from` on, or also others in collections (`loops`). */
function randomType(count: number, from: number, boxed: boolean, loops = true, depth = 0): T {
  const named = (low: number): T => (low < count ? { k: "named", d: low + rnd(count - low) } : int);
  const pick = rnd(depth > 1 ? 5 : 10);
  if (pick < 1) return int;
  if (pick < 5) return named(boxed ? 0 : from);
  if (pick < 7) return { k: "items", of: randomType(count, from, loops, loops, depth + 1) };
  if (pick < 8) return { k: "entries", of: randomType(count, from, loops, loops, depth + 1) };
  const of = randomType(count, from, boxed, loops, depth + 1);
  return of.k === "orNull" ? of : { k: "orNull", of };
}

function randomGroup(name: string): Group {
  const count = 5;
  const ds: D[] = [];
  for (let i = 0; i < count; i++) {
    const inner = (boxed = false) => randomType(count, i + 1, boxed);
    // The last two are the variants of tagged unions.
    const kind = i >= count - 2 ? 0 : rnd(10);
    if (kind < 5) {
      const fields = Array.from({ length: 1 + rnd(3) }, (_, n): F => {
        const optional = chance(75);
        return { name: "f" + n, optional, t: inner(optional) };
      });
      ds.push({ k: "model", ...(i >= count - 2 ? { tag: "v" + i } : {}), fields, ...(chance(25) ? { extra: inner(true) } : {}) });
    } else if (kind < 6) ds.push({ k: "tuple", items: [0, 1].map(() => randomType(count, i + 1, false, false)) }); // a tuple has no name to refer to itself
    else if (kind < 7) ds.push({ k: "list", of: inner() });
    else if (kind < 8) ds.push({ k: "union", object: { k: "named", d: count - 1 }, array: { k: "items", of: inner() } });
    else ds.push({ k: "tagged", variants: [count - 2, count - 1], envelope: chance(50) });
  }
  const g = { name, ds };
  for (const d of ds) if (d.k === "model") for (const f of d.fields) {
    const value = f.optional && chance(70) ? randomValue(g, f.t, 1) : undefined;
    if (value !== undefined && writable(g, f.t, value)) f.default = value;
  }
  return g;
}

/** A random JSON value of a type. Deep ones are small. */
function randomValue(g: Group, t: T, depth: number): any {
  switch (t.k) {
    case "int":
      return rnd(100);
    case "items":
      return Array.from({ length: depth > 3 ? 0 : rnd(3) }, () => randomValue(g, t.of, depth + 1));
    case "entries":
      return Object.fromEntries(Array.from({ length: depth > 3 ? 0 : rnd(3) }, (_, i) => ["k" + i, randomValue(g, t.of, depth + 1)]));
    case "orNull":
      return depth > 3 || chance(30) ? null : randomValue(g, t.of, depth + 1);
    case "named":
      return randomOf(g, t.d, depth + 1);
  }
}

/** Whether TypeSpec can write a value: it has no literals of array models and of tagged unions with an envelope. */
function writable(g: Group, t: T, j: any): boolean {
  if (t.k === "int") return true;
  if (t.k === "items") return j.every((x: any) => writable(g, t.of, x));
  if (t.k === "entries") return Object.values(j).every((x) => writable(g, t.of, x));
  if (t.k === "orNull") return j === null || writable(g, t.of, j);
  const d = g.ds[(t as T & { k: "named" }).d];
  if (d.k === "list") return false;
  if (d.k === "tagged") return !d.envelope && writable(g, named(Number(j.kind.slice(1))), j);
  if (d.k === "union") return typeof j === "number" || writable(g, Array.isArray(j) ? d.array : d.object, j);
  if (d.k === "tuple") return d.items.every((x, n) => writable(g, x, j[n]));
  return d.fields.every((f) => !(f.name in j) || writable(g, f.t, j[f.name])) && Object.keys(j).filter(isExtra).every((k) => writable(g, d.extra!, j[k]));
}

function randomOf(g: Group, i: number, depth: number): any {
  const d = g.ds[i];
  switch (d.k) {
    case "model": {
      const out: any = d.tag ? { kind: d.tag } : {};
      for (const f of d.fields) if (!f.optional || (depth <= 3 && chance(35))) out[f.name] = randomValue(g, f.t, depth);
      if (d.extra && depth <= 3) for (let n = rnd(3); n > 0; n--) out["x" + n] = randomValue(g, d.extra, depth);
      return out;
    }
    case "tuple":
      return d.items.map((t) => randomValue(g, t, depth));
    case "list":
      return randomValue(g, { k: "items", of: d.of }, depth);
    case "union":
      return randomValue(g, [int, d.object, d.array][rnd(3)], depth);
    case "tagged": {
      const v = d.variants[rnd(2)];
      const value = randomOf(g, v, depth);
      return d.envelope ? { kind: "v" + v, value } : value;
    }
  }
}

// --------------------------------------------------------------------------------------- TypeSpec

const declName = (g: Group, i: number): string => `${g.name}D${i}`;

function typeText(g: Group, t: T): string {
  switch (t.k) {
    case "int":
      return "int32";
    case "named": {
      const d = g.ds[t.d];
      return d.k === "tuple" ? `[${d.items.map((x) => typeText(g, x)).join(", ")}]` : declName(g, t.d);
    }
    case "items":
      return `(${typeText(g, t.of)})[]`;
    case "entries":
      return `Record<${typeText(g, t.of)}>`;
    case "orNull":
      return `${typeText(g, t.of)} | null`;
  }
}

function valueText(j: any): string {
  if (Array.isArray(j)) return `#[${j.map(valueText).join(", ")}]`;
  if (j && typeof j === "object") return `#{${Object.entries(j).map(([k, v]) => `${k}: ${valueText(v)}`).join(", ")}}`;
  return JSON.stringify(j);
}

function groupText(g: Group): string {
  return g.ds
    .map((d, i) => {
      const N = declName(g, i);
      switch (d.k) {
        case "model": {
          const fields = d.fields.map((f) => `  ${f.name}${f.optional ? "?" : ""}: ${typeText(g, f.t)}${f.default === undefined ? "" : ` = ${valueText(f.default)}`};`);
          if (d.tag) fields.unshift(`  kind: "${d.tag}";`);
          // Additional properties differ from int32 and literals: their type includes all of them.
          if (d.extra) fields.push(`  ...Record<${typeText(g, d.extra)}>;`);
          return `model ${N} {\n${fields.join("\n")}\n}`;
        }
        case "tuple":
          return ""; // TypeSpec writes tuples where they are used
        case "list":
          return `model ${N} is Array<${typeText(g, d.of)}>;`;
        case "union":
          return `union ${N} { n: int32, o: ${typeText(g, d.object)}, a: ${typeText(g, d.array)} }`;
        case "tagged":
          return `@discriminated(#{ envelope: "${d.envelope ? "object" : "none"}" })\nunion ${N} { ${d.variants.map((v) => `v${v}: ${declName(g, v)}`).join(", ")} }`;
      }
    })
    .join("\n");
}

// ------------------------------------------------------------------------------------------ Dafny

const nat = (n: number) => new BigNumber(n);
const seq = (xs: any[]) => _dafny.Seq.of(...xs);
const list = (s: any): any[] => [...s.Elements];
const str = (s: string) => _dafny.Seq.UnicodeFromString(s);
const option = (x: any) => (x === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(x));

function shape(t: T): any {
  switch (t.k) {
    case "int":
      return S.Shape.create_Plain();
    case "named":
      return S.Shape.create_Named(nat(t.d));
    case "items":
      return S.Shape.create_Items(shape(t.of));
    case "entries":
      return S.Shape.create_Entries(shape(t.of));
    case "orNull":
      return S.Shape.create_OrNull(shape(t.of));
  }
}

const named = (d: number): T => ({ k: "named", d });

/** The methods of a group and the values of its defaults. */
function model(g: Group): { methods: any; defaults: (n: any) => any } {
  const values: any[] = [];
  const bodies = g.ds.map((d) => {
    const B = S.Body;
    switch (d.k) {
      case "model":
        return B.create_Object(seq(d.fields.map((f) => S.Field.create_Field(f.optional, option(f.default === undefined ? undefined : nat(values.push(toVal(g, f.t, f.default)) - 1)), shape(f.t)))), option(d.extra && shape(d.extra)));
      case "tuple":
        return B.create_Object(seq(d.items.map((t) => S.Field.create_Field(false, option(undefined), shape(t)))), option(undefined));
      case "list":
        return B.create_Alias(shape({ k: "items", of: d.of }));
      case "union":
        return B.create_Union(seq([int, d.object, d.array].map(shape)));
      case "tagged":
        return B.create_Union(seq(d.variants.map((v) => shape(named(v)))));
    }
  });
  const ds = seq(bodies);
  return { methods: Defaults.__default.GenMethods(Defaults.__default.Needed(ds), ds), defaults: (n) => values[n.toNumber()] };
}

const entry = (k: string, v: any) => _dafny.Tuple.of(str(k), v);
const isExtra = (k: string) => k.startsWith("x");

function toVal(g: Group, t: T, j: any): any {
  const X = V.Val;
  switch (t.k) {
    case "int":
      return X.create_Atom(nat(j));
    case "items":
      return X.create_Array(seq(j.map((x: any) => toVal(g, t.of, x))));
    case "entries":
      return X.create_Dict(seq(Object.entries(j).map(([k, v]) => entry(k, toVal(g, t.of, v)))));
    case "orNull":
      return j === null ? X.create_Absent() : X.create_Present(toVal(g, t.of, j));
    case "named":
      return X.create_Of(declVal(g, t.d, j));
  }
}

function declVal(g: Group, i: number, j: any): any {
  const X = V.Val;
  const d = g.ds[i];
  switch (d.k) {
    case "model": {
      const fields = d.fields.map((f) => (!f.optional ? toVal(g, f.t, j[f.name]) : f.name in j ? X.create_Present(toVal(g, f.t, j[f.name])) : X.create_Absent()));
      return X.create_Struct(seq(fields), seq(Object.keys(j).filter(isExtra).map((k) => entry(k, toVal(g, d.extra!, j[k])))));
    }
    case "tuple":
      return X.create_Struct(seq(d.items.map((t, n) => toVal(g, t, j[n]))), seq([]));
    case "list":
      return toVal(g, { k: "items", of: d.of }, j);
    case "union": {
      const k = typeof j === "number" ? 0 : Array.isArray(j) ? 2 : 1;
      return X.create_Case(nat(k + 1), toVal(g, [int, d.object, d.array][k], j));
    }
    case "tagged": {
      const k = d.variants.findIndex((v) => "v" + v === j.kind);
      return X.create_Case(nat(k + 1), toVal(g, named(d.variants[k]), d.envelope ? j.value : j));
    }
  }
}

function fromVal(g: Group, t: T, v: any): any {
  switch (t.k) {
    case "int":
      return v.dtor_id.toNumber();
    case "items":
      return list(v.dtor_items).map((x) => fromVal(g, t.of, x));
    case "entries":
      return Object.fromEntries(list(v.dtor_entries).map((e) => [e[0].toVerbatimString(false), fromVal(g, t.of, e[1])]));
    case "orNull":
      return v.is_Absent ? null : fromVal(g, t.of, v.dtor_v);
    case "named":
      return fromDecl(g, t.d, v.dtor_d);
  }
}

function fromDecl(g: Group, i: number, v: any): any {
  const d = g.ds[i];
  switch (d.k) {
    case "model": {
      const out: any = d.tag ? { kind: d.tag } : {};
      const values = list(v.dtor_fields);
      d.fields.forEach((f, n) => {
        if (!f.optional) out[f.name] = fromVal(g, f.t, values[n]);
        else if (values[n].is_Present) out[f.name] = fromVal(g, f.t, values[n].dtor_v);
      });
      for (const e of list(v.dtor_extra)) out[e[0].toVerbatimString(false)] = fromVal(g, d.extra!, e[1]);
      return out;
    }
    case "tuple":
      return list(v.dtor_fields).map((x, n) => fromVal(g, d.items[n], x));
    case "list":
      return fromVal(g, { k: "items", of: d.of }, v);
    case "union":
      return fromVal(g, [int, d.object, d.array][v.dtor_k.toNumber() - 1], v.dtor_held);
    case "tagged": {
      const variant = d.variants[v.dtor_k.toNumber() - 1];
      const value = fromVal(g, named(variant), v.dtor_held);
      return d.envelope ? { kind: "v" + variant, value } : value;
    }
  }
}

// ----------------------------------------------------------------------------- defaults that end

/** Calls visit for every property with a default that the value j lacks. */
function lacking(g: Group, t: T, j: any, visit: (f: F) => void): void {
  if (t.k === "items") for (const x of j) lacking(g, t.of, x, visit);
  else if (t.k === "entries") for (const x of Object.values(j)) lacking(g, t.of, x, visit);
  else if (t.k === "orNull" && j !== null) lacking(g, t.of, j, visit);
  else if (t.k === "named") {
    const d = g.ds[t.d];
    if (d.k === "tuple") d.items.forEach((x, n) => lacking(g, x, j[n], visit));
    else if (d.k === "list") lacking(g, { k: "items", of: d.of }, j, visit);
    else if (d.k === "union" && typeof j !== "number") lacking(g, Array.isArray(j) ? d.array : d.object, j, visit);
    else if (d.k === "tagged") lacking(g, named(Number(j.kind.slice(1))), d.envelope ? j.value : j, visit);
    else if (d.k === "model") {
      for (const f of d.fields) {
        if (f.name in j) lacking(g, f.t, j[f.name], visit);
        else if (f.default !== undefined) visit(f);
      }
      if (d.extra) for (const k of Object.keys(j).filter(isExtra)) lacking(g, d.extra, j[k], visit);
    }
  }
}

/** The number of defaults filled in for one value of f's default; Infinity when it contains itself. */
function cost(g: Group, f: F, open: Set<F> = new Set(), known: Map<F, number> = new Map()): number {
  if (open.has(f)) return Infinity;
  if (known.has(f)) return known.get(f)!;
  open.add(f);
  let n = 1;
  lacking(g, f.t, f.default, (x) => (n += cost(g, x, open, known)));
  open.delete(f);
  known.set(f, n);
  return n;
}

const worst = (g: Group): number => Math.max(0, ...g.ds.flatMap((d) => (d.k === "model" ? d.fields.filter((f) => f.default !== undefined).map((f) => cost(g, f)) : [])));

// --------------------------------------------------------------------------------------------- Go

/** Declarations with names of their own. */
const declared = (g: Group): number[] => g.ds.flatMap((d, i) => (d.k === "tuple" ? [] : [i]));

const goTest = (groups: Group[]): string => `package gen

import (
	"encoding/json"
	"os"
	"testing"
)

func fill[T any, P interface {
	*T
	ApplyDefaults()
}](data []byte) ([]byte, error) {
	var x T
	if err := json.Unmarshal(data, &x); err != nil {
		return nil, err
	}
	P(&x).ApplyDefaults()
	return json.Marshal(x)
}

var types = map[string]func([]byte) ([]byte, error){
${groups.flatMap((g) => declared(g).map((i) => `	"${declName(g, i)}": fill[${declName(g, i)}],`)).join("\n")}
}

func TestBoundary(t *testing.T) {
	data, err := os.ReadFile("input.json")
	if err != nil {
		t.Fatal(err)
	}
	var rows []struct {
		Type  string
		Value json.RawMessage
	}
	if err := json.Unmarshal(data, &rows); err != nil {
		t.Fatal(err)
	}
	out := make([]json.RawMessage, len(rows))
	for i, r := range rows {
		b, err := types[r.Type](r.Value)
		if err != nil {
			b, _ = json.Marshal("error: " + err.Error())
		}
		out[i] = b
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

/** The groups TypeSpec accepts: in reference cycles it can reject a default before it knows the type. */
async function accepted(groups: Group[]): Promise<Group[]> {
  const { diagnostics } = await generateGoPackage(groups.map(groupText).join("\n"), "defaults-accepted");
  const rejected = new Set(diagnostics.filter((d) => ["unassignable", "unexpected-property", "missing-property"].includes(d.code)).flatMap((d) => [...d.message.matchAll(/\b(G\d+)D\d/g)].map((m) => m[1])));
  return groups.filter((g) => !rejected.has(g.name));
}

describe("ApplyDefaults against the model", () => {
  let finite: Group[] = [];
  let endless: Group[] = [];
  const rows: { g: Group; i: number; value: any }[] = [];
  let got: any[];

  beforeAll(async () => {
    for (let n = 0; finite.length < 60 || endless.length < 30; n++) {
      const g = randomGroup("G" + n);
      const w = worst(g);
      if (w === Infinity) {
        if (endless.length < 30) endless.push(g);
      } else if (w < 200 && finite.length < 60) finite.push(g);
    }
    finite = await accepted(finite);
    endless = await accepted(endless);
    expect(finite.length).toBeGreaterThan(40);
    expect(endless.length).toBeGreaterThan(6);
    const { diagnostics, dir } = await generateGoPackage(finite.map(groupText).join("\n"), "defaults-boundary");
    expect(diagnostics.filter((d) => d.severity === "error").map((d) => d.message)).toEqual([]);
    for (const g of finite) for (const i of declared(g)) for (let n = 0; n < 12; n++) rows.push({ g, i, value: randomOf(g, i, n % 3) });
    writeFileSync(join(dir, "boundary_test.go"), goTest(finite));
    writeFileSync(join(dir, "input.json"), JSON.stringify(rows.map((r) => ({ Type: declName(r.g, r.i), Value: r.value }))));
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toContain("ok");
    got = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
  });

  it("fills in what the model says, for random types and values", () => {
    const models = new Map(finite.map((g) => [g, model(g)]));
    let filled = 0;
    rows.forEach(({ g, i, value }, n) => {
      const m = models.get(g)!;
      const r = S.__default.RunMethod(m.methods, m.defaults, m.methods.Elements[i], declVal(g, i, value), nat(400));
      expect(r.is_Some).toBe(true);
      const want = fromDecl(g, i, r.dtor_value);
      expect(got[n], `${groupText(g)}\n${declName(g, i)} ${JSON.stringify(value)}`).toEqual(want);
      if (JSON.stringify(want) !== JSON.stringify(value)) filled++;
    });
    expect(filled).toBeGreaterThan(rows.length / 5);
  });

  it("rejects the defaults that contain themselves", async () => {
    for (const g of endless) {
      const { diagnostics } = await generateGoPackage(groupText(g), "defaults-endless");
      const errors = diagnostics.filter((d) => d.severity === "error").map((d) => d.message);
      expect(errors, groupText(g)).toEqual([expect.stringMatching(/filling in the defaults of the properties it omits never ends/)]);
    }
  });
});

describe("defaults inside requests", () => {
  it("are filled in for parameter models, bodies and parts", async () => {
    const { diagnostics, dir } = await generateGoPackage(
      `import "@typespec/http";
using Http;
@service namespace S;
model Filter { color?: string = "red"; size?: int32; }
model Meta { note?: string = "n"; req: string; }
@route("/q{/f*}") @get op q(@path f: Filter): void;
@route("/b") @post op b(@body body?: Meta[]): void;
@route("/p") @post op p(@header contentType: "multipart/form-data", @multipartBody body: { meta: HttpPart<Meta>; more: HttpPart<Meta>[]; opt?: HttpPart<Meta>; none?: HttpPart<Meta> }): void;
`,
      "defaults-requests",
    );
    expect(diagnostics.map((d) => d.message)).toEqual([]);
    writeFileSync(
      join(dir, "requests_test.go"),
      `package gen

import "testing"

func TestRequests(t *testing.T) {
	note := func(m Meta) bool { return m.Note != nil && *m.Note == "n" }
	q := QRequestObject{}
	q.ApplyDefaults()
	if q.F.Color == nil || *q.F.Color != "red" || q.F.Size != nil {
		t.Error("parameter model")
	}
	b := BRequestObject{}
	b.ApplyDefaults()
	if b.Body != nil {
		t.Error("absent body")
	}
	b.Body = &[]Meta{{}}
	b.ApplyDefaults()
	if !note((*b.Body)[0]) {
		t.Error("body")
	}
	p := PRequestObject{Body: PRequestBody{More: []Meta{{}, {}}, Opt: &Meta{}}}
	p.ApplyDefaults()
	if !note(p.Body.Meta) || !note(p.Body.More[0]) || !note(p.Body.More[1]) || !note(*p.Body.Opt) || p.Body.None != nil {
		t.Error("parts")
	}
}
`,
    );
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toContain("ok");
  });
});
