/**
 * Unions: which JSON kinds each type reads, and how the discriminator of each variant is written
 * and read. Both are decided by the verified core (verified/Unions.dfy); this file describes the
 * types to it and reports the unions it rejects.
 */
import type { Type } from "@typespec/compiler";
import { unionVariants } from "./accessors.js";
import type { Decl, GoModelGenerator, GoType } from "./model.js";
import { type Kind, KindPlan, type Layout, type Reader, type ReaderDecl, type UnionPlan, type UnionProblem, planUnion } from "./verified/unions.js";

const GO_KINDS: Record<Kind, string> = { object: "tsgo.KindObject", array: "tsgo.KindArray", string: "tsgo.KindString", number: "tsgo.KindNumber", bool: "tsgo.KindBool", null: "tsgo.KindNull" };
const ALL = Object.keys(GO_KINDS) as Kind[];

/** What the verified core decided about the unions of a program. */
export interface UnionPlans {
  kinds: KindPlan<Decl>;
  discriminated: Map<Decl, UnionPlan>;
}

/** The JSON kinds a value of t can have (tsgo.Kind* constants); undefined = any. */
export function kindsOf(g: GoModelGenerator, t: GoType): string[] | undefined {
  const r = reader(t);
  const kinds = g.unions.kinds.kinds(r);
  if (kinds.length === ALL.length) return undefined;
  // The verified core decides the set; the order is the declaration order of the variants (as
  // before 0.4.0), which diagnostic reports show.
  const ordered = declarationOrder(r, new Set()).filter((k) => kinds.includes(k));
  return [...new Set([...ordered, ...kinds])].map((k) => GO_KINDS[k]);
}

/** The kinds r can read, in the declaration order of variants, nullable last; may repeat. */
function declarationOrder(r: Reader<Decl>, seen: Set<Decl>): Kind[] {
  switch (r.kind) {
    case "codec":
      return r.kinds;
    case "nullable":
      return [...declarationOrder(r.inner, seen), "null"];
    case "named": {
      if (seen.has(r.decl)) return [];
      const inner = new Set(seen).add(r.decl);
      const d = readerDecl(r.decl);
      return d.kind === "single" ? declarationOrder(d.reader, inner) : d.variants.flatMap((v) => declarationOrder(v, inner));
    }
  }
}

function reader(t: GoType): Reader<Decl> {
  if (t.decl) return { kind: "named", decl: t.decl };
  if (t.cat === "nullable") return { kind: "nullable", inner: reader(t.elem!) };
  return { kind: "codec", kinds: t.kinds ? ALL.filter((k) => t.kinds!.includes(GO_KINDS[k])) : ALL };
}

function readerDecl(d: Decl): ReaderDecl<Decl> {
  const codec = (kind: Kind): ReaderDecl<Decl> => ({ kind: "single", reader: { kind: "codec", kinds: [kind] } });
  switch (d.kind) {
    case "model":
    case "poly":
      return codec("object");
    case "tuple":
    case "array":
      return codec("array");
    case "enum":
      return { kind: "single", reader: reader(d.enumBase!) };
    case "scalar":
      return { kind: "single", reader: reader(d.scalarBase!) };
    case "union":
      return d.discriminator ? codec("object") : { kind: "anyOf", variants: (d.variants ?? []).map((v) => reader(v.type)) };
  }
}

/** How the JSON objects of a type use property `prop`. */
function layout(t: GoType, prop: string): Layout {
  const d = t.decl;
  if (!d) return t.cat === "map" ? { kind: "undeclared", open: true } : { kind: "noObject" };
  if (d.kind === "model") {
    const f = (d.fields ?? []).find((x) => x.json === prop);
    if (!f || f.never) return { kind: "undeclared", open: !!d.additional };
    const value = f.literal && f.constant !== undefined ? JSON.parse(f.constant) : undefined;
    return typeof value === "string" ? { kind: "constant", value } : { kind: "variable" };
  }
  if (d.kind === "poly") return { kind: "choice", of: unionVariants(d).map((v) => layout(v.type, prop)) };
  return { kind: "noObject" };
}

/** Plans the unions of all declarations and reports those that cannot be generated. */
export function planUnions(g: GoModelGenerator, report: (target: Type, type: string, reason: string) => void): UnionPlans {
  const kinds = new KindPlan(g.decls, readerDecl);
  const cycle = kinds.cyclic.find(readsItself) ?? kinds.cyclic[0];
  if (cycle) report(cycle.source, cycle.baseName, "the union is one of its own variants, so a value could be read in endlessly many ways");
  const discriminated = new Map<Decl, UnionPlan>();
  for (const d of g.decls) {
    const disc = d.discriminator;
    if (!disc || !d.variants) continue;
    const envelope = disc.envelope === "object" ? disc.envelopeProperty : undefined;
    const p = planUnion(disc.property, envelope, d.variants.map((v) => v.tag!), d.variants.map((v) => layout(v.type, disc.property)), d.fallback && layout(d.fallback.type, disc.property));
    if ("writes" in p) discriminated.set(d, p);
    else report(d.source, d.baseName, problemText(d, p));
  }
  return { kinds, discriminated };
}

/** Whether d is among the types it reads the same JSON value with. */
function readsItself(d: Decl): boolean {
  const seen = new Set<Decl>();
  const visit = (x: Decl): boolean => {
    const r = readerDecl(x);
    return (r.kind === "anyOf" ? r.variants : [r.reader]).some((v) => {
      while (v.kind === "nullable") v = v.inner;
      if (v.kind !== "named") return false;
      if (v.decl === d) return true;
      if (seen.has(v.decl)) return false;
      seen.add(v.decl);
      return visit(v.decl);
    });
  };
  return visit(d);
}

function problemText(d: Decl, p: UnionProblem): string {
  const prop = JSON.stringify(d.discriminator!.property);
  if (p.kind === "sameNames") return `its discriminator and envelope properties are both named ${prop}`;
  const v = unionVariants(d)[p.variant];
  const name = v.tag === undefined ? "its default variant" : `variant ${JSON.stringify(v.tag)}`;
  switch (p.kind) {
    case "duplicateTag":
      return `several variants have the discriminator value ${JSON.stringify(v.tag)}`;
    case "wrongConstant":
      return `${name} declares another value for the discriminator ${prop}`;
    case "someDeclare":
      return `only some of the models of ${name} declare the discriminator ${prop}; declare it in all of them or in none`;
    case "notAnObject":
      return `${name} is not a JSON object, so it needs an envelope`;
    case "tagLost":
      return `${name} must declare the discriminator ${prop} as a string, because it receives values that no variant names`;
  }
}
