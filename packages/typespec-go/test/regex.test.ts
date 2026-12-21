/**
 * The boundary of the verified translation of patterns (verified/RegexSpec.dfy, verified/Regex.dfy).
 *
 * That the translation matches the same strings is proven relative to RegexSpec's model of the two
 * languages. These tests run the same patterns on the same strings with three engines:
 *  - V8, on the pattern itself;
 *  - RegexSpec.EcmaTest, the model of ECMAScript, on the parsed pattern;
 *  - Go's regexp package, on the printed translation.
 * The first two agreeing checks the model of ECMAScript; all three agreeing checks, with the
 * proof, the model of Go and the printer.
 */
import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import BigNumber from "bignumber.js";
import { describe, expect, it } from "vitest";
import { describePattern, translateEcmaRegex } from "../src/regex.js";
import dafny from "../src/verified/dafny.generated.js";
import { toEcma } from "../src/verified/regex.js";

const { _dafny, RegexSpec } = dafny;

const GO = `package main

import (
	"encoding/json"
	"fmt"
	"os"
	"regexp"
)

func main() {
	var in struct{ Patterns, Texts []string }
	if err := json.NewDecoder(os.Stdin).Decode(&in); err != nil {
		panic(err)
	}
	out := make([]string, len(in.Patterns))
	for i, p := range in.Patterns {
		re, err := regexp.Compile(p)
		if err != nil {
			out[i] = "error"
			continue
		}
		b := make([]byte, len(in.Texts))
		for j, t := range in.Texts {
			b[j] = '0'
			if re.MatchString(t) {
				b[j] = '1'
			}
		}
		out[i] = string(b)
	}
	b, err := json.Marshal(out)
	if err != nil {
		panic(err)
	}
	fmt.Println(string(b))
}
`;

/** For each Go expression, whether it matches each text ("1" or "0"), or "error". */
function goMatches(patterns: string[], texts: string[]): string[] {
  const dir = join(import.meta.dirname, ".tmp", "regex-go");
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "main.go"), GO);
  writeFileSync(join(dir, "go.mod"), "module example.com/regex\n\ngo 1.24\n");
  const input = JSON.stringify({ Patterns: patterns, Texts: texts });
  return JSON.parse(execFileSync("go", ["run", "."], { cwd: dir, input, encoding: "utf8", maxBuffer: 1 << 28, env: { ...process.env, GOWORK: "off" } }));
}

/** Deterministic random numbers (mulberry32). */
function random(seed: number): (n: number) => number {
  return (n) => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return Math.floor((((t ^ (t >>> 14)) >>> 0) / 4294967296) * n);
  };
}

const ATOMS = ["a", "b", "1", "é", "\\n", ".", "\\d", "\\D", "\\w", "\\W", "\\s", "\\S", "[ab]", "[^a]", "[a-b1]", "[^\\d]", "[\\w-]", "[]", "[^]", "\\p{L}", "\\P{L}", "\\u{61}", "\\x62", "\\{", "\\cJ"];
const ASSERTIONS = ["^", "$", "\\b", "\\B"];
const COUNTS = ["*", "+", "?", "*?", "+?", "{0}", "{1}", "{2}", "{01}", "{002}", "{0,}", "{1,}", "{2,}", "{0,1}", "{1,2}", "{0,02}", "{2,3}?"];

function pattern(rnd: (n: number) => number, depth: number): string {
  const pick = (xs: string[]) => xs[rnd(xs.length)];
  const group = () => `(${pick(["", "?:", "?<n>"]).replace("n", `n${rnd(1e9)}`)}${pattern(rnd, depth - 1)})`;
  const item = (): string => {
    const r = rnd(10);
    if (r < 2) return pick(ASSERTIONS);
    const atom = depth > 0 && r < 6 ? group() : pick(ATOMS);
    return rnd(2) ? atom + pick(COUNTS) : atom;
  };
  return Array.from({ length: 1 + (rnd(3) === 0 ? rnd(3) : 0) }, () => Array.from({ length: rnd(4) }, item).join("")).join("|");
}

/** Every string of up to three of these characters. */
const TEXTS = (() => {
  let last = [""];
  const all = [""];
  for (let i = 0; i < 3; i++) all.push(...(last = last.flatMap((t) => ["a", "b", "1", "é", "\n", "{"].map((c) => t + c))));
  return all;
})();
/** The model is slow to run: it gets the shorter texts and some of the others. */
const MODEL_TEXTS = TEXTS.filter((t, i) => [...t].length < 3 || i % 11 === 0);
const modelTexts = MODEL_TEXTS.map((t) => _dafny.Seq.of(...[...t].map((c) => new BigNumber(c.codePointAt(0)!))));

const bits = <T>(xs: T[], test: (x: T) => boolean) => xs.map((x) => (test(x) ? "1" : "0")).join("");

describe("patterns in ECMAScript, the model and Go", () => {
  it("match the same strings", () => {
    const rnd = random(7);
    const quantified = [...ATOMS, "(?:)", "(?:^)", "(?:a|)", "(?:a?)", "(?:\\b|a)"].flatMap((a) => COUNTS.map((c) => a + c));
    const patterns = [...new Set([...ATOMS, ...ASSERTIONS, ...quantified, ...quantified.map((q) => `^${q}$`), ...Array.from({ length: 6000 }, () => pattern(rnd, 2))])];
    const translated = patterns.map((p) => translateEcmaRegex(p));
    expect(translated.filter((t) => !t.ok)).toEqual([]);
    const go = goMatches(translated.map((t) => (t as { pattern: string }).pattern), TEXTS);
    const wrong: string[] = [];
    const modelled = quantified.length * 2 + 300; // all the simple patterns, and some random ones
    const distinct = new Set<string>();
    patterns.forEach((p, i) => {
      const re = new RegExp(p, "u");
      const v8 = bits(TEXTS, (t) => re.test(t));
      distinct.add(v8);
      if (i < modelled) {
        const ecma = toEcma(describePattern(p));
        if (bits(modelTexts, (t) => RegexSpec.__default.EcmaTest(ecma, t)) !== bits(MODEL_TEXTS, (t) => re.test(t))) wrong.push(`${p}: the model differs from V8`);
      }
      if (go[i] !== v8) wrong.push(`${p} as ${(translated[i] as { pattern: string }).pattern}: Go ${go[i] === "error" ? "does not compile it" : "differs from V8"}`);
    });
    expect(wrong).toEqual([]);
    expect(distinct.size).toBeGreaterThan(200); // the patterns differ enough to mean something
  });

  it("are rejected beyond the limits of Go, and compile within them", () => {
    const nested = (n: number) => "(?:a".repeat(n) + ")?".repeat(n);
    const ok = ["a{1000}", "(?:a{10}){100}", "(?:a{2,}){500}", "(?:a{0}){1000}", nested(80), "(?:a{999}){1}b{1000}", `(?:${"a".repeat(3000)}){1000}`];
    for (const p of ok) expect(translateEcmaRegex(p)).toMatchObject({ ok: true });
    expect(goMatches(ok.map((p) => (translateEcmaRegex(p) as { pattern: string }).pattern), ["a"]).filter((x) => x === "error")).toEqual([]);
    const limits: [string, RegExp][] = [["a{1001}", /repetition limit/], ["(?:a{40}){40}", /repetition limit/], [`a{${"9".repeat(400)}}`, /repetition limit/], [nested(1001), /nested too deeply/], [`(?:${"a".repeat(500)}){1000}`.repeat(8), /size limit/]];
    for (const [p, feature] of limits) expect(translateEcmaRegex(p)).toEqual({ ok: false, feature: expect.stringMatching(feature) });
    // Go rejects these too: without the limits, generated packages would panic when they start.
    expect(goMatches(limits.filter(([p]) => p.length < 10_000).map(([p]) => p), [""])).toEqual(["error", "error", "error", "error", "error"]);
  });
});
