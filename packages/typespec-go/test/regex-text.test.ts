/**
 * The boundary of the verified printer of Go regular expressions (verified/RegexTextSpec.dfy,
 * verified/RegexText.dfy).
 *
 * That Go reads the printed text back as the printed expression is proven relative to
 * RegexTextSpec.GoReads, a model of Go's parser. This test builds random texts in and around the
 * part of the syntax the model reads (also counts after counts, lazy counts, leading zeros, empty
 * and reversed classes, code points out of range) and checks, for every text the model reads, that
 * Go's regexp package matches exactly the strings that the model's expression matches
 * (RegexSpec.GoMatch, run by a matcher written for this test), and compiles it when the expression
 * is within RegexSpec.GoCompiles.
 */
import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { type GoRegex, readGoPattern } from "../src/verified/regex.js";

const GO = `package main

import (
	"encoding/json"
	"fmt"
	"os"
	"regexp"
	"strings"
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
		var b strings.Builder
		for _, t := range in.Texts {
			if re.MatchString(t) {
				b.WriteByte('1')
			} else {
				b.WriteByte('0')
			}
		}
		out[i] = b.String()
	}
	b, err := json.Marshal(out)
	if err != nil {
		panic(err)
	}
	fmt.Println(string(b))
}
`;

function goMatches(patterns: string[], texts: string[]): string[] {
  const dir = join(import.meta.dirname, ".tmp", "regex-text-go");
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "main.go"), GO);
  writeFileSync(join(dir, "go.mod"), "module example.com/regextext\n\ngo 1.24\n");
  const input = JSON.stringify({ Patterns: patterns, Texts: texts });
  return JSON.parse(execFileSync("go", ["run", "."], { cwd: dir, input, encoding: "utf8", maxBuffer: 1 << 28, env: { ...process.env, GOWORK: "off" } }));
}

// ------------------------------------------------------------------ RegexSpec.GoMatch

const isDigit = (c: number) => c >= 0x30 && c <= 0x39;
const isWord = (c: number) => isDigit(c) || (c >= 0x61 && c <= 0x7a) || (c >= 0x41 && c <= 0x5a) || c === 0x5f;
const atBoundary = (s: number[], i: number) => (i > 0 && isWord(s[i - 1])) !== (i < s.length && isWord(s[i]));

/** The positions j such that g matches s from i to j. */
function ends(g: GoRegex, s: number[], i: number, memo: Map<GoRegex, Map<number, Set<number>>>): Set<number> {
  let byStart = memo.get(g);
  if (!byStart) memo.set(g, (byStart = new Map()));
  const known = byStart.get(i);
  if (known) return known;
  const step = (from: Set<number>, x: GoRegex): Set<number> => {
    const next = new Set<number>();
    for (const p of from) for (const q of ends(x, s, p, memo)) next.add(q);
    return next;
  };
  const one = (ok: boolean) => (ok ? new Set([i + 1]) : new Set<number>());
  let r: Set<number>;
  switch (g.kind) {
    case "char":
      r = one(i < s.length && s[i] === g.value);
      break;
    case "digit":
      r = one(i < s.length && isDigit(s[i]) !== g.negate);
      break;
    case "word":
      r = one(i < s.length && isWord(s[i]) !== g.negate);
      break;
    case "class":
      r = one(i < s.length && g.ranges.some(([lo, hi]) => lo <= s[i] && s[i] <= hi) !== g.negate);
      break;
    case "start":
      r = new Set(i === 0 ? [i] : []);
      break;
    case "end":
      r = new Set(i === s.length ? [i] : []);
      break;
    case "boundary":
      r = new Set(atBoundary(s, i) !== g.negate ? [i] : []);
      break;
    case "seq":
      r = g.of.reduce((from, x) => step(from, x), new Set([i]));
      break;
    case "alt":
      r = new Set(g.of.flatMap((x) => [...ends(x, s, i, memo)]));
      break;
    case "repeat": {
      // n iterations for n from min to max: the min-th power, then more iterations.
      let cur = new Set([i]);
      for (let n = 0; n < g.min && cur.size; n++) cur = step(cur, g.of);
      r = new Set(cur);
      if (g.max === undefined) {
        // Every number of further iterations: the closure under one more.
        let frontier = cur;
        while (frontier.size) {
          frontier = new Set([...step(frontier, g.of)].filter((q) => !r.has(q)));
          for (const q of frontier) r.add(q);
        }
      } else {
        for (let n = g.min; n < g.max && cur.size; n++) {
          cur = step(cur, g.of);
          for (const q of cur) r.add(q);
        }
      }
      break;
    }
  }
  byStart.set(i, r);
  return r;
}

function goTest(g: GoRegex, text: string): boolean {
  const s = Array.from(text, (c) => c.codePointAt(0)!);
  const memo = new Map();
  for (let i = 0; i <= s.length; i++) if (ends(g, s, i, memo).size) return true;
  return false;
}

// ------------------------------------------------------------------ random texts

function random(seed: number): (n: number) => number {
  return (n) => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return Math.floor((((t ^ (t >>> 14)) >>> 0) / 4294967296) * n);
  };
}

const ATOMS = [
  "a", "Z", "0", " ", "_", "\\x{61}", "\\x{e9}", "\\x{E9}", "\\x{0061}", "\\x{a}", "\\x{10ffff}", "\\x{110000}", "\\x{}", "\\x{2d}",
  "\\d", "\\D", "\\w", "\\W", "[\\x{61}]", "[^\\x{61}]", "[\\x{61}-\\x{7a}]", "[\\x{30}-\\x{39}\\x{5f}]", "[^\\x{a}\\x{20}-\\x{2d}]",
  "[\\x{7a}-\\x{61}]", "[]", "[^]", "[\\x{61}-]",
];
const ASSERTIONS = ["^", "$", "\\b", "\\B"];
const COUNTS = ["*", "+", "?", "{0}", "{1}", "{2}", "{3}", "{0,}", "{2,}", "{1,3}", "{0,1}", "{1000}", "{01}", "{2,1}", "{1001}", "*?", "**", "{2}{3}", "+*"];

function text(rnd: (n: number) => number, depth: number): string {
  const pick = (xs: string[]) => xs[rnd(xs.length)];
  const item = (): string => {
    const r = rnd(10);
    const atom = r < 2 ? pick(ASSERTIONS) : r < 4 && depth > 0 ? `(?:${text(rnd, depth - 1)})` : pick(ATOMS);
    return rnd(3) === 0 ? atom + pick(COUNTS) : atom;
  };
  const branch = () => Array.from({ length: rnd(4) }, item).join("");
  return Array.from({ length: 1 + (rnd(4) === 0 ? rnd(3) : 0) }, branch).join("|");
}

const ALPHABET = ["a", "b", "z", "Z", "0", "9", "_", " ", "-", "é", "\n", "\u{10ffff}"];

describe("RegexTextSpec: Go reads the texts the model reads as the model does", () => {
  it("compiles them and matches the same strings", () => {
    const rnd = random(7);
    const texts = new Set<string>();
    for (let i = 0; i < 3000; i++) texts.add(text(rnd, 3));
    const patterns = [...texts];
    const inputs = Array.from({ length: 60 }, (_, i) => Array.from({ length: i % 7 }, () => ALPHABET[rnd(ALPHABET.length)]).join(""));
    const go = goMatches(patterns, inputs);
    const problems: string[] = [];
    let read = 0;
    let beyond = 0;
    for (let k = 0; k < patterns.length; k++) {
      const model = readGoPattern(patterns[k]);
      if (!model) continue;
      read++;
      if (go[k] === "error") {
        if (model.compiles) problems.push(`${patterns[k]}: the model reads it within GoCompiles, Go refuses it`);
        else beyond++;
        continue;
      }
      inputs.forEach((s, n) => {
        const m = goTest(model.re, s);
        if ((go[k][n] === "1") !== m) problems.push(`${patterns[k]} on ${JSON.stringify(s)}: Go ${go[k][n]}, model ${m ? 1 : 0}`);
      });
    }
    expect(problems.slice(0, 20)).toEqual([]);
    // Most texts are inside the model, and so are the ones the printer writes.
    expect(read).toBeGreaterThan(patterns.length / 4);
    expect(beyond).toBeGreaterThan(0);
  }, 600_000);

  it("refuses what Go reads otherwise", () => {
    for (const t of ["a**", "a*?", "a{01}", "a{2,1}", "a{1001}", "[]", "[^]", "\\x{110000}", "\\x{}", "[\\x{61}-]", "^*", "\\b+", "a{2", "(?:a", "a)", "{2}", "|*"]) {
      expect(readGoPattern(t), t).toBeUndefined();
    }
    expect(readGoPattern("\\x{61}{2,3}|(?:[^\\x{a}-\\x{d}]+)?")?.re).toEqual({
      kind: "alt",
      of: [
        { kind: "repeat", of: { kind: "char", value: 0x61 }, min: 2, max: 3 },
        { kind: "repeat", of: { kind: "repeat", of: { kind: "class", ranges: [[10, 13]], negate: true }, min: 1 }, min: 0, max: 1 },
      ],
    });
  });
});
