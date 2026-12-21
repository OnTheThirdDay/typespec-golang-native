/**
 * The boundary of the verified union decisions (verified/UnionSpec.dfy, verified/Unions.dfy).
 *
 * Which variant is chosen, and that discriminated unions round-trip, is proven relative to
 * UnionSpec's models of the runtime and of the generated methods. These tests compare the models
 * with real Go:
 *  - tsgo.DecodeUnion and tsgo.DecodeOneOfUnion, on every sequence of up to five outcomes;
 *  - the generated UnmarshalJSON and MarshalJSON, for a variant of every layout.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import BigNumber from "bignumber.js";
import { beforeAll, describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";
import dafny from "../src/verified/dafny.generated.js";
import { KindPlan, type Layout, planUnion, type ReaderDecl, type Write } from "../src/verified/unions.js";

const { _dafny, Spec, UnionSpec, Unions } = dafny;
const seq = (xs: any[]): any => _dafny.Seq.of(...xs);
const str = (s: string): any => _dafny.Seq.UnicodeFromString(s);
const option = (x: any): any => (x === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(x));

/** A JSON value that keeps the order and the repetition of members, as Go and Dafny see it. */
type J = { s: string } | { n: number } | { z: true } | { o: [string, J][] };
const s = (x: string): J => ({ s: x });
const n = (x: number): J => ({ n: x });
const nil: J = { z: true };
const o = (...members: [string, J][]): J => ({ o: members });

function text(j: J): string {
  if ("o" in j) return `{${j.o.map(([k, v]) => `${JSON.stringify(k)}:${text(v)}`).join(",")}}`;
  return JSON.stringify("s" in j ? j.s : "n" in j ? j.n : null);
}

function toDafny(j: J): any {
  if ("o" in j) return UnionSpec.Json.create_JObject(seq(j.o.map(([k, v]) => _dafny.Tuple.of(str(k), toDafny(v)))));
  if ("s" in j) return UnionSpec.Json.create_JString(str(j.s));
  if ("n" in j) return UnionSpec.Json.create_JNumber(new _dafny.BigRational(new BigNumber(j.n)));
  return UnionSpec.Json.create_JNull();
}

function fromDafny(j: any): J {
  if (j.is_JObject) return o(...[...j.dtor_members.Elements].map((m: any): [string, J] => [m[0].toVerbatimString(false), fromDafny(m[1])]));
  if (j.is_JString) return s(j.dtor_s.toVerbatimString(false));
  if (j.is_JNumber) return n(j.dtor_r.num.toNumber());
  return nil;
}

const sorted = (j: J): J => ("o" in j ? o(...j.o.map(([k, v]): [string, J] => [k, sorted(v)]).sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))) : j);

const SPEC = `
model Cat { kind: "cat"; n: int32; }
model Dog { n: int32; ...Record<string>; }
model Fish { n?: int32; }
model Other { kind: string; n?: int32; }
@discriminated(#{ envelope: "none" }) union Pet { cat: Cat, dog: Dog, fish: Fish }
@discriminated(#{ envelope: "none" }) union Open { cat: Cat, dog: Dog, Other }
@discriminated(#{ envelope: "object" }) union Boxed { cat: Cat, dog: Dog }
@discriminator("kind") model Shape { kind: string; n?: int32; }
model Round extends Shape { kind: "circle" | "ellipse"; }
model Square extends Shape { kind: "square"; }
@discriminator("sub") model Tool { sub: string; n?: int32; }
model Saw extends Tool { sub: "saw"; }
model Drill extends Tool { sub: "drill"; }
@discriminated(#{ envelope: "none" }) union Nested { tool: Tool, cat: Cat }
model All { p: Pet; o: Open; b: Boxed; s: Shape; t: Nested; }
`;

const constant = (value: string): Layout => ({ kind: "constant", value });
const variable: Layout = { kind: "variable" };
const undeclared = (open: boolean): Layout => ({ kind: "undeclared", open });

/** The unions of SPEC as the proofs see them: written by hand, not derived by the emitter. */
const UNIONS: Record<string, { envelope?: string; tags: string[]; layouts: Layout[]; fallback?: Layout; writes: Write[]; mayFail: boolean[] }> = {
  Pet: {
    tags: ["cat", "dog", "fish"],
    layouts: [constant("cat"), undeclared(true), undeclared(false)],
    writes: [{ kind: "asIs" }, { kind: "added", mayHave: true }, { kind: "added", mayHave: false }],
    mayFail: [false, true, false],
  },
  Open: { tags: ["cat", "dog"], layouts: [constant("cat"), undeclared(true)], fallback: variable, writes: [{ kind: "asIs" }, { kind: "added", mayHave: true }], mayFail: [false, true, true] },
  Boxed: { envelope: "value", tags: ["cat", "dog"], layouts: [constant("cat"), undeclared(true)], writes: [{ kind: "asIs" }, { kind: "asIs" }], mayFail: [false, false] },
  ShapeUnion: {
    tags: ["circle", "ellipse", "square"],
    layouts: [variable, variable, constant("square")],
    fallback: variable,
    writes: [{ kind: "checked" }, { kind: "checked" }, { kind: "asIs" }],
    mayFail: [true, true, false, true],
  },
  Nested: {
    tags: ["tool", "cat"],
    layouts: [{ kind: "choice", of: [undeclared(false), undeclared(false), undeclared(false)] }, constant("cat")],
    writes: [{ kind: "added", mayHave: false }, { kind: "asIs" }],
    mayFail: [false, false],
  },
};

function toLayout(l: Layout): any {
  const L = UnionSpec.Layout;
  switch (l.kind) {
    case "constant":
      return L.create_Constant(str(l.value));
    case "variable":
      return L.create_Variable();
    case "undeclared":
      return L.create_Undeclared(l.open);
    case "choice":
      return L.create_Choice(seq(l.of.map(toLayout)));
    case "noObject":
      return L.create_NoObject();
  }
}

function dafnyUnion(name: string): any {
  const u = UNIONS[name];
  const envelope = option(u.envelope === undefined ? undefined : str(u.envelope));
  return Unions.__default.PlanOf(str("kind"), envelope, seq(u.tags.map(str)), seq(u.layouts.map(toLayout)), option(u.fallback && toLayout(u.fallback))).dtor_union;
}

/** JSON values to decode: members that every variant keeps, with every kind of discriminator. */
function inputs(): { union: string; json: J }[] {
  const tags: J[] = [...new Set([...Object.values(UNIONS).flatMap((u) => u.tags), "zebra", ""])].map(s);
  const out: { union: string; json: J }[] = [];
  for (const union of Object.keys(UNIONS)) {
    for (const j of [nil, n(1), s("cat"), o(), o(["n", n(1)]), o(["n", n(1)], ["value", o(["n", n(1)])])]) out.push({ union, json: j });
    for (const tag of [...tags, n(1), nil, o(["kind", s("cat")])]) {
      const kind: [string, J] = ["kind", tag];
      const isTool = union === "Nested" && text(tag) === '"tool"';
      const rest: [string, J][] = [...(isTool ? [["sub", s("saw")] as [string, J]] : []), ["n", n(1)]];
      if (union === "Boxed") {
        const payload: J = text(tag) === '"dog"' ? o(["n", n(1)], ["kind", s("own")], ["value", s("own")]) : o(["kind", s("cat")], ["n", n(1)]);
        for (const m of [[kind], [kind, ["value", payload]], [["value", payload], kind], [kind, ["value", payload], kind], [kind, ["value", payload], ["value", payload]]] as [string, J][][]) out.push({ union, json: o(...m) });
        continue;
      }
      out.push({ union, json: o(kind, ...rest) }, { union, json: o(...rest, kind) }, { union, json: o(kind, ...rest, kind) }, { union, json: o(kind, ...rest, ["kind", s("cat")]) });
      if (text(tag) === '"dog"') out.push({ union: "Pet", json: o(["a", s("x")], kind, ["n", n(1)], ["b", s("y")]) });
      if (text(tag) === '"fish"') out.push({ union: "Pet", json: o(kind) });
    }
  }
  return out;
}

const OUTCOMES = ["Fails", "Invalid", "Valid", "Exact"];

/** Every sequence of up to five outcomes (digits 0-3; 4: skipped because of its kind). */
function sequences(): string[] {
  let last = [""];
  const all = [""];
  for (let i = 0; i < 5; i++) all.push(...(last = last.flatMap((x) => [..."01234"].map((c) => x + c))));
  return all;
}

const GO = `package gen

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"reflect"
	"testing"

	"example.com/gen/tsgo"
)

type input struct{ Union, JSON string }

type row struct {
	OK        bool // decoded (always true for built values)
	Kind      int
	Held, Out any  // the JSON of the held variant and of the union; nil: encoding failed
	Valid     bool
}

// tree keeps the order and the repetition of members.
func tree(b []byte) any {
	b = bytes.TrimSpace(b)
	switch b[0] {
	case '{':
		d := json.NewDecoder(bytes.NewReader(b))
		d.Token()
		members := [][2]any{}
		for d.More() {
			name, err := d.Token()
			if err != nil {
				panic(err)
			}
			var v json.RawMessage
			if err := d.Decode(&v); err != nil {
				panic(err)
			}
			members = append(members, [2]any{name, tree(v)})
		}
		return map[string]any{"o": members}
	case '"':
		return map[string]any{"s": json.RawMessage(b)}
	case 'n':
		return map[string]any{"z": true}
	}
	return map[string]any{"n": json.RawMessage(b)}
}

func describe(u tsgo.UnionValue, x any) row {
	r := row{OK: true, Kind: u.Kind - 1}
	b, err := json.Marshal(u.Value)
	if err != nil {
		panic(err)
	}
	r.Held = tree(b)
	if b, err := x.(json.Marshaler).MarshalJSON(); err == nil {
		r.Out = tree(b)
	}
	r.Valid = x.(interface{ Validate() error }).Validate() == nil
	return r
}

func held(x any) row {
	switch x := x.(type) {
	case Pet:
		return describe(x.u, x)
	case Open:
		return describe(x.u, x)
	case Boxed:
		return describe(x.u, x)
	case ShapeUnion:
		return describe(x.u, x)
	case Nested:
		return describe(x.u, x)
	}
	panic("unknown union")
}

func choose(outcomes string, oneOf bool) int {
	chosen := -1
	var variants []tsgo.UnionVariant
	for i, o := range outcomes {
		v := tsgo.UnionVariant{Kinds: []tsgo.JSONKind{tsgo.KindObject, tsgo.KindNumber}}
		commit := func() { chosen = i }
		switch o {
		case '0':
			v.Try = func([]byte) (func(), bool, error) { return nil, false, errors.New("fails") }
		case '1':
			v.Try = func([]byte) (func(), bool, error) { return commit, true, errors.New("invalid") }
		case '2':
			v.Try = func([]byte) (func(), bool, error) { return commit, false, nil }
		case '3':
			v.Try = func([]byte) (func(), bool, error) { return commit, true, nil }
		case '4':
			v.Kinds = []tsgo.JSONKind{tsgo.KindString}
			v.Try = func([]byte) (func(), bool, error) { panic("tried") }
		}
		variants = append(variants, v)
	}
	decode := tsgo.DecodeUnion
	if oneOf {
		decode = tsgo.DecodeOneOfUnion
	}
	if err := decode([]byte("1"), variants); (err == nil) != (chosen >= 0) {
		panic("an error with a chosen variant, or neither")
	}
	return chosen
}

func TestBoundary(t *testing.T) {
	data, err := os.ReadFile("input.json")
	if err != nil {
		t.Fatal(err)
	}
	var in struct {
		Inputs    []input
		Sequences []string
	}
	if err := json.Unmarshal(data, &in); err != nil {
		t.Fatal(err)
	}
	out := struct {
		Decoded, Built []row
		Chosen         [][2]int
	}{}
	types := map[string]any{"Pet": Pet{}, "Open": Open{}, "Boxed": Boxed{}, "ShapeUnion": ShapeUnion{}, "Nested": Nested{}}
	for _, i := range in.Inputs {
		p := reflect.New(reflect.TypeOf(types[i.Union]))
		if err := p.Interface().(json.Unmarshaler).UnmarshalJSON([]byte(i.JSON)); err != nil {
			out.Decoded = append(out.Decoded, row{})
			continue
		}
		out.Decoded = append(out.Decoded, held(p.Elem().Interface()))
	}
	own := Dog{N: 1, AdditionalProperties: map[string]string{"kind": "own"}}
	for _, x := range []any{
		NewPetDog(own),
		NewPetDog(Dog{N: 1, AdditionalProperties: map[string]string{"value": "own"}}),
		NewPetFish(Fish{}),
		NewOpenDog(own),
		NewOpenDefault(Other{Kind: "zebra"}),
		NewOpenDefault(Other{Kind: "dog"}),
		NewBoxedDog(own),
		NewShapeUnionRoundCircle(Round{Kind: "circle"}),
		NewShapeUnionRoundCircle(Round{Kind: "ellipse"}),
		NewShapeUnionRoundEllipse(Round{Kind: "ellipse"}),
		NewShapeUnionBase(Shape{Kind: "square"}),
		NewShapeUnionBase(Shape{Kind: "zebra"}),
		NewNestedTool(NewToolUnionDrill(Drill{})),
	} {
		out.Built = append(out.Built, held(x))
	}
	for _, s := range in.Sequences {
		out.Chosen = append(out.Chosen, [2]int{choose(s, false), choose(s, true)})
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

const BUILT = ["Pet", "Pet", "Pet", "Open", "Open", "Open", "Boxed", "ShapeUnion", "ShapeUnion", "ShapeUnion", "ShapeUnion", "ShapeUnion", "Nested"];

interface Row {
  OK: boolean;
  Kind: number;
  Held: J;
  Out: J | null;
  Valid: boolean;
}

describe("the union models against Go", () => {
  let got: { Decoded: Row[]; Built: Row[]; Chosen: [number, number][] };
  beforeAll(async () => {
    const { diagnostics, dir } = await generateGoPackage(SPEC, "unions-boundary");
    expect(diagnostics.map((d) => d.message)).toEqual([]);
    writeFileSync(join(dir, "boundary_test.go"), GO);
    writeFileSync(join(dir, "input.json"), JSON.stringify({ Inputs: inputs().map((i) => ({ Union: i.union, JSON: text(i.json) })), Sequences: sequences() }));
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toContain("ok");
    got = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));
  });

  const marshal = (union: string, row: Row): J | null => {
    const r = UnionSpec.__default.Marshal(dafnyUnion(union), new BigNumber(row.Kind), toDafny(row.Held));
    return r.is_Ok ? fromDafny(r.dtor_value) : null;
  };

  it("chooses the variants tsgo.DecodeUnion and tsgo.DecodeOneOfUnion choose", () => {
    const none = Spec.Option.create_None();
    const zero = new BigNumber(0);
    const index = (r: any) => (r.is_Some ? r.dtor_value.toNumber() : -1);
    const wrong: string[] = [];
    sequences().forEach((x, i) => {
      // Skipped variants are exact here: they must not be chosen, whatever they would have done.
      const os = seq([...x].map((c) => UnionSpec.Outcome[`create_${OUTCOMES[Math.min(+c, 3)]}`]()));
      const skip = seq([...x].map((c) => c === "4"));
      const want = [index(UnionSpec.__default.DecodeUnion(os, skip, zero, none, none)), index(UnionSpec.__default.DecodeOneOf(os, skip, zero, zero, none, none))];
      if (String(want) !== String(got.Chosen[i])) wrong.push(`${x}: Go ${got.Chosen[i]}, model ${want}`);
    });
    expect(wrong).toEqual([]);
  });

  it("decodes and encodes like the generated methods", () => {
    const wrong: string[] = [];
    let decoded = 0;
    inputs().forEach(({ union, json }, i) => {
      const row = got.Decoded[i];
      const at = `${union} ${text(json)}`;
      const r = UnionSpec.__default.Unmarshal(dafnyUnion(union), toDafny(json));
      if (r.is_Ok !== row.OK) return void wrong.push(`${at}: Go decodes ${row.OK}, model ${r.is_Ok}`);
      if (!row.OK) return;
      decoded++;
      const [kind, payload] = [r.dtor_value[0].toNumber(), fromDafny(r.dtor_value[1])];
      if (row.Kind !== kind) wrong.push(`${at}: variant ${row.Kind}, model ${kind}`);
      if (text(sorted(row.Held)) !== text(sorted(payload))) wrong.push(`${at}: holds ${text(row.Held)}, model ${text(payload)}`);
      const out = marshal(union, row);
      if (!out || !row.Out || text(out) !== text(row.Out)) wrong.push(`${at}: writes ${row.Out && text(row.Out)}, model ${out && text(out)}`);
      if (!row.Valid) wrong.push(`${at}: not valid`);
    });
    expect(wrong).toEqual([]);
    expect(decoded).toBeGreaterThan(30);
  });

  it("encodes values built by the application like the generated methods", () => {
    const outs = got.Built.map((row, i) => marshal(BUILT[i], row));
    expect(got.Built.map((r) => r.Out && text(r.Out))).toEqual(outs.map((x) => x && text(x)));
    // A value that cannot be encoded is reported by Validate, and only such a value.
    expect(got.Built.map((r) => r.Valid)).toEqual(outs.map((x) => x !== null));
    expect(outs.map((x) => x !== null)).toEqual([false, true, true, false, true, false, true, true, false, true, false, true, true]);
  });
});

describe("the union planner, through the glue", () => {
  it("plans every layout", () => {
    for (const u of Object.values(UNIONS)) expect(planUnion("kind", u.envelope, u.tags, u.layouts, u.fallback)).toEqual({ writes: u.writes, mayFail: u.mayFail });
  });

  it("converts problems", () => {
    const cat = constant("cat");
    expect(planUnion("k", "k", ["cat"], [cat])).toEqual({ kind: "sameNames" });
    expect(planUnion("k", undefined, ["cat", "é", "é"], [cat, variable, variable])).toEqual({ kind: "duplicateTag", variant: 2 });
    expect(planUnion("k", undefined, ["a", "b"], [constant("a"), cat])).toEqual({ kind: "wrongConstant", variant: 1 });
    expect(planUnion("k", undefined, ["a"], [{ kind: "choice", of: [variable, undeclared(false)] }])).toEqual({ kind: "someDeclare", variant: 0 });
    expect(planUnion("k", undefined, ["a"], [{ kind: "noObject" }])).toEqual({ kind: "notAnObject", variant: 0 });
    expect(planUnion("k", undefined, ["cat"], [cat], undeclared(true))).toEqual({ kind: "tagLost", variant: 1 });
  });

  it("finds the kinds of declarations that refer to each other, and cycles", () => {
    const decls: Record<string, ReaderDecl<string>> = {
      a: { kind: "anyOf", variants: [{ kind: "codec", kinds: ["string"] }, { kind: "named", decl: "b" }] },
      b: { kind: "anyOf", variants: [{ kind: "nullable", inner: { kind: "named", decl: "c" } }, { kind: "codec", kinds: ["bool"] }] },
      c: { kind: "single", reader: { kind: "codec", kinds: ["number"] } },
    };
    const plan = new KindPlan(Object.keys(decls), (d) => decls[d]);
    expect(plan.kinds({ kind: "named", decl: "a" })).toEqual(["string", "number", "bool", "null"]);
    expect(plan.kinds({ kind: "nullable", inner: { kind: "codec", kinds: ["object", "array"] } })).toEqual(["object", "array", "null"]);
    expect(plan.cyclic).toEqual([]);
    decls.c = { kind: "single", reader: { kind: "named", decl: "a" } };
    const cyclic = new KindPlan(Object.keys(decls), (d) => decls[d]);
    expect(cyclic.cyclic).toEqual(["a", "b", "c"]);
    expect(cyclic.kinds({ kind: "named", decl: "c" })).toEqual(["string", "bool", "null"]);
  });
});
