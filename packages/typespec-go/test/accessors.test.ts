/**
 * Options default-getters and union-accessors at the generated-source level: both are opt-in
 * (output without them is unchanged), independent of each other, deterministic, and every
 * property that all variants share but that has no accessor is documented with the reason. The
 * runtime behaviour is tested by test/go/accessors and test/go/accessors-unions.
 */
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { generateGoPackage } from "../src/testing/index.js";

const fixture = readFileSync(join(import.meta.dirname, "go", "accessors", "main.tsp"), "utf8");

async function models(code: string, name: string, options: Record<string, unknown> = {}): Promise<string> {
  const r = await generateGoPackage(code, name, options);
  expect(r.diagnostics.map((d) => `${d.code}: ${d.message}`)).toEqual([]);
  return readFileSync(join(r.dir, "models.go"), "utf8");
}

const getter = /^func \(m \w+\) Get\w*\(\) /m;
const accessor = /^func \(x \w+\) Get\w*\(\) \(/m;

describe("accessor options", () => {
  it("are off by default: the output is unchanged", async () => {
    const r1 = await generateGoPackage(fixture, "acc-default");
    const r2 = await generateGoPackage(fixture, "acc-false", { "default-getters": false, "union-accessors": false });
    const read = (dir: string, f: string) => readFileSync(join(dir, f), "utf8");
    const goFiles = r1.files.filter((f) => f.endsWith(".go"));
    expect(goFiles.length).toBeGreaterThan(0);
    expect(r2.files.filter((f) => f.endsWith(".go"))).toEqual(goFiles);
    for (const f of goFiles) expect(read(r2.dir, f), f).toBe(read(r1.dir, f));
    const m = read(r1.dir, "models.go");
    expect(m).not.toMatch(getter);
    expect(m).not.toMatch(accessor);
    expect(m).not.toContain("without an accessor");
  });

  it("are independent", async () => {
    const getters = await models(fixture, "acc-getters", { "default-getters": true });
    expect(getters).toMatch(/^func \(m Widget\) GetSize\(\) int32 \{$/m);
    expect(getters).not.toMatch(accessor);
    expect(getters).not.toContain("without an accessor");
    const unions = await models(fixture, "acc-unions", { "union-accessors": true });
    expect(unions).not.toMatch(getter);
    expect(unions).toMatch(/^func \(x Shape\) GetSides\(\) \(int32, bool\) \{$/m);
    // Without getters the variant default is read inline.
    expect(unions).toContain("return tsgo.MustDecode(tsgo.IntCodec[int32](), `4`), true");
  });

  it("document the shared properties without an accessor", async () => {
    const m = await models(fixture, "acc-doc", { "default-getters": true, "union-accessors": true });
    const doc = (type: string) => m.slice(0, m.indexOf(`\ntype ${type} struct {`)).split("\n\n").pop()!;
    expect(doc("Shape")).toContain([
      "// Properties of every variant without an accessor:",
      '//   - "kind": constant "circle" in Circle',
      '//   - "area": Go types differ (float64 in Circle, float32 in Square)',
      '//   - "tag": nullability differs (tsgo.Nullable[string] in Circle, string in Square)',
      '//   - "opt": optional without a default in some variants only (*string in Circle, string in Square)',
    ].join("\n"));
    // A nested union passes the reason on.
    expect(doc("Outer")).toContain('//   - "kind": no accessor: constant "circle" in Circle in Shape');
    // The discriminator of a polymorphic union is identified by Kind and not listed.
    expect(m.slice(0, m.indexOf("\ntype AnimalUnion struct {"))).not.toMatch(/"kind": constant "bird"/);
    // A union with a variant that is not a model shares no properties.
    expect(doc("Mixed")).not.toContain("without an accessor");
  });

  it("are deterministic and independent of declaration order", async () => {
    const code = (order: "models-first" | "union-first") => {
      const models = 'model A { kind: "a"; name: string; size?: int32 = 1; } model B { kind: "b"; name: string; size?: int32 = 2; }';
      const union = "union U { a: A, b: B } model Box { u: U; }";
      return `namespace N; ${order === "models-first" ? models + union : union + models}`;
    };
    const opts = { "default-getters": true, "union-accessors": true };
    const a = await models(code("models-first"), "acc-order-1", opts);
    const b = await models(code("union-first"), "acc-order-2", opts);
    const c = await models(code("models-first"), "acc-order-3", opts);
    expect(b).toBe(a);
    expect(c).toBe(a);
    expect([...a.matchAll(/^func \((?:m|x) (\w+)\) (Get\w*)\(/gm)].map((x) => `${x[1]}.${x[2]}`)).toEqual(["A.GetSize", "B.GetSize", "U.GetName", "U.GetSize"]);
  });

  it("give a union that contains itself no accessors", async () => {
    const m = await models("namespace N; model A { name: string; } union U { a: A, u: U[] } union V { a: A, w: W } union W { b: A, v: V } model Box { u: U; v: V; }", "acc-self", { "union-accessors": true });
    expect(m).toMatch(/^type V struct \{$/m);
    expect(m).toMatch(/^func \(x V\) AsW\(\) \(W, bool\) \{$/m);
    expect(m).not.toMatch(/^func \(x [VW]\) Get/m);
    // U's second variant is an array, not an object: no shared properties either.
    expect(m).not.toMatch(/^func \(x U\) Get/m);
  });
});
