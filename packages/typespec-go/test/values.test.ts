/**
 * The boundary of the verified value checks (verified/ValueSpec.dfy, verified/Values.dfy).
 *
 * That a Go value passes the check of its scalar exactly when it is a value of the scalar, and
 * that Go holds the members of enums exactly, is proven relative to a model of the runtime
 * helpers (ValueSpec.Accepts) and of what TypeSpec gives for members. This test runs the
 * generated Go: it compares tsgo.SafeInt, tsgo.Finite and tsgo.Decimal128 with the definitions
 * of the TypeSpec scalars, computed here in exact arithmetic (decimal128 straight from IEEE
 * 754: a coefficient below 10^34 times 10^q, -6176 <= q <= 6111), and checks that every member
 * of an enum decodes, validates and writes back as itself while its neighbours are refused.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";
import { enumBase } from "../src/verified/values.js";

// ------------------------------------------------------------------------------- decimal128

/** The exact value of a JSON number text: n × 10^e with n an integer. */
function decimal(t: string): { n: bigint; e: bigint } {
  const m = /^(-?)(0|[1-9][0-9]*)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$/.exec(t)!;
  const frac = m[3] ?? "";
  const n = BigInt(m[1] + m[2] + frac);
  return { n, e: BigInt(m[4] ?? "0") - BigInt(frac.length) };
}

/**
 * IEEE 754 decimal128: x = c × 10^q with |c| < 10^34 and -6176 <= q <= 6111. A larger q needs a
 * smaller coefficient, so x is one exactly when it is with the largest q that keeps c an integer
 * and q <= 6111.
 */
function isDecimal128(t: string): boolean {
  let { n, e } = decimal(t);
  if (n === 0n) return true;
  while (n % 10n === 0n) [n, e] = [n / 10n, e + 1n];
  // x = n × 10^e, n without trailing zeros: the largest q is min(e, 6111).
  const q = e < 6111n ? e : 6111n;
  const c = n * 10n ** (e - q);
  return q >= -6176n && (c < 0n ? -c : c) < 10n ** 34n;
}

const nines = (k: number) => "9".repeat(k);
const DECIMALS = [
  "0",
  "0.0e-9000",
  "1",
  "-1",
  nines(34),
  "-" + nines(34),
  nines(35),
  nines(34) + "0",
  "1" + "0".repeat(40),
  "1234567890123456789012345678901234",
  "12345678901234567890123456789012345",
  "1.234567890123456789012345678901234",
  "1.2345678901234567890123456789012345",
  "1e6144",
  "1e6145",
  "-1e6144",
  "9.999999999999999999999999999999999e6144",
  "9.9999999999999999999999999999999999e6144",
  nines(34) + "e6111",
  nines(34) + "e6112",
  "1e6111",
  "1e6112",
  "1e-6176",
  "1e-6177",
  "-1e-6176",
  "10e-6177",
  "15e-6177",
  "1.5e-6176",
  "1.5e-6175",
  nines(34) + "e-6176",
  nines(34) + "e-6177",
  nines(34) + "e-6142",
  "1e-6143",
  "0.000001",
  "123.456",
];
// Random decimals near the edges of the digit count and of the exponent range.
for (let i = 0; i < 200; i++) {
  const k = 30 + Math.floor(Math.random() * 8);
  let d = String(1 + Math.floor(Math.random() * 9));
  for (let j = 1; j < k; j++) d += String(Math.floor(Math.random() * 10));
  if (Math.random() < 0.3) d = d.replace(/.{1,4}$/, (s) => "0".repeat(s.length));
  const edge = [6111, 6144, -6176, -6143][i % 4];
  const e = edge + Math.floor(Math.random() * 80) - 40;
  DECIMALS.push(`${Math.random() < 0.5 ? "-" : ""}${d}e${e}`);
}

/** Two number texts denote the same number. */
function sameNumber(a: string, b: string): boolean {
  const x = decimal(a);
  const y = decimal(b);
  const e = x.e < y.e ? x.e : y.e;
  return x.n * 10n ** (x.e - e) === y.n * 10n ** (y.e - e);
}

// ------------------------------------------------------------------------------------- enums

interface EnumCase {
  name: string;
  members: string[]; // TypeSpec literal texts
  base: string;
  outside: string[]; // numbers that are not members
}

const MAX64 = 2n ** 63n - 1n;
const ENUMS: EnumCase[] = [
  { name: "Ints", members: [`${MAX64}`, `${-MAX64 - 1n}`, "0"], base: "int64", outside: [`${MAX64 - 1n}`, `${-MAX64}`, "1"] },
  { name: "Unsigned", members: [`${2n ** 64n - 1n}`, `${2n ** 63n + 2048n}`], base: "uint64", outside: [`${2n ** 64n - 2n}`, `${2n ** 63n + 2047n}`, "0"] },
  { name: "Mixed", members: ["0.5", `${2n ** 53n}`, `${-(2n ** 53n)}`, "-0.25"], base: "float64", outside: ["0.25", "1", `${2n ** 53n - 1n}`] },
  { name: "Small", members: ["1", "2", "3"], base: "int64", outside: ["0", "4"] },
];
const REFUSED = [
  ["0.5", `${2n ** 53n + 1n}`],
  ["-1", `${2n ** 64n - 1n}`],
  [`${2n ** 64n}`],
];

// ------------------------------------------------------------------------------------------ Go

const GO = `package gen

import (
	"encoding/json"
	"math"
	"os"
	"strconv"
	"testing"

	tsgo "example.com/gen/tsgo"
)

type result struct {
	Valid bool
	Err   string
	Wrote string
}

func check[T interface{ Validate() error }](v T) result {
	if err := v.Validate(); err != nil {
		return result{Err: err.Error()}
	}
	return result{Valid: true}
}

func decode[T interface{ Validate() error }](raw string) result {
	var v T
	if err := json.Unmarshal([]byte(raw), &v); err != nil {
		return result{Err: "decode: " + err.Error()}
	}
	r := check(v)
	b, err := json.Marshal(v)
	if err != nil {
		r.Wrote = "error: " + err.Error()
	} else {
		r.Wrote = string(b)
	}
	return r
}

type inputs struct {
	SafeInts []string
	Decimals []string
	Enums    []struct{ Name, Raw string }
}

func TestValues(t *testing.T) {
	data, _ := os.ReadFile("input.json")
	var in inputs
	if err := json.Unmarshal(data, &in); err != nil {
		t.Fatal(err)
	}
	out := map[string][]result{}
	for _, x := range in.SafeInts {
		n, err := strconv.ParseInt(x, 10, 64)
		if err != nil {
			t.Fatal(err)
		}
		out["safeint"] = append(out["safeint"], check(&S{Si: n}))
	}
	for _, f := range []float64{0, 1.5, -2, math.MaxFloat64, math.SmallestNonzeroFloat64, math.NaN(), math.Inf(1), math.Inf(-1)} {
		out["float32"] = append(out["float32"], check(&S{F32: float32(f)}))
		out["float64"] = append(out["float64"], check(&S{F64: f}))
		out["float"] = append(out["float"], check(&S{Fl: f}))
	}
	for _, x := range in.Decimals {
		d, err := tsgo.ParseDecimal(x)
		if err != nil {
			out["decimal128"] = append(out["decimal128"], result{Err: "parse: " + err.Error()})
			continue
		}
		out["decimal128"] = append(out["decimal128"], check(&S{D128: d}))
	}
	for _, x := range in.Enums {
		var r result
		switch x.Name {
ENUMS
		}
		out["enum"] = append(out["enum"], r)
	}
	b, _ := json.Marshal(out)
	os.WriteFile("output.json", b, 0o644)
}
`;

const SAFE = [0n, 1n, -1n, 2n ** 53n - 1n, 2n ** 53n, -(2n ** 53n - 1n), -(2n ** 53n), MAX64, -MAX64 - 1n];
// The floats of the Go test, in order.
const FLOATS = [0, 1.5, -2, Number.MAX_VALUE, Number.MIN_VALUE, NaN, Infinity, -Infinity];

describe("value checks: the boundary of the verified plan", () => {
  it("chooses the Go type of enum members as Values.EnumBase", () => {
    expect(enumBase(["a", "b"])).toBe("string");
    expect(enumBase([true])).toBe("boolean");
    expect(enumBase([1, 2n ** 63n - 1n])).toBe("int64");
    expect(enumBase([2n ** 64n - 1n, 0])).toBe("uint64");
    expect(enumBase([0.5, 2n ** 53n])).toBe("float64");
    expect(enumBase([0.5, 2n ** 53n + 1n])).toBeUndefined();
    expect(enumBase([-1, 2n ** 64n - 1n])).toBeUndefined();
    expect(enumBase(["a", 1])).toBeUndefined();
  });

  it("refuses members that no Go type holds exactly", async () => {
    for (const [i, ms] of REFUSED.entries()) {
      const tsp = `@service namespace Api;\nmodel R { v: ${ms.join(" | ")}; }\n@post op echo(@body body: R): R;\n`;
      const { diagnostics } = await generateGoPackage(`import "@typespec/http";\nusing TypeSpec.Http;\n${tsp}`, `values-refused-${i}`);
      expect(diagnostics.map((d) => d.message).join("\n")).toMatch(/exceeds the range of a native Go integer constant/);
    }
  });

  it("checks values as the TypeSpec scalars define them, and holds enum members exactly", async () => {
    const tsp = [
      `import "@typespec/http";`,
      `using TypeSpec.Http;`,
      `@service namespace Api;`,
      `model S { si: safeint; f32: float32; f64: float64; fl: float; d128: decimal128; }`,
      ...ENUMS.map((e) => `model ${e.name} { v: ${e.members.join(" | ")}; }`),
      `@post op echo(@body body: S): S;`,
      ...ENUMS.map((e) => `@post @route("/${e.name}") op echo${e.name}(@body body: ${e.name}): ${e.name};`),
    ].join("\n");
    const { diagnostics, dir } = await generateGoPackage(tsp, "values");
    expect(diagnostics.filter((d) => d.severity === "error").map((d) => d.message)).toEqual([]);

    const enumInputs: { Name: string; Raw: string; member: boolean; text: string }[] = [];
    for (const e of ENUMS) {
      for (const m of e.members) enumInputs.push({ Name: e.name, Raw: `{"v":${m}}`, member: true, text: m });
      for (const m of e.outside) enumInputs.push({ Name: e.name, Raw: `{"v":${m}}`, member: false, text: m });
    }
    writeFileSync(
      join(dir, "input.json"),
      JSON.stringify({ SafeInts: SAFE.map(String), Decimals: DECIMALS, Enums: enumInputs.map(({ Name, Raw }) => ({ Name, Raw })) }),
    );
    writeFileSync(join(dir, "values_test.go"), GO.replace("ENUMS", ENUMS.map((e) => `\t\tcase "${e.name}":\n\t\t\tr = decode[*${e.name}](x.Raw)`).join("\n")));
    const r = runGo(dir, ["test", "-count=1", "."]);
    expect(r.output).toMatch(/^ok/m);
    const out: Record<string, { Valid: boolean; Err: string; Wrote: string }[]> = JSON.parse(readFileSync(join(dir, "output.json"), "utf8"));

    const problems: string[] = [];
    SAFE.forEach((x, i) => {
      const want = -(2n ** 53n - 1n) <= x && x <= 2n ** 53n - 1n;
      if (out.safeint[i].Valid !== want) problems.push(`safeint ${x}: valid ${out.safeint[i].Valid}, want ${want}`);
    });
    for (const s of ["float32", "float64", "float"]) {
      FLOATS.forEach((f, i) => {
        // The Go value is float32(f) for float32: math.MaxFloat64 becomes an infinity.
        const want = Number.isFinite(s === "float32" ? Math.fround(f) : f);
        if (out[s][i].Valid !== want) problems.push(`${s} #${i}: valid ${out[s][i].Valid}, want ${want}`);
      });
    }
    DECIMALS.forEach((t, i) => {
      const got = out.decimal128[i];
      if (got.Err.startsWith("parse:")) problems.push(`decimal128 ${t}: ${got.Err}`);
      else if (got.Valid !== isDecimal128(t)) problems.push(`decimal128 ${t}: valid ${got.Valid}, want ${isDecimal128(t)}`);
    });
    enumInputs.forEach((x, i) => {
      const got = out.enum[i];
      if (x.member) {
        const wrote = got.Wrote.match(/^\{"v":(.*)\}$/)?.[1];
        const same = wrote !== undefined && sameNumber(wrote, x.text);
        if (!got.Valid || !same) problems.push(`${x.Name} member ${x.text}: valid ${got.Valid}, wrote ${got.Wrote} ${got.Err}`);
      } else if (got.Valid) problems.push(`${x.Name} ${x.text} is not a member but is valid`);
    });
    for (const e of ENUMS) {
      const go = readFileSync(join(dir, "models.go"), "utf8");
      if (!new RegExp(`type ${e.name}V ${e.base}\\b`).test(go)) problems.push(`${e.name}: expected Go type ${e.base}`);
    }
    expect(problems).toEqual([]);
  }, 600_000);
});
