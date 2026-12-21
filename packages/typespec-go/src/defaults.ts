/**
 * Default values: the ApplyDefaults methods. What they do is decided by the verified generator
 * (verified/Defaults.dfy); this file describes types and default values to it, reports defaults
 * that never end, and prints its statements as Go.
 */
import type { ModelProperty } from "@typespec/compiler";
import { unionVariants } from "./accessors.js";
import { Code, goRawString } from "./gowriter.js";
import type { Decl, GoModelGenerator, GoType } from "./model.js";
import { checkedFields, rangeExpr } from "./validation.js";
import { type DefaultBody, type DefaultField, type DefaultFieldStmt, type DefaultShape, type DefaultStmt, DefaultsPlan, type Pattern } from "./verified/defaults.js";

/** A default value: its wire JSON, the codec that decodes it, and the property declaring it. */
export interface DefaultValue {
  json: string;
  codec: string;
  prop: ModelProperty;
}

export type Defaults = DefaultsPlan<Decl, DefaultValue>;

/** A property with the default it may declare. */
export interface DefaultMember {
  type: GoType;
  optional: boolean;
  defaultJson?: string;
  prop: ModelProperty;
}

function shape(t: GoType): DefaultShape<Decl> {
  if (t.decl) return { kind: "named", decl: t.decl };
  if (t.cat === "array") return { kind: "items", of: shape(t.elem!) };
  if (t.cat === "map") return { kind: "entries", of: shape(t.elem!) };
  if (t.cat === "nullable") return { kind: "orNull", of: shape(t.elem!) };
  return { kind: "plain" };
}

function field(m: DefaultMember): DefaultField<Decl, DefaultValue> {
  const f = { optional: m.optional, shape: shape(m.type) };
  if (m.defaultJson === undefined) return f;
  // Without a pattern the value does not decode: planDefaults reports it.
  const pattern = patternOf(m.type, JSON.parse(m.defaultJson)) ?? { kind: "atom" };
  return { ...f, default: { value: { json: m.defaultJson, codec: m.type.codec, prop: m.prop }, pattern } };
}

function body(d: Decl): DefaultBody<Decl, DefaultValue> {
  switch (d.kind) {
    case "model":
      return { kind: "object", fields: checkedFields(d).map(field), ...(d.additional ? { additional: shape(d.additional) } : {}) };
    case "tuple":
      return { kind: "object", fields: d.tupleItems!.map((t) => ({ optional: false, shape: shape(t) })) };
    case "union":
    case "poly":
      return { kind: "union", variants: unionVariants(d).map((v) => shape(v.type)) };
    case "array":
      return { kind: "alias", shape: { kind: "items", of: shape(d.arrayElem!) } };
    case "enum":
    case "scalar":
      return { kind: "alias", shape: { kind: "plain" } };
  }
}

/** The Go values that the JSON j can decode to as a t. Undefined: it cannot decode. */
function patternOf(t: GoType, j: any): Pattern | undefined {
  if (t.decl) {
    const p = declPattern(t.decl, j);
    return p && { kind: "of", of: p };
  }
  if (t.cat === "nullable") {
    if (j === null) return { kind: "absent" };
    const p = patternOf(t.elem!, j);
    return p && { kind: "present", of: p };
  }
  if (t.cat === "array") return Array.isArray(j) ? patterns(j.map((x) => patternOf(t.elem!, x)), (items) => ({ kind: "array", items })) : undefined;
  if (t.cat === "map") return isObject(j) ? patterns(Object.values(j).map((x) => patternOf(t.elem!, x)), (items) => ({ kind: "dict", items })) : undefined;
  return { kind: "atom" };
}

const isObject = (j: any): j is Record<string, any> => typeof j === "object" && j !== null && !Array.isArray(j);

/** Combines the patterns of the parts of a value, which all have to decode. */
function patterns(parts: (Pattern | undefined)[], make: (parts: Pattern[]) => Pattern): Pattern | undefined {
  return parts.every((p) => p !== undefined) ? make(parts as Pattern[]) : undefined;
}

function declPattern(d: Decl, j: any): Pattern | undefined {
  switch (d.kind) {
    case "enum":
    case "scalar":
      return { kind: "atom" };
    case "array":
      return Array.isArray(j) ? patterns(j.map((x) => patternOf(d.arrayElem!, x)), (items) => ({ kind: "array", items })) : undefined;
    case "tuple":
      return Array.isArray(j) && j.length === d.tupleItems!.length ? patterns(d.tupleItems!.map((t, i) => patternOf(t, j[i])), (fields) => ({ kind: "struct", fields, extra: [] })) : undefined;
    case "model": {
      if (!isObject(j)) return undefined;
      const literals = d.fields!.filter((f) => f.literal);
      if (literals.some((f) => !Object.hasOwn(j, f.json) || JSON.stringify(j[f.json]) !== JSON.stringify(JSON.parse(f.constant!)))) return undefined;
      const fields = checkedFields(d).map((f): Pattern | undefined => {
        if (!Object.hasOwn(j, f.json)) return f.optional ? { kind: "absent" } : undefined;
        const p = patternOf(f.type, j[f.json]);
        return p && (f.optional ? { kind: "present", of: p } : p);
      });
      const declared = new Set(d.fields!.map((f) => f.json));
      const extra = d.additional ? Object.keys(j).filter((k) => !declared.has(k)).map((k) => patternOf(d.additional!, j[k])) : [];
      return patterns([...fields, ...extra], (all) => ({ kind: "struct", fields: all.slice(0, fields.length), extra: all.slice(fields.length) }));
    }
    case "union":
    case "poly": {
      const variants = unionVariants(d);
      const disc = d.discriminator;
      let read = variants.map((v, i) => ({ v, i, j }));
      if (disc) {
        // The discriminator names the variant; others go to the fallback.
        if (!isObject(j)) return undefined;
        const k = variants.findIndex((v) => v.tag === j[disc.property]);
        read = read.filter(({ v, i }) => (k >= 0 ? i === k : v.tag === undefined));
        if (disc.envelope === "object") read = read.map((x) => ({ ...x, j: j[disc.envelopeProperty] }));
      }
      const options = read.flatMap(({ v, i, j }): [number, Pattern][] => {
        const p = patternOf(v.type, j);
        return p ? [[i + 1, p]] : [];
      });
      return options.length ? { kind: "case", options } : undefined;
    }
  }
}

/** Plans the defaults of all declarations; `report` gets the defaults that cannot be applied. */
export function planDefaults(g: GoModelGenerator, report: (prop: ModelProperty, reason: string) => void): Defaults {
  for (const d of g.decls) {
    if (d.kind !== "model") continue;
    for (const f of checkedFields(d)) {
      if (f.defaultJson !== undefined && !patternOf(f.type, JSON.parse(f.defaultJson))) report(f.prop, "it does not match the type of the property");
    }
  }
  const plan: Defaults = new DefaultsPlan(g.decls, body);
  if (plan.endless.length) report(plan.endless[0].prop, "filling in the defaults of the properties it omits never ends");
  return plan;
}

// ------------------------------------------------------------------------------------------ Go

/**
 * Suffix of the loop variables of a nested collection: above every loop variable (i, k, e and
 * their numbered forms) the enclosing expressions use, so that an inner loop never shadows a
 * variable it refers to (`for i2, e2 := range e`). Top-level loops keep i, k and e.
 */
function loopSuffix(expr: string): string {
  const used = [...expr.matchAll(/(?<![\w.])[ike](\d*)(?!\w)/g)].map((m) => Number(m[1] || 1));
  return used.length ? String(Math.max(...used) + 1) : "";
}

function printStmt(g: GoModelGenerator, s: DefaultStmt, lval: string, out: Code): void {
  switch (s.kind) {
    case "skip":
      return;
    case "call":
      out.line(`${lval}.ApplyDefaults()`);
      return;
    case "items": {
      const n = loopSuffix(lval);
      out.open(`for i${n} := range ${rangeExpr(lval)} {`);
      printStmt(g, s.body, `${lval}[i${n}]`, out);
      out.close();
      return;
    }
    case "entries": {
      const n = loopSuffix(lval);
      out.open(`for k${n}, e${n} := range ${g.orderedRecords ? `${lval}.All()` : rangeExpr(lval)} {`);
      printStmt(g, s.body, `e${n}`, out);
      out.line(g.orderedRecords ? `${lval}.Set(k${n}, e${n})` : `${lval}[k${n}] = e${n}`);
      out.close();
      return;
    }
    case "ifSet":
      out.open(`if p := ${lval}.Ptr(); p != nil {`);
      printStmt(g, s.body, "(*p)", out);
      out.close();
      return;
  }
}

function printField(g: GoModelGenerator, s: DefaultFieldStmt<DefaultValue>, lval: string, out: Code): void {
  if (s.default) out.open(`if ${lval} == nil {`).line(`${lval} = tsgo.Ptr(tsgo.MustDecode(${s.default.codec}, ${goRawString(s.default.json)}))`).close();
  if (s.body.kind === "skip") return;
  if (!s.guarded) return printStmt(g, s.body, lval, out);
  out.open(`if ${lval} != nil {`);
  printStmt(g, s.body, `(*${lval})`, out);
  out.close();
}

/** Applies the defaults inside a value of type t. */
export function printValueDefaults(g: GoModelGenerator, t: GoType, lval: string, out: Code): void {
  printStmt(g, g.defaults.statement(shape(t)), lval, out);
}

/** Applies the defaults of a value outside a declaration: a parameter, a body, a part of one. */
export function printMemberDefaults(g: GoModelGenerator, m: Omit<DefaultMember, "prop"> & { prop?: ModelProperty }, lval: string, out: Code): void {
  const f = m.defaultJson === undefined ? { optional: m.optional, shape: shape(m.type) } : field(m as DefaultMember);
  printField(g, g.defaults.field(f), lval, out);
}

/** Prints the body of the ApplyDefaults method of d (receiver recv). */
export function printDefaultsMethod(g: GoModelGenerator, d: Decl, recv: string, out: Code): void {
  const m = g.defaults.method(body(d));
  switch (m.kind) {
    case "alias":
      printStmt(g, m.body, `(*${recv})`, out);
      return;
    case "object": {
      const exprs = d.kind === "tuple" ? d.tupleItems!.map((_, i) => `${recv}.Item${i}`) : checkedFields(d).map((f) => `${recv}.${f.goName}`);
      m.fields.forEach((f, i) => printField(g, f, exprs[i], out));
      if (m.extra.kind !== "skip") printStmt(g, { kind: "entries", body: m.extra }, `${recv}.AdditionalProperties`, out);
      return;
    }
    case "union": {
      if (m.bodies.every((b) => b.kind === "skip")) return;
      const variants = unionVariants(d);
      out.open(`switch ${recv}.u.Kind {`);
      m.bodies.forEach((b, i) => {
        if (b.kind === "skip") return;
        out.line(`case ${i + 1}:`);
        out.line(`\tval := ${recv}.u.Value.(${variants[i].type.expr})`);
        const inner = new Code();
        printStmt(g, b, "val", inner);
        for (const l of inner.toString().replace(/\n$/, "").split("\n")) out.line("\t" + l);
        out.line(`\t${recv}.u.Value = val`);
      });
      out.close();
      return;
    }
  }
}
