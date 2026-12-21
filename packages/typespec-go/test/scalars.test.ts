/**
 * The boundary of the verified numeric plan (verified/ScalarSpec.dfy, verified/Scalars.dfy).
 *
 * That every number arrives as itself, or is refused, and that what Go writes reads back, is
 * proven relative to a model of the runtime codecs (ScalarSpec.Decode and ScalarSpec.Writes).
 * This test decodes boundary and random number texts with the Go code generated for every
 * numeric scalar and encoding, and compares what Go holds and writes with that model, in exact
 * rational arithmetic. It also checks the statement of the theorem without the model: every
 * value of the TypeSpec type that the wire carries arrives unchanged.
 */
import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";
import { planScalar, type ScalarPlan } from "../src/verified/scalars.js";

// ------------------------------------------------------------------------------------ rationals

interface Q {
  n: bigint;
  d: bigint; // > 0, gcd(n, d) = 1
}

const gcd = (a: bigint, b: bigint): bigint => {
  a = a < 0n ? -a : a;
  while (b) [a, b] = [b, a % b];
  return a;
};
const q = (n: bigint, d = 1n): Q => {
  if (d < 0n) [n, d] = [-n, -d];
  const g = gcd(n, d) || 1n;
  return { n: n / g, d: d / g };
};
const mul = (a: Q, b: Q) => q(a.n * b.n, a.d * b.d);
const div = (a: Q, b: Q) => q(a.n * b.d, a.d * b.n);
const eq = (a: Q, b: Q) => a.n === b.n && a.d === b.d;
const cmp = (a: Q, b: Q) => {
  const x = a.n * b.d - b.n * a.d;
  return x < 0n ? -1 : x > 0n ? 1 : 0;
};
const isInt = (a: Q) => a.d === 1n;
const show = (a: Q) => (a.d === 1n ? `${a.n}` : `${a.n}/${a.d}`);
const parseRat = (s: string): Q => {
  const [n, d] = s.split("/");
  return q(BigInt(n), BigInt(d ?? "1"));
};

/** ScalarSpec.Val: the number a JSON number text denotes. */
function val(t: string): Q | undefined {
  const m = /^(-?)(0|[1-9][0-9]*)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$/.exec(t);
  if (!m) return undefined;
  const frac = m[3] ?? "";
  const e = BigInt(m[4] ?? "0") - BigInt(frac.length);
  let n = BigInt(m[2] + frac);
  if (m[1]) n = -n;
  return e >= 0n ? q(n * 10n ** e) : q(n, 10n ** -e);
}

/** Spec.RoundBinary: round to nearest, ties to even; undefined: it overflows. */
function roundBinary(f32: boolean, x: Q): Q | undefined {
  const [p, emin, emax] = f32 ? [24n, -126n, 127n] : [53n, -1022n, 1023n];
  if (x.n === 0n) return q(0n);
  const neg = x.n < 0n;
  const a = q(neg ? -x.n : x.n, x.d);
  // e = floor(log2 a)
  let e = BigInt(a.n.toString(2).length - a.d.toString(2).length);
  const pow = (k: bigint): Q => (k >= 0n ? q(2n ** k) : q(1n, 2n ** -k));
  while (cmp(a, pow(e)) < 0) e--;
  while (cmp(a, pow(e + 1n)) >= 0) e++;
  const s = (e > emin ? e : emin) - (p - 1n);
  const scaled = div(a, pow(s));
  let m = scaled.n / scaled.d;
  const r = q(scaled.n - m * scaled.d, scaled.d);
  const half = cmp(r, q(1n, 2n));
  if (half > 0 || (half === 0 && m % 2n === 1n)) m++;
  const y = mul(q(m), pow(s));
  if (cmp(y, pow(emax + 1n)) >= 0) return undefined;
  return neg ? q(-y.n, y.d) : y;
}

const INT: Record<string, [bigint, bigint]> = {
  int8: [-(2n ** 7n), 2n ** 7n - 1n],
  int16: [-(2n ** 15n), 2n ** 15n - 1n],
  int32: [-(2n ** 31n), 2n ** 31n - 1n],
  int64: [-(2n ** 63n), 2n ** 63n - 1n],
  uint8: [0n, 2n ** 8n - 1n],
  uint16: [0n, 2n ** 16n - 1n],
  uint32: [0n, 2n ** 32n - 1n],
  uint64: [0n, 2n ** 64n - 1n],
};
const inRange = (k: string, v: Q) => isInt(v) && INT[k][0] <= v.n && v.n <= INT[k][1];
const NS = q(1_000_000_000n);
const unitNs = (p: { unit: "seconds" | "milliseconds" }) => q(p.unit === "seconds" ? 1_000_000_000n : 1_000_000n);

/** ScalarSpec.Decode: the value Go holds (seconds for instants and durations), or undefined. */
function decode(r: ScalarPlan, t: string): Q | undefined {
  const v = val(t);
  if (!v) return undefined;
  switch (r.kind) {
    case "number":
      if (r.go === "float32" || r.go === "float64") {
        const y = roundBinary(r.go === "float32", v);
        return y && (y.n !== 0n || v.n === 0n) ? y : undefined;
      }
      if (r.go === "Integer") return isInt(v) ? v : undefined;
      if (r.go === "Decimal") return v;
      return inRange(r.go, v) ? v : undefined;
    case "instant":
      return inRange(r.wire, v) ? v : undefined;
    case "duration": {
      const ns = mul(v, unitNs(r));
      const wireOk = r.wire === "int32" || r.wire === "int64" ? inRange(r.wire, v) : true;
      return wireOk && inRange("int64", ns) ? div(ns, NS) : undefined;
    }
  }
}

/** ScalarSpec.Writes: Go may write the text t for the held value y. */
function writes(r: ScalarPlan, y: Q, t: string): boolean {
  const v = val(t);
  if (!v) return false;
  switch (r.kind) {
    case "number":
      if (r.go === "float32" || r.go === "float64") {
        const z = roundBinary(r.go === "float32", v);
        return !!z && eq(z, y) && (v.n === 0n) === (y.n === 0n);
      }
      return eq(v, y);
    case "instant":
      return inRange(r.wire, y) && eq(v, y);
    case "duration":
      if (r.wire === "int32" || r.wire === "int64") {
        const units = div(mul(y, NS), unitNs(r));
        return inRange(r.wire, units) && eq(v, units);
      }
      return eq(decode(r, t) ?? q(1n, 3n), y);
  }
}

// -------------------------------------------------------------------------------------- cases

interface Case {
  name: string;
  scalar: string;
  enc?: { encoding?: string; wire: string };
  decorator: string;
  bounded: boolean;
  /** The package it is generated in: default options, integer-type int64 with float-format
   * pydantic, or float-format python-repr. */
  run: "default" | "bounded" | "repr";
}

const NUMBERS = ["int8", "int16", "int32", "int64", "uint8", "uint16", "uint32", "uint64", "safeint", "integer", "float32", "float64", "float", "numeric", "decimal", "decimal128"];
const cases: Case[] = [];
for (const run of ["default", "bounded", "repr"] as const) {
  const bounded = run === "bounded";
  const c = (scalar: string, decorator: string, enc?: Case["enc"]) => cases.push({ name: `c${cases.length}`, scalar, decorator, enc, bounded, run });
  const floats = ["float32", "float64", "float"];
  for (const s of run === "default" ? NUMBERS : run === "bounded" ? ["integer", ...floats] : floats) {
    c(s, "");
    c(s, "@encode(string) ", { wire: "string" });
  }
  if (run !== "default") continue;
  for (const w of ["int32", "int64", "integer", "safeint"]) {
    c("utcDateTime", `@encode(DateTimeKnownEncoding.unixTimestamp, ${w}) `, { encoding: "unixTimestamp", wire: w });
  }
  for (const u of ["seconds", "milliseconds"]) {
    for (const w of ["int32", "int64", "integer", "safeint", "float32", "float64", "float"]) {
      c("duration", `@encode(DurationKnownEncoding.${u}, ${w}) `, { encoding: u, wire: w });
    }
  }
}

// --------------------------------------------------------------------------------------- texts

let seed = 20261221;
const rand = (n: number) => {
  seed = (seed * 1103515245 + 12345) % 2 ** 31;
  return seed % n;
};
const digits = (n: number) => Array.from({ length: n }, (_, i) => (i === 0 ? 1 + rand(9) : rand(10))).join("");

const fixed = [
  "0", "-0", "0.0", "-0.0", "1", "-1", "1.0", "1e2", "1E+2", "100e-2", "1.5", "-2.5", "0.1", "0.5", "1e0",
  "123456789012345678901234567890", "-98765432109876543210.123456789", "1e-400", "1e400", "1e-30", "1e30",
  // float32 and float64 limits: the largest, the first that overflows, subnormals, underflow to zero
  "3.4028235e38", "3.4028236e38", "3.40282356779733661637539395458142568448e38", "1e39", "1.4e-45", "7e-46", "1e-46", "1.1754943e-38",
  "16777216", "16777217", "16777219", "0.1000000000000000055511151231257827", "9007199254740993", "9007199254740992",
  "1.7976931348623157e308", "1.7976931348623159e308", "4.9e-324", "3e-324", "2.4703282292062328e-324", "2e-324",
  // durations: the int64 nanosecond limits in seconds and milliseconds, nanoseconds and below
  "9223372036.854775807", "9223372036.854775808", "-9223372036.854775808", "-9223372036.854775809",
  "9223372036854.775807", "9223372036854.775808", "-9223372036854.775808", "-9223372036854.775809", "0.000000001", "0.0000000001", "1.000000001", "0.000001", "0.0000001",
  "9223372036", "9223372037", "9223372036854", "9223372036855",
];
for (const [lo, hi] of Object.values(INT)) {
  for (const x of [lo - 1n, lo, hi, hi + 1n]) fixed.push(`${x}`, `${x}.0`, `${x}e0`);
}
fixed.push(`${2n ** 53n - 1n}`, `${2n ** 53n}`, `-${2n ** 53n - 1n}`, `-${2n ** 53n}`);
const random: string[] = [];
for (let i = 0; i < 160; i++) {
  const sign = rand(3) === 0 ? "-" : "";
  const d = digits(1 + rand(24));
  const point = rand(2) ? `${d.slice(0, 1 + rand(d.length))}.${d.slice(1)}`.replace(/\.$/, "") : d;
  const exp = rand(3) === 0 ? `e${rand(70) - 35}` : "";
  random.push(`${sign}${point.includes(".") ? point.replace(/^(\d+)\.(\d*)$/, (_, a, b) => (b ? `${a}.${b}` : a)) : point}${exp}`);
}
const texts = [...fixed, ...random].filter((t) => val(t));
// Inside a string: texts that are not JSON numbers are refused too.
const notNumbers = ["+1", ".5", "1.", "01", "1e", " 1", "1 ", "0x10", "Infinity", "NaN", "", "1_000"];

// ------------------------------------------------------------------------------- the TypeSpec domain

/** ScalarSpec.Domain, from the scalar name alone. */
function domain(s: string, x: Q): boolean {
  if (s in INT) return inRange(s, x);
  if (s === "safeint") return isInt(x) && -(2n ** 53n - 1n) <= x.n && x.n <= 2n ** 53n - 1n;
  if (s === "integer") return isInt(x);
  if (s === "float32" || s === "float64") {
    const y = roundBinary(s === "float32", x);
    return !!y && eq(y, x);
  }
  if (s === "utcDateTime" || s === "offsetDateTime") return isInt(mul(x, NS));
  if (s === "duration") return inRange("int64", mul(x, NS));
  return true;
}

// ------------------------------------------------------------------------------------------ Go

const GO = `package gen

import (
	"encoding/json"
	"math/big"
	"os"
	"testing"
	"time"

	tsgo "example.com/gen/tsgo"
)

type out struct {
	Got, Err, Wrote, WErr string
}

func exactOf(v any) string {
	switch x := v.(type) {
	case int8:
		return big.NewInt(int64(x)).String()
	case int16:
		return big.NewInt(int64(x)).String()
	case int32:
		return big.NewInt(int64(x)).String()
	case int64:
		return big.NewInt(x).String()
	case uint8:
		return new(big.Int).SetUint64(uint64(x)).String()
	case uint16:
		return new(big.Int).SetUint64(uint64(x)).String()
	case uint32:
		return new(big.Int).SetUint64(uint64(x)).String()
	case uint64:
		return new(big.Int).SetUint64(x).String()
	case float32:
		return new(big.Rat).SetFloat64(float64(x)).RatString()
	case float64:
		return new(big.Rat).SetFloat64(x).RatString()
	case tsgo.Integer:
		return x.String()
	case tsgo.Decimal:
		return x.Rat().RatString()
	case time.Time:
		r := new(big.Rat).SetFrac(big.NewInt(int64(x.Nanosecond())), big.NewInt(1e9))
		return r.Add(r, new(big.Rat).SetInt64(x.Unix())).RatString()
	case tsgo.Duration:
		d, err := x.Std()
		if err != nil {
			return "error: " + err.Error()
		}
		return new(big.Rat).SetFrac(big.NewInt(int64(d)), big.NewInt(1e9)).RatString()
	}
	return "unknown type"
}

func run[T any](prop, raw string, field func(*S) **T) out {
	var s S
	if err := json.Unmarshal([]byte("{\\""+prop+"\\":"+raw+"}"), &s); err != nil {
		return out{Err: err.Error()}
	}
	p := *field(&s)
	if p == nil {
		return out{Err: "absent"}
	}
	var w S
	*field(&w) = p
	b, err := json.Marshal(&w)
	if err != nil {
		return out{Got: exactOf(*p), WErr: err.Error()}
	}
	return out{Got: exactOf(*p), Wrote: string(b)}
}

type input struct{ Prop, Raw string }

func TestBoundary(t *testing.T) {
	data, _ := os.ReadFile("input.json")
	var in []input
	if err := json.Unmarshal(data, &in); err != nil {
		t.Fatal(err)
	}
	outs := make([]out, len(in))
	for i, x := range in {
		switch x.Prop {
CASES
		}
	}
	b, _ := json.Marshal(outs)
	os.WriteFile("output.json", b, 0o644)
}
`;

const goName = (c: Case) => c.name.toUpperCase();

async function runCases(cs: Case[], label: string, options: Record<string, unknown>) {
  const tsp = `import "@typespec/http";\nusing TypeSpec.Http;\n@service namespace Api;\nmodel S {\n${cs.map((c) => `  ${c.decorator}${c.name}?: ${c.scalar};`).join("\n")}\n}\n@post op echo(@body body: S): S;\n`;
  const { diagnostics, dir } = await generateGoPackage(tsp, label, options);
  expect(diagnostics.filter((d) => d.severity === "error").map((d) => d.message)).toEqual([]);
  const inputs: { Prop: string; Raw: string; c: Case; t: string; quoted: boolean }[] = [];
  for (const c of cs) {
    const quoted = c.enc?.wire === "string";
    for (const t of quoted ? [...texts, ...notNumbers] : texts) inputs.push({ Prop: c.name, Raw: quoted ? JSON.stringify(t) : t, c, t, quoted });
  }
  writeFileSync(join(dir, "input.json"), JSON.stringify(inputs.map(({ Prop, Raw }) => ({ Prop, Raw }))));
  writeFileSync(
    join(dir, "boundary_test.go"),
    GO.replace("CASES", cs.map((c) => `\t\tcase "${c.name}":\n\t\t\touts[i] = run(x.Prop, x.Raw, func(s *S) **${goType(c)} { return &s.${goName(c)} })`).join("\n")),
  );
  const r = runGo(dir, ["test", "-count=1", "."]);
  expect(r.output).toMatch(/^ok/m);
  const outs: { Got: string; Err: string; Wrote: string; WErr: string }[] = JSON.parse((await import("node:fs")).readFileSync(join(dir, "output.json"), "utf8"));
  return inputs.map((x, i) => ({ ...x, out: outs[i] }));
}

function goType(c: Case): string {
  const p = planScalar(c.scalar, c.enc, c.bounded)!;
  if (p.kind === "instant") return "time.Time";
  if (p.kind === "duration") return "tsgo.Duration";
  return p.go === "Integer" ? "tsgo.Integer" : p.go === "Decimal" ? "tsgo.Decimal" : p.go;
}

describe("numbers: the boundary of the verified plan", () => {
  it("plans every numeric scalar and encoding, and only those", () => {
    for (const c of cases) expect(planScalar(c.scalar, c.enc, c.bounded), `${c.decorator}${c.scalar}`).toBeDefined();
    for (const [s, enc] of [
      ["duration", { encoding: "seconds", wire: "uint8" }],
      ["duration", { encoding: "seconds", wire: "int16" }],
      ["utcDateTime", { encoding: "unixTimestamp", wire: "float64" }],
      ["utcDateTime", { encoding: "unixTimestamp", wire: "uint32" }],
      ["int32", { encoding: "custom", wire: "string" }],
      ["string", undefined],
      ["utcDateTime", undefined],
    ] as const) {
      expect(planScalar(s, enc, false), `${s} ${JSON.stringify(enc)}`).toBeUndefined();
    }
  });

  it("decodes and writes as ScalarSpec says, and every value of the type arrives unchanged", async () => {
    const results = [
      ...(await runCases(cases.filter((c) => c.run === "default"), "scalars-boundary", {})),
      ...(await runCases(cases.filter((c) => c.run === "bounded"), "scalars-bounded", { "integer-type": "int64", "float-format": "pydantic" })),
      ...(await runCases(cases.filter((c) => c.run === "repr"), "scalars-repr", { "float-format": "python-repr" })),
    ];
    let accepted = 0;
    let faithful = 0;
    const problems: string[] = [];
    const check = (ok: boolean, message: string) => {
      if (!ok) problems.push(message);
      return ok;
    };
    for (const { c, t, quoted, out } of results) {
      const r = planScalar(c.scalar, c.enc, c.bounded)!;
      const what = `${c.decorator}${c.scalar}${c.run === "default" ? "" : ` (${c.run === "bounded" ? "integer-type int64, float-format pydantic" : "float-format python-repr"})`} reading ${quoted ? JSON.stringify(t) : t}`;
      const want = decode(r, t);
      if (!want) {
        check(out.Err !== "", `${what}: Go accepts it as ${out.Got}, the model refuses it`);
        continue;
      }
      if (!check(out.Err === "", `${what}: Go refuses it (${out.Err}), the model gives ${show(want)}`)) continue;
      accepted++;
      if (!check(!out.Got.startsWith("error"), `${what}: Go holds a value it cannot use: ${out.Got}`)) continue;
      const got = parseRat(out.Got);
      if (!check(eq(got, want), `${what}: Go holds ${show(got)}, the model ${show(want)}`)) continue;
      // The theorem without the model: a value of the TypeSpec type arrives as itself, only
      // TypeSpec's float is rounded (to a float64).
      const x = val(t)!;
      const sent = r.kind === "duration" ? div(mul(x, unitNs(r)), NS) : x;
      if (domain(c.scalar, sent)) {
        faithful++;
        check(eq(got, c.scalar === "float" ? roundBinary(false, sent)! : sent), `${what}: a value of the type changed to ${show(got)}`);
      }
      // Writing: what Go writes is what the model allows, and it reads back as the same value.
      if (out.WErr) {
        // Only a float duration that is not exactly a float of the unit is refused on writing.
        check(r.kind === "duration" && (r.wire === "float32" || r.wire === "float64"), `${what}: writing ${show(got)} fails: ${out.WErr}`);
        continue;
      }
      const m = /^\{"[a-z0-9]+":(.*)\}$/.exec(out.Wrote);
      if (!check(!!m, `${what}: wrote ${out.Wrote}`)) continue;
      const written = quoted ? JSON.parse(m![1]) : m![1];
      check(writes(r, got, written), `${what}: wrote ${written}, which the model does not allow for ${show(got)}`);
      const back = decode(r, written);
      check(!!back && eq(back, got), `${what}: wrote ${written}, which reads back as ${back ? show(back) : "an error"}`);
    }
    expect(problems.slice(0, 60)).toEqual([]);
    expect(accepted).toBeGreaterThan(3000);
    expect(faithful).toBeGreaterThan(2000);
  }, 600_000);
});
