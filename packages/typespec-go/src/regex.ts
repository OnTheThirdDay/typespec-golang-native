/**
 * Translates declared patterns (ECMAScript, Unicode mode) into Go regular expressions. The
 * translation is proven correct (verified/Regex.dfy). This file parses the pattern, resolves
 * character classes to code points, and prints the result.
 */
import { type AST, RegExpParser } from "@eslint-community/regexpp";
import { type EcmaRegex, type GoRegex, type Range, type RegexProblem, translatePattern } from "./verified/regex.js";

export type RegexResult = { ok: true; pattern: string } | { ok: false; feature: string };

const PROBLEMS: Record<Exclude<RegexProblem, "notSupported">, string> = {
  loneSurrogate: "lone surrogates",
  tooManyRepetitions: "RE2 repetition limit (1000)",
  tooDeep: "groups nested too deeply",
  tooLarge: "RE2 size limit (the repetitions expand to too large an expression)",
};

const parser = new RegExpParser();
const classes = new Map<string, Range[]>();

// Resolve Unicode properties using the generator's ECMAScript tables. RE2 and the host
// JS runtime may ship different Unicode versions and recognize different property names.
function codePoints(raw: string): Range[] {
  const cached = classes.get(raw);
  if (cached) return cached;
  const predicate = new RegExp(raw, "u");
  const ranges: Range[] = [];
  let start = -1;
  for (let cp = 0; cp <= 0x110000; cp++) {
    const matches = cp <= 0x10ffff && !(cp >= 0xd800 && cp <= 0xdfff) && predicate.test(String.fromCodePoint(cp));
    if (matches && start < 0) start = cp;
    if (!matches && start >= 0) {
      ranges.push([start, cp - 1]);
      start = -1;
    }
  }
  if (classes.size >= 128) classes.clear();
  classes.set(raw, ranges);
  return ranges;
}

/** Describes a parsed pattern. Constructs outside the model are added to `unsupported`. */
export function describePattern(src: string, unsupported: string[] = []): EcmaRegex {
  const other = (feature: string): EcmaRegex => {
    unsupported.push(feature);
    return { kind: "other" };
  };
  const alternatives = (nodes: AST.Alternative[]): EcmaRegex => ({ kind: "alt", of: nodes.map((a): EcmaRegex => ({ kind: "seq", of: a.elements.map(element) })) });
  const element = (node: AST.Element): EcmaRegex => {
    switch (node.type) {
      case "Character":
        return { kind: "char", value: node.value };
      case "Assertion":
        if (node.kind === "lookahead" || node.kind === "lookbehind") return other("lookaround assertions");
        return node.kind === "word" ? { kind: "boundary", negate: node.negate } : { kind: node.kind };
      case "Backreference":
        return other("backreferences");
      case "Group":
        return node.modifiers ? other("group modifiers") : alternatives(node.alternatives);
      case "CapturingGroup":
        return alternatives(node.alternatives);
      case "Quantifier":
        // Counts of hundreds of digits are parsed as Infinity, as is a missing maximum.
        return { kind: "repeat", of: element(node.element), min: Math.min(node.min, 1e9), ...(Number.isFinite(node.max) ? { max: node.max } : {}) };
      case "CharacterSet":
        if (node.kind === "any") return { kind: "any" };
        if (node.kind === "digit" || node.kind === "word") return { kind: node.kind, negate: node.negate };
        return { kind: "class", ranges: codePoints(node.raw), negate: false };
      case "CharacterClass": {
        const ranges: Range[] = [];
        for (const e of node.elements) {
          if (e.type === "Character") ranges.push([e.value, e.value]);
          else if (e.type === "CharacterClassRange") ranges.push([e.min.value, e.max.value]);
          else return { kind: "class", ranges: codePoints(node.raw), negate: false };
        }
        return { kind: "class", ranges, negate: node.negate };
      }
      default:
        return other("Unicode set operations require a different regular-expression mode");
    }
  };
  return alternatives(parser.parsePattern(src, 0, src.length, { unicode: true }).alternatives);
}

const rune = (c: number): string => `\\x{${c.toString(16)}}`;

/** Prints an expression in the syntax of Go's regexp package. */
function print(g: GoRegex): string {
  return g.kind === "alt" ? g.of.map(printSequence).join("|") : printSequence(g);
}

function printSequence(g: GoRegex): string {
  return g.kind === "seq" ? g.of.map(printItem).join("") : printItem(g);
}

function printItem(g: GoRegex): string {
  switch (g.kind) {
    case "char": {
      const c = String.fromCodePoint(g.value);
      return /^[a-zA-Z0-9 _]$/.test(c) ? c : rune(g.value);
    }
    case "digit":
      return g.negate ? "\\D" : "\\d";
    case "word":
      return g.negate ? "\\W" : "\\w";
    case "class":
      return `[${g.negate ? "^" : ""}${g.ranges.map(([lo, hi]) => (lo === hi ? rune(lo) : `${rune(lo)}-${rune(hi)}`)).join("")}]`;
    case "start":
      return "^";
    case "end":
      return "$";
    case "boundary":
      return g.negate ? "\\B" : "\\b";
    case "repeat": {
      const single = g.of.kind === "char" || g.of.kind === "digit" || g.of.kind === "word" || g.of.kind === "class";
      return (single ? printItem(g.of) : `(?:${print(g.of)})`) + printCount(g.min, g.max);
    }
    case "seq":
    case "alt":
      return `(?:${print(g)})`;
  }
}

// Go reads a count with a leading zero ({01}) as literal text: print numbers, not source text.
function printCount(min: number, max: number | undefined): string {
  if (max === undefined) return min === 0 ? "*" : min === 1 ? "+" : `{${min},}`;
  if (min === 0 && max === 1) return "?";
  return min === max ? `{${min}}` : `{${min},${max}}`;
}

/** Compile a Unicode-mode ECMAScript predicate into a Go RE2 predicate at generation time. */
export function translateEcmaRegex(src: string): RegexResult {
  const unsupported: string[] = [];
  let r: GoRegex | RegexProblem;
  try {
    r = translatePattern(describePattern(src, unsupported));
  } catch (e) {
    if (e instanceof RangeError) return { ok: false, feature: PROBLEMS.tooDeep }; // the stack of the parser
    const detail = (e as Error).message;
    return { ok: false, feature: detail.includes("Invalid escape") ? "invalid Unicode-mode identity escape" : detail };
  }
  if (typeof r !== "string") return { ok: true, pattern: print(r) };
  return { ok: false, feature: r === "notSupported" ? (unsupported[0] ?? "a construct Go cannot express") : PROBLEMS[r] };
}
