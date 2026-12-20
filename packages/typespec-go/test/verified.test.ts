/**
 * The boundary of the verified constraint code (verified/*.dfy).
 *
 * What Lower and MergeConstraints compute is proven, for every input; these tests do not
 * re-check it. They cover what the proofs cannot: that the compiled Dafny runs under Node, and
 * that the glue (src/verified/constraints.ts) converts values into Dafny and back faithfully:
 * every kind of check, numbers beyond 2^53, decimal and Unicode texts, and errors. And one part
 * of the trusted model is executable, so it is compared with Go itself: GoModel.Utf8Decode, a
 * transcription of Go's UTF-8 decoder (what utf8.RuneCountInString counts, and how
 * encoding/json reads a Go string).
 */
import BigNumber from "bignumber.js";
import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { generateGoPackage, runGo } from "../src/testing/index.js";
import dafny from "../src/verified/dafny.generated.js";
import { type CheckedType, type DeclaredConstraints, lowerConstraints, mergeDeclared } from "../src/verified/constraints.js";

const none: DeclaredConstraints = { patterns: [] };

function lower(t: CheckedType, c: Partial<DeclaredConstraints>) {
  return lowerConstraints(t, { ...none, ...c });
}

function checks(t: CheckedType, c: Partial<DeclaredConstraints>) {
  const r = lower(t, c);
  if (!r.ok) throw new Error(r.error);
  return r.checks;
}

describe("lowering, through the glue", () => {
  it("converts every kind of check", () => {
    expect(checks({ kind: "string" }, { minLength: 1, maxLength: 2, patterns: ["^a"] })).toEqual([
      { kind: "minLength", n: 1n },
      { kind: "maxLength", n: 2n },
      { kind: "pattern", pattern: "^a" },
    ]);
    expect(checks({ kind: "slice" }, { minItems: 0, maxItems: 3 })).toEqual([
      { kind: "minItems", n: 0n },
      { kind: "maxItems", n: 3n },
    ]);
    expect(checks({ kind: "int", int: "int32" }, { minExclusive: "1", max: "300" })).toEqual([
      { kind: "intBound", int: "int32", isMax: false, exclusive: true, bound: 1n },
      { kind: "intBound", int: "int32", isMax: true, exclusive: false, bound: 300n },
    ]);
    expect(checks({ kind: "float", f32: true }, { minExclusive: "0.5" })).toEqual([
      { kind: "floatBound", f32: true, isMax: false, exclusive: true, text: "0.5" },
    ]);
    expect(checks({ kind: "float", f32: false }, { max: "-0.25" })).toEqual([
      { kind: "floatBound", f32: false, isMax: true, exclusive: false, text: "-0.25" },
    ]);
  });

  it("converts every exact conversion", () => {
    expect(checks({ kind: "big", big: "Integer" }, { min: "7" })).toEqual([
      { kind: "exactBound", conv: "integer", isMax: false, exclusive: false, text: "7" },
    ]);
    expect(checks({ kind: "big", big: "Decimal" }, { maxExclusive: "0.1" })).toEqual([
      { kind: "exactBound", conv: "decimal", isMax: true, exclusive: true, text: "0.1" },
    ]);
    // a bound that is no value of the integer type
    expect(checks({ kind: "int", int: "int8" }, { minExclusive: "1.5" })).toEqual([
      { kind: "exactBound", conv: "int64", isMax: false, exclusive: true, text: "1.5" },
    ]);
    expect(checks({ kind: "int", int: "uint16" }, { max: "-1" })).toEqual([
      { kind: "exactBound", conv: "uint64", isMax: true, exclusive: false, text: "-1" },
    ]);
    // a minimum beyond the largest float32
    expect(checks({ kind: "float", f32: true }, { min: "1" + "0".repeat(39) })).toEqual([
      { kind: "exactBound", conv: "float64", isMax: false, exclusive: false, text: "1" + "0".repeat(39) },
    ]);
  });

  it("passes every Go integer type through", () => {
    for (const int of ["int8", "int16", "int32", "int64", "uint8", "uint16", "uint32", "uint64"] as const) {
      expect(checks({ kind: "int", int }, { max: "100" })).toEqual([{ kind: "intBound", int, isMax: true, exclusive: false, bound: 100n }]);
    }
  });

  it("keeps integers beyond 2^53 exact", () => {
    expect(checks({ kind: "int", int: "int64" }, { min: "-9223372036854775807", maxExclusive: "9223372036854775807" })).toEqual([
      { kind: "intBound", int: "int64", isMax: false, exclusive: false, bound: -9223372036854775807n },
      { kind: "intBound", int: "int64", isMax: true, exclusive: true, bound: 9223372036854775807n },
    ]);
    expect(checks({ kind: "int", int: "uint64" }, { max: "18446744073709551614" })).toEqual([
      { kind: "intBound", int: "uint64", isMax: true, exclusive: false, bound: 18446744073709551614n },
    ]);
  });

  it("passes decimal texts and exponents through unchanged", () => {
    expect(checks({ kind: "big", big: "Decimal" }, { min: "-2.5e-1", max: "1E+30" })).toEqual([
      { kind: "exactBound", conv: "decimal", isMax: false, exclusive: false, text: "-2.5e-1" },
      { kind: "exactBound", conv: "decimal", isMax: true, exclusive: false, text: "1E+30" },
    ]);
  });

  it("passes Unicode pattern texts through unchanged", () => {
    const patterns = ["^é+$", "😀{2}", "\\u0041"];
    expect(checks({ kind: "string" }, { patterns })).toEqual(patterns.map((pattern) => ({ kind: "pattern", pattern })));
  });

  it("returns the lowering's errors", () => {
    expect(lower({ kind: "int", int: "int32" }, { minLength: 1 })).toEqual({ ok: false, error: "string constraints apply to strings only" });
    expect(lower({ kind: "string" }, { maxLength: 2147483648 })).toMatchObject({ ok: false, error: expect.stringMatching(/32-bit/) });
    expect(lower({ kind: "int", int: "int32" }, { min: "1." })).toMatchObject({ ok: false, error: expect.stringMatching(/not a decimal number/) });
    expect(lower({ kind: "float", f32: false }, { min: "1e3" })).toMatchObject({ ok: false, error: expect.stringMatching(/canonical/) });
  });

  it("refuses limits the Dafny types cannot hold", () => {
    expect(() => lower({ kind: "string" }, { minLength: -1 })).toThrow(/not a natural number/);
    expect(() => lower({ kind: "string" }, { minLength: 1.5 })).toThrow(/not a natural number/);
  });
});

describe("merging, through the glue", () => {
  it("converts every field back", () => {
    const a: DeclaredConstraints = { minLength: 1, maxLength: 10, patterns: ["^a", "é"], minItems: 2, maxItems: 9, min: "1", minExclusive: "0", max: "100", maxExclusive: "1e3" };
    const b: DeclaredConstraints = { minLength: 3, maxLength: 5, patterns: ["é", "z$"], minItems: 1, maxItems: 4, min: "0.5", minExclusive: "2", max: "99.5", maxExclusive: "2e3" };
    expect(mergeDeclared(a, b)).toEqual({
      minLength: 3,
      maxLength: 5,
      patterns: ["^a", "é", "z$"],
      minItems: 2,
      maxItems: 4,
      min: "1",
      minExclusive: "2",
      max: "99.5",
      maxExclusive: "1e3",
    });
  });

  it("keeps absent constraints absent", () => {
    expect(mergeDeclared(none, { patterns: [], max: "5" })).toEqual({
      minLength: undefined,
      maxLength: undefined,
      patterns: [],
      minItems: undefined,
      maxItems: undefined,
      min: undefined,
      minExclusive: undefined,
      max: "5",
      maxExclusive: undefined,
    });
  });

  it("refuses bounds that are not decimal numbers", () => {
    expect(() => mergeDeclared({ patterns: [], min: "x" }, none)).toThrow(/not a decimal number/);
  });
});

const UTF8_REFERENCE = [
  "package main",
  "",
  "import (",
  '\t"encoding/hex"',
  '\t"encoding/json"',
  '\t"os"',
  ")",
  "",
  "func main() {",
  "\tvar in []string",
  "\tif err := json.NewDecoder(os.Stdin).Decode(&in); err != nil {",
  "\t\tpanic(err)",
  "\t}",
  "\tout := make([][]rune, len(in))",
  "\tfor i, h := range in {",
  "\t\tb, err := hex.DecodeString(h)",
  "\t\tif err != nil {",
  "\t\t\tpanic(err)",
  "\t\t}",
  "\t\tout[i] = []rune(string(b))",
  "\t}",
  "\t_ = json.NewEncoder(os.Stdout).Encode(out)",
  "}",
  "",
].join("\n");

describe("the trusted model, against Go", () => {
  it("decodes UTF-8 as Go does", () => {
    // every 1- and 2-byte sequence; 3- and 4-byte sequences with every second byte and the
    // continuation-range boundaries after it; each also cut short
    const edge = [0x00, 0x7f, 0x80, 0x8f, 0x90, 0x9f, 0xa0, 0xbf, 0xc0, 0xff];
    const corpus: number[][] = [];
    for (let a = 0; a < 256; a++) for (let b = 0; b < 256; b++) corpus.push([a, b]);
    for (let a = 0; a < 256; a++) corpus.push([a]);
    const leads3 = [0xc2, 0xdf, ...Array.from({ length: 16 }, (_, i) => 0xe0 + i)];
    for (const a of leads3) for (let b = 0; b < 256; b++) for (const c of edge) corpus.push([a, b, c], [a, b, c, 0x41]);
    for (const a of [0xef, 0xf0, 0xf1, 0xf3, 0xf4, 0xf5]) {
      for (let b = 0; b < 256; b++) for (const c of [0x7f, 0x80, 0xbf, 0xc0]) for (const d of [0x7f, 0x80, 0xbf, 0xc0]) corpus.push([a, b, c, d], [a, b, c]);
    }
    const dir = join(import.meta.dirname, ".tmp", "utf8ref");
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, "go.mod"), "module utf8ref\n\ngo 1.24\n");
    writeFileSync(join(dir, "main.go"), UTF8_REFERENCE);
    const hex = corpus.map((bs) => Buffer.from(bs).toString("hex"));
    const ref: number[][] = JSON.parse(execFileSync("go", ["run", "."], { cwd: dir, input: JSON.stringify(hex), encoding: "utf8", maxBuffer: 1 << 28, env: { ...process.env, GOWORK: "off" } }));
    const { _dafny, GoModel } = dafny;
    const model = (bs: number[]): number[] => [...GoModel.__default.Utf8Decode(_dafny.Seq.of(...bs.map((b) => new BigNumber(b)))).Elements].map((c: any) => c.toNumber());
    const mismatches = corpus.filter((bs, i) => JSON.stringify(model(bs)) !== JSON.stringify(ref[i]));
    expect(mismatches.slice(0, 5).map((bs) => ({ bytes: Buffer.from(bs).toString("hex"), model: model(bs), go: ref[corpus.indexOf(bs)] }))).toEqual([]);
    expect(corpus.length).toBeGreaterThan(150000);
  });
});

const BOUNDS_TSP = `
@maxValue(0.1) scalar tenth extends float32;
model M {
  f32?: float32 = 0;
  @maxValue(0.1) cap?: float32;
  s?: tenth;
  @minValueExclusive(0.1) @maxValue(0.3) ratio?: float64;
  @minValueExclusive(-2) @maxValueExclusive(3) small?: int8;
  @maxValue(18446744073709551615) all?: uint64;
}
`;

// Each case: JSON in, the reports Validate gives (path, keyword, exact limit), in order.
const BOUNDS_GO = String.raw`package gen

import (
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"reflect"
	"testing"

	"example.com/gen/tsgo"
)

func limit(x any) string {
	switch x := x.(type) {
	case float32:
		return new(big.Rat).SetFloat64(float64(x)).RatString()
	case float64:
		return new(big.Rat).SetFloat64(x).RatString()
	case string:
		r, _ := new(big.Rat).SetString(x)
		return r.RatString()
	}
	return fmt.Sprint(x)
}

func TestBounds(t *testing.T) {
	// the limit of a float bound is the bound rounded to the type (Spec.LimitOf)
	f32tenth := new(big.Rat).SetFloat64(float64(float32(0.1))).RatString()
	f64 := func(x float64) string { return new(big.Rat).SetFloat64(x).RatString() }
	cases := []struct {
		in   string
		want []string
	}{
		{` + "`" + `{"cap":0.1,"s":0.1,"ratio":0.3,"small":-1,"all":18446744073709551615}` + "`" + `, nil},
		{` + "`" + `{"cap":0.10000001,"s":0.10000001}` + "`" + `, []string{"/cap maximum " + f32tenth, "/s maximum " + f32tenth}},
		{` + "`" + `{"cap":0.100000001}` + "`" + `, nil}, // rounds to float32(0.1)
		{` + "`" + `{"ratio":0.1}` + "`" + `, []string{"/ratio exclusiveMinimum " + f64(0.1)}},
		{` + "`" + `{"ratio":0.30000000000000004}` + "`" + `, []string{"/ratio maximum " + f64(0.3)}},
		{` + "`" + `{"small":-2}` + "`" + `, []string{"/small exclusiveMinimum -2"}},
		{` + "`" + `{"small":3}` + "`" + `, []string{"/small exclusiveMaximum 3"}},
	}
	for _, c := range cases {
		var m M
		if err := json.Unmarshal([]byte(c.in), &m); err != nil {
			t.Fatalf("%s: %v", c.in, err)
		}
		var got []string
		var es tsgo.ValidationErrors
		if err := m.Validate(); errors.As(err, &es) {
			for _, e := range es {
				got = append(got, e.Path+" "+e.Constraint+" "+limit(e.Limit))
			}
		} else if err != nil {
			t.Fatalf("%s: %v", c.in, err)
		}
		if !reflect.DeepEqual(got, c.want) {
			t.Errorf("%s: reports %q, want %q", c.in, got, c.want)
		}
	}
}
`;

describe("the generated checks, end to end", () => {
  it("report each bound with its keyword and limit, compared in the property's type", async () => {
    const r = await generateGoPackage(BOUNDS_TSP, "verified-bounds");
    expect(r.diagnostics.filter((d) => d.severity === "error").map((d) => d.message)).toEqual([]);
    writeFileSync(join(r.dir, "bounds_test.go"), BOUNDS_GO);
    const test = runGo(r.dir, ["test", "-count=1", "."]);
    expect(test.ok, test.output).toBe(true);
  });
});
