/**
 * Diagnostic metadata of generated code (option diagnostics), from the TypeSpec semantic model
 * as the generator already represents it (GoType, Field, Decl): declared JSON types, literal and
 * enum values, effective bounds and object descriptions for tsgo.Diagnose. It describes what a
 * client must send; it never affects decoding or validation.
 */
import { getObjectName } from "./decorators.js";
import { Code, declRef, goString } from "./gowriter.js";
import { type Constraints, type Decl, type Field, type GoModelGenerator, type GoType, mergeConstraints } from "./model.js";
import { kindsOf } from "./unions.js";

const KIND_TYPES: Record<string, string> = {
  "tsgo.KindString": "string",
  "tsgo.KindNumber": "number",
  "tsgo.KindBool": "boolean",
  "tsgo.KindObject": "object",
  "tsgo.KindArray": "array",
  "tsgo.KindNull": "null",
};

/** Whether t holds integers (TypeSpec integer types), however they are encoded. */
function integral(t: GoType): boolean {
  if (t.cat === "integer" || t.expr === "tsgo.Integer" || t.boundedInteger) return true;
  const d = t.decl;
  if (d?.kind === "scalar") return integral(d.scalarBase!);
  if (d?.kind === "enum") return !!d.enumBase && integral(d.enumBase);
  return false;
}

/**
 * The JSON types a value of t is sent as ("integer" for integer types sent as JSON numbers), or
 * undefined when it can be any JSON value.
 */
export function jsonTypes(g: GoModelGenerator, t: GoType): string[] | undefined {
  const kinds = kindsOf(g, t);
  if (!kinds) return undefined;
  const out: string[] = [];
  for (const k of kinds) {
    let name = KIND_TYPES[k];
    if (!name) return undefined;
    if (name === "number" && integral(t.cat === "nullable" ? t.elem! : t)) name = "integer";
    if (!out.includes(name)) out.push(name);
  }
  return out;
}

/** The values of a type that is a set of values (literal, closed enum), with null when nullable. */
export function declaredValues(t: GoType, literal?: Field["literal"]): unknown[] | undefined {
  if (literal) return [JSON.parse(literal.display)];
  const inner = t.cat === "nullable" ? t.elem! : t;
  const d = inner.decl;
  if (d?.kind !== "enum" || d.enumOpen || !d.enumValues?.length) return undefined;
  const values: unknown[] = d.enumValues.map((v) => v.value);
  if (t.cat === "nullable") values.push(null);
  return values;
}

/** Go code of a []any of declared values (numbers as exact json.Number text). */
export function goValues(values: unknown[]): string {
  const items = values.map((v) => {
    if (v === null) return "nil";
    if (typeof v === "string") return goString(v);
    if (typeof v === "boolean") return String(v);
    return `json.Number(${goString(String(v))})`;
  });
  return `[]any{${items.join(", ")}}`;
}

export function goStrings(values: string[]): string {
  return `[]string{${values.map(goString).join(", ")}}`;
}

/** Effective value bounds of a field: the property's and its custom scalar's constraints. */
function effectiveConstraints(f: Field): Constraints {
  const inner = f.type.cat === "nullable" ? f.type.elem! : f.type;
  const scalar = inner.decl?.kind === "scalar" ? inner.decl.scalarConstraints : undefined;
  return scalar ? mergeConstraints(f.constraints, scalar) : f.constraints;
}

/** Go code of a tsgo.FieldInfo. */
function fieldInfo(g: GoModelGenerator, f: Field): string {
  const parts = [`Name: ${goString(f.json)}`];
  const types = jsonTypes(g, f.type);
  if (types) parts.push(`Types: ${goStrings(types)}`);
  const values = declaredValues(f.type, f.literal);
  if (values) parts.push(`Values: ${goValues(values)}`);
  const c = effectiveConstraints(f);
  // The more restrictive of an inclusive and an exclusive bound (exclusive when equal).
  const lower = c.minExclusive && (!c.min || !c.min.gt(c.minExclusive)) ? { v: c.minExclusive, x: true } : c.min ? { v: c.min, x: false } : undefined;
  const upper = c.maxExclusive && (!c.max || !c.max.lt(c.maxExclusive)) ? { v: c.maxExclusive, x: true } : c.max ? { v: c.max, x: false } : undefined;
  if (lower) parts.push(`Minimum: ${goString(lower.v.toString())}`, ...(lower.x ? ["ExclusiveMinimum: true"] : []));
  if (upper) parts.push(`Maximum: ${goString(upper.v.toString())}`, ...(upper.x ? ["ExclusiveMaximum: true"] : []));
  return `{${parts.join(", ")}}`;
}

/** Name of the ObjectInfo variable of a model declaration. */
export function objectInfoRef(d: Decl): string {
  return `objectInfo${declRef(d.id)}`;
}

/** Emits the ObjectInfo variable of a model: its name and declared properties. */
export function emitObjectInfo(g: GoModelGenerator, d: Decl, out: Code): void {
  const source = d.source as { kind: string; name?: string };
  const name = (source.kind === "Model" && getObjectName(g.program, d.source as never)) || source.name || "";
  out.raw(`// ${objectInfoRef(d)} describes ${declRef(d.id)} for diagnostics (tsgo.Diagnose).\n`);
  out.open(`var ${objectInfoRef(d)} = &tsgo.ObjectInfo{`);
  out.line(`Name: ${goString(name)},`);
  out.open("Fields: []tsgo.FieldInfo{");
  for (const f of d.fields ?? []) {
    if (!f.never) out.line(`${fieldInfo(g, f)},`);
  }
  out.close("},");
  out.close("}");
  out.line();
}
