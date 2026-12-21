// Glue between the emitter and the verified translation of patterns (verified/RegexSpec.dfy and
// verified/Regex.dfy) and printer of Go regular expressions (verified/RegexText.dfy), compiled into
// dafny.generated.ts.
//
// Trusted: it converts syntax trees into the Dafny datatypes and back. Keep it a plain
// field-by-field conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";

const { _dafny, Spec, RegexSpec, Regex, RegexTextSpec, RegexText } = dafny;

/** The code points from the first to the second. */
export type Range = [number, number];

type Leaf =
  | { kind: "char"; value: number }
  | { kind: "digit" | "word" | "boundary"; negate: boolean }
  | { kind: "class"; ranges: Range[]; negate: boolean }
  | { kind: "start" | "end" };

/** An ECMAScript pattern (RegexSpec.Ecma); other: a construct outside the model. */
export type EcmaRegex = Leaf | { kind: "any" | "other" } | { kind: "seq" | "alt"; of: EcmaRegex[] } | { kind: "repeat"; of: EcmaRegex; min: number; max?: number };

/** A Go regular expression (RegexSpec.Go). */
export type GoRegex = Leaf | { kind: "seq" | "alt"; of: GoRegex[] } | { kind: "repeat"; of: GoRegex; min: number; max?: number };

/** Why a pattern has no translation (Regex.Problem). */
export type RegexProblem = "notSupported" | "loneSurrogate" | "tooManyRepetitions" | "tooDeep" | "tooLarge";

const nat = (n: number): any => new BigNumber(n);

export function toEcma(r: EcmaRegex): any {
  const E = RegexSpec.Ecma;
  switch (r.kind) {
    case "char":
      return E.create_EChar(nat(r.value));
    case "any":
      return E.create_EAny();
    case "digit":
      return E.create_EDigit(r.negate);
    case "word":
      return E.create_EWord(r.negate);
    case "boundary":
      return E.create_EBoundary(r.negate);
    case "class":
      return E.create_EClass(_dafny.Seq.of(...r.ranges.map(([lo, hi]) => RegexSpec.Range.create_Range(nat(lo), nat(hi)))), r.negate);
    case "start":
      return E.create_EStart();
    case "end":
      return E.create_EEnd();
    case "seq":
      return E.create_ESeq(_dafny.Seq.of(...r.of.map(toEcma)));
    case "alt":
      return E.create_EAlt(_dafny.Seq.of(...r.of.map(toEcma)));
    case "repeat":
      return E.create_ERepeat(toEcma(r.of), nat(r.min), r.max === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(nat(r.max)));
    case "other":
      return E.create_EOther();
  }
}

function fromGo(g: any): GoRegex {
  if (g.is_GChar) return { kind: "char", value: g.dtor_c.toNumber() };
  if (g.is_GDigit) return { kind: "digit", negate: g.dtor_negate };
  if (g.is_GWord) return { kind: "word", negate: g.dtor_negate };
  if (g.is_GBoundary) return { kind: "boundary", negate: g.dtor_negate };
  if (g.is_GClass) return { kind: "class", ranges: [...g.dtor_ranges.Elements].map((x: any): Range => [x.dtor_lo.toNumber(), x.dtor_hi.toNumber()]), negate: g.dtor_negate };
  if (g.is_GStart) return { kind: "start" };
  if (g.is_GEnd) return { kind: "end" };
  if (g.is_GSeq) return { kind: "seq", of: [...g.dtor_rs.Elements].map(fromGo) };
  if (g.is_GAlt) return { kind: "alt", of: [...g.dtor_rs.Elements].map(fromGo) };
  if (g.is_GRepeat) return { kind: "repeat", of: fromGo(g.dtor_r), min: g.dtor_min.toNumber(), ...(g.dtor_max.is_Some ? { max: g.dtor_max.dtor_value.toNumber() } : {}) };
  throw new Error(`internal error: unknown expression ${g}`);
}

/** Translates a pattern (Regex.Translate) and prints the translation (RegexText.Print). */
export function translatePattern(r: EcmaRegex): { text: string } | RegexProblem {
  const t = Regex.__default.Translate(toEcma(r));
  if (t.is_Ok) return { text: RegexText.__default.Print(t.dtor_re).toVerbatimString(false) };
  const p = t.dtor_problem;
  if (p.is_NotSupported) return "notSupported";
  if (p.is_LoneSurrogate) return "loneSurrogate";
  if (p.is_TooManyRepetitions) return "tooManyRepetitions";
  if (p.is_TooDeep) return "tooDeep";
  if (p.is_TooLarge) return "tooLarge";
  throw new Error(`internal error: unknown problem ${p}`);
}

/**
 * The expression the model of Go's parser reads from a text (RegexTextSpec.GoReads), and whether
 * it is within what regexp.Compile accepts (RegexSpec.GoCompiles), for tests.
 */
export function readGoPattern(text: string): { re: GoRegex; compiles: boolean } | undefined {
  const r = RegexTextSpec.__default.GoReads(_dafny.Seq.UnicodeFromString(text));
  return r.is_Some ? { re: fromGo(r.dtor_value), compiles: RegexSpec.__default.GoCompiles(r.dtor_value) } : undefined;
}
