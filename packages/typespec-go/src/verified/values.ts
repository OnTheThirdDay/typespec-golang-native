// Glue between the emitter and the verified checks of single values (verified/ValueSpec.dfy and
// verified/Values.dfy, compiled into dafny.generated.ts): the check of each numeric scalar, and
// the Go type of the members of closed enums and literal types.
//
// Trusted: a plain conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";
import { dafnyPlan } from "./scalars.js";

const { _dafny, ValueSpec, Values } = dafny;

/** The check of a numeric value besides its declared constraints (ValueSpec.Check). */
export type ValueCheck = "finite" | "safeint" | "decimal128" | undefined;

/** The check of the standard scalar `name` with encoding `enc` (Values.CheckOf). */
export function checkScalar(name: string, enc: { encoding?: string; wire: string } | undefined, bounded: boolean): ValueCheck {
  const p = dafnyPlan(name, enc, bounded);
  if (!p) return undefined;
  const c = Values.__default.CheckOf(p.s, p.r);
  return c.is_Finite ? "finite" : c.is_SafeRange ? "safeint" : c.is_Dec128 ? "decimal128" : undefined;
}

/** The Go type of the members of an enum (ValueSpec.Base). */
export type EnumBase = "string" | "boolean" | "int64" | "uint64" | "float64";

/** The exact value of a float64 as a Dafny real: num / 2^k. */
function exactReal(x: number): any {
  let k = 0;
  while (!Number.isInteger(x * 2 ** k)) k++;
  return new _dafny.BigRational(new BigNumber(BigInt(x * 2 ** k).toString()), new BigNumber(2).pow(k));
}

function lit(v: string | number | bigint | boolean): any {
  const L = ValueSpec.Lit;
  if (typeof v === "string") return L.create_LString(_dafny.Seq.UnicodeFromString(v));
  if (typeof v === "boolean") return L.create_LBool(v);
  if (typeof v === "bigint") return L.create_LInt(new BigNumber(v.toString()));
  return Number.isInteger(v) ? L.create_LInt(new BigNumber(BigInt(v).toString())) : L.create_LFloat(exactReal(v));
}

/** The Go type that holds every member exactly (Values.EnumBase), or undefined when none does. */
export function enumBase(values: (string | number | bigint | boolean)[]): EnumBase | undefined {
  const b = Values.__default.EnumBase(_dafny.Seq.of(...values.map(lit)));
  if (b.is_None) return undefined;
  const v = b.dtor_value;
  if (v.is_BString) return "string";
  if (v.is_BBool) return "boolean";
  if (v.is_BFloat64) return "float64";
  if (v.dtor_k.is_Int64) return "int64";
  if (v.dtor_k.is_Uint64) return "uint64";
  throw new Error(`internal error: enum members in ${v}`);
}
