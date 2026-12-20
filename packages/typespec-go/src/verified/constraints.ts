// Glue between the emitter and the verified constraint code (verified/Lower.dfy and
// verified/Merge.dfy, compiled into dafny.generated.ts).
//
// Trusted: it converts the emitter's view of a value (its Go type, its declared constraints)
// into the Dafny datatypes, and the results back into plain values (the checks that
// GoModelGenerator.emitConstraintChecks prints, merged constraints). Keep it a plain
// field-by-field conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";

const { _dafny, Spec, GoModel, Lower, Merge } = dafny;

export type IntKind = "int8" | "int16" | "int32" | "int64" | "uint8" | "uint16" | "uint32" | "uint64";

/** The Go type a constraint is checked on (GoModel.GoType). */
export type CheckedType =
  | { kind: "string" }
  | { kind: "slice" }
  | { kind: "int"; int: IntKind }
  | { kind: "float"; f32: boolean }
  | { kind: "big"; big: "Integer" | "Decimal" }
  | { kind: "other" };

/** Declared constraints (Spec.Constraints); bounds are decimal texts. */
export interface DeclaredConstraints {
  minLength?: number;
  maxLength?: number;
  patterns: string[];
  minItems?: number;
  maxItems?: number;
  min?: string;
  minExclusive?: string;
  max?: string;
  maxExclusive?: string;
}

/** A generated check (GoModel.Check). */
export type LoweredCheck =
  | { kind: "minLength" | "maxLength" | "minItems" | "maxItems"; n: bigint }
  | { kind: "pattern"; pattern: string }
  | { kind: "intBound"; int: IntKind; isMax: boolean; exclusive: boolean; bound: bigint }
  | { kind: "floatBound"; f32: boolean; isMax: boolean; exclusive: boolean; text: string }
  | { kind: "exactBound"; conv: ExactConv; isMax: boolean; exclusive: boolean; text: string };

/** How an exact comparison converts the value to a *big.Rat (GoModel.ExactConv). */
export type ExactConv = "integer" | "decimal" | "int64" | "uint64" | "float64";

const EXACT_CONVS: [ExactConv, string][] = [
  ["integer", "is_FromInteger"],
  ["decimal", "is_FromDecimal"],
  ["int64", "is_FromInt64"],
  ["uint64", "is_FromUint64"],
  ["float64", "is_FromFloat64"],
];

const INT_KINDS: IntKind[] = ["int8", "int16", "int32", "int64", "uint8", "uint16", "uint32", "uint64"];

function nat(n: number): any {
  if (!Number.isSafeInteger(n) || n < 0) throw new Error(`internal error: constraint limit ${n} is not a natural number`);
  return new BigNumber(n);
}

function optNat(n: number | undefined): any {
  return n === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(nat(n));
}

function optText(s: string | undefined): any {
  return s === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(_dafny.Seq.UnicodeFromString(s));
}

export function goType(t: CheckedType): any {
  switch (t.kind) {
    case "string":
      return GoModel.GoType.create_GoString();
    case "slice":
      return GoModel.GoType.create_GoSlice();
    case "int": {
      const k = GoModel.IntKind[`create_${t.int[0].toUpperCase()}${t.int.slice(1)}`]();
      return GoModel.GoType.create_GoInt(k);
    }
    case "float":
      return GoModel.GoType.create_GoFloat(t.f32);
    case "big":
      return GoModel.GoType.create_GoBig(t.big === "Integer" ? GoModel.BigKind.create_Integer() : GoModel.BigKind.create_Decimal());
    case "other":
      return GoModel.GoType.create_GoOther();
  }
}

function exactConv(c: any): ExactConv {
  const found = EXACT_CONVS.find(([, is]) => c[is]);
  if (!found) throw new Error(`internal error: unknown conversion ${c}`);
  return found[0];
}

function intKind(k: any): IntKind {
  const found = INT_KINDS.find((name) => k[`is_${name[0].toUpperCase()}${name.slice(1)}`]);
  if (!found) throw new Error(`internal error: unknown integer kind ${k}`);
  return found;
}

const text = (s: any): string => s.toVerbatimString(false);
const big = (n: any): bigint => BigInt(n.toFixed());
const str = (s: string): any => _dafny.Seq.UnicodeFromString(s);

export function toDafny(c: DeclaredConstraints): any {
  return Spec.Constraints.create_Constraints(
    optNat(c.minLength),
    optNat(c.maxLength),
    _dafny.Seq.of(...c.patterns.map(str)),
    optNat(c.minItems),
    optNat(c.maxItems),
    optText(c.min),
    optText(c.minExclusive),
    optText(c.max),
    optText(c.maxExclusive),
  );
}

function optNumber(o: any): number | undefined {
  return o.is_None ? undefined : Number(big(o.dtor_value));
}

function optString(o: any): string | undefined {
  return o.is_None ? undefined : text(o.dtor_value);
}

/**
 * The constraints of a value declared in two places, merged (Merge.MergeConstraints): violated
 * exactly where a or b is. Bounds are texts of a or b.
 */
export function mergeDeclared(a: DeclaredConstraints, b: DeclaredConstraints): DeclaredConstraints {
  const da = toDafny(a);
  const db = toDafny(b);
  // MergeConstraints requires well-formed inputs, which compiled code does not check.
  if (!Spec.__default.WellFormed(da) || !Spec.__default.WellFormed(db)) throw new Error("internal error: a numeric bound is not a decimal number");
  const m = Merge.__default.MergeConstraints(da, db);
  return {
    minLength: optNumber(m.dtor_minLength),
    maxLength: optNumber(m.dtor_maxLength),
    patterns: [...m.dtor_patterns.Elements].map(text),
    minItems: optNumber(m.dtor_minItems),
    maxItems: optNumber(m.dtor_maxItems),
    min: optString(m.dtor_min),
    minExclusive: optString(m.dtor_minExclusive),
    max: optString(m.dtor_max),
    maxExclusive: optString(m.dtor_maxExclusive),
  };
}

/**
 * The checks for constraints c on a value of Go type t (Lower.Lower), in the order to emit
 * them, or an error when the constraints do not apply to the type.
 */
export function lowerConstraints(t: CheckedType, c: DeclaredConstraints): { ok: true; checks: LoweredCheck[] } | { ok: false; error: string } {
  const r = Lower.__default.Lower(goType(t), toDafny(c));
  if (r.is_Err) return { ok: false, error: text(r.dtor_msg) };
  const checks: LoweredCheck[] = [];
  for (const chk of r.dtor_value.Elements) {
    if (chk.is_CMinLength) checks.push({ kind: "minLength", n: big(chk.dtor_n) });
    else if (chk.is_CMaxLength) checks.push({ kind: "maxLength", n: big(chk.dtor_n) });
    else if (chk.is_CPattern) checks.push({ kind: "pattern", pattern: text(chk.dtor_p) });
    else if (chk.is_CMinItems) checks.push({ kind: "minItems", n: big(chk.dtor_n) });
    else if (chk.is_CMaxItems) checks.push({ kind: "maxItems", n: big(chk.dtor_n) });
    else if (chk.is_CIntBound) {
      checks.push({ kind: "intBound", int: intKind(chk.dtor_k), isMax: chk.dtor_isMax, exclusive: chk.dtor_exclusive, bound: big(chk.dtor_bound) });
    } else if (chk.is_CFloatBound) {
      checks.push({ kind: "floatBound", f32: chk.dtor_f32, isMax: chk.dtor_isMax, exclusive: chk.dtor_exclusive, text: text(chk.dtor_text) });
    } else if (chk.is_CExactBound) {
      checks.push({ kind: "exactBound", conv: exactConv(chk.dtor_conv), isMax: chk.dtor_isMax, exclusive: chk.dtor_exclusive, text: text(chk.dtor_text) });
    } else throw new Error(`internal error: unknown check ${chk}`);
  }
  return { ok: true, checks };
}
