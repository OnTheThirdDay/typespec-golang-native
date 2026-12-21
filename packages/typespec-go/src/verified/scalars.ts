// Glue between the emitter and the verified choice of Go type and codec for numbers, instants
// and durations written as numbers (verified/ScalarSpec.dfy and verified/Scalars.dfy, compiled
// into dafny.generated.ts).
//
// Trusted: it converts scalar names into the Dafny datatypes and the plan back. Keep it a plain
// conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";
import type { IntKind } from "./constraints.js";

const { ScalarSpec, Scalars, GoModel } = dafny;

/** How Go holds a number (ScalarSpec.Rep). */
export type ScalarPlan =
  | { kind: "number"; go: IntKind | "float32" | "float64" | "Integer" | "Decimal"; asString: boolean }
  | { kind: "instant"; wire: "int32" | "int64" }
  | { kind: "duration"; unit: "seconds" | "milliseconds"; wire: "int32" | "int64" | "float32" | "float64" };

const INT_KINDS: IntKind[] = ["int8", "int16", "int32", "int64", "uint8", "uint16", "uint32", "uint64"];
const cap = (s: string) => s[0].toUpperCase() + s.slice(1);

/** The TypeSpec standard scalar as a ScalarSpec.Scalar, or undefined. */
function scalar(name: string): any {
  const S = ScalarSpec.Scalar;
  if ((INT_KINDS as string[]).includes(name)) return S.create_Int(GoModel.IntKind[`create_${cap(name)}`]());
  switch (name) {
    case "safeint":
      return S.create_SafeInt();
    case "integer":
      return S.create_Integer();
    case "float32":
      return S.create_Float32();
    case "float64":
      return S.create_Float64();
    case "float":
      return S.create_Float();
    case "numeric":
    case "decimal":
      return S.create_Numeric();
    case "decimal128":
      return S.create_Decimal128();
    case "utcDateTime":
    case "offsetDateTime":
      return S.create_Instant();
    case "duration":
      return S.create_Duration();
    default:
      return undefined;
  }
}

/** The @encode as a ScalarSpec.Enc, or undefined for an encoding that is not a number. */
function encoding(enc: { encoding?: string; wire: string } | undefined): any {
  const E = ScalarSpec.Enc;
  if (!enc) return E.create_Plain();
  if (enc.encoding === undefined) return enc.wire === "string" ? E.create_AsString() : undefined;
  const wire = scalar(enc.wire);
  if (!wire) return undefined;
  switch (enc.encoding) {
    case "unixTimestamp":
      return E.create_UnixSeconds(wire);
    case "seconds":
      return E.create_Units(new BigNumber(1_000_000_000), wire);
    case "milliseconds":
      return E.create_Units(new BigNumber(1_000_000), wire);
    default:
      return undefined;
  }
}

function intKind(k: any): IntKind {
  const found = INT_KINDS.find((n) => k[`is_${cap(n)}`]);
  if (!found) throw new Error(`internal error: unknown integer kind ${k}`);
  return found;
}

/** The scalar and its Scalars.Plan as Dafny values, or undefined when there is no plan. */
export function dafnyPlan(name: string, enc: { encoding?: string; wire: string } | undefined, bounded: boolean): { s: any; r: any } | undefined {
  const s = scalar(name);
  const e = encoding(enc);
  if (!s || !e) return undefined;
  const p = Scalars.__default.Plan(s, e, bounded);
  return p.is_None ? undefined : { s, r: p.dtor_value };
}

/**
 * The Go representation of the standard scalar `name` with encoding `enc` (Scalars.Plan);
 * bounded: TypeSpec's integer is held as an int64. Undefined: the scalar is not a number, or
 * the encoding does not apply to it.
 */
export function planScalar(name: string, enc: { encoding?: string; wire: string } | undefined, bounded: boolean): ScalarPlan | undefined {
  const found = dafnyPlan(name, enc, bounded);
  if (!found) return undefined;
  const r = found.r;
  if (r.is_Number) {
    const t = r.dtor_t;
    const go = t.is_GoInt ? intKind(t.dtor_k) : t.is_GoFloat ? (t.dtor_f32 ? "float32" : "float64") : t.is_GoBig ? (t.dtor_b.is_Integer ? "Integer" : "Decimal") : undefined;
    if (!go) throw new Error(`internal error: a number held as ${t}`);
    return { kind: "number", go, asString: r.dtor_asString };
  }
  if (r.is_InstantIn) {
    const k = intKind(r.dtor_k);
    if (k !== "int32" && k !== "int64") throw new Error(`internal error: unix seconds in ${k}`);
    return { kind: "instant", wire: k };
  }
  const unit = r.dtor_unit.toFixed() === "1000000000" ? "seconds" : "milliseconds";
  const w = r.dtor_w;
  const wire = w.is_WFloat ? (w.dtor_f32 ? "float32" : "float64") : intKind(w.dtor_k);
  if (wire !== "int32" && wire !== "int64" && wire !== "float32" && wire !== "float64") throw new Error(`internal error: a duration in ${wire}`);
  return { kind: "duration", unit, wire };
}
