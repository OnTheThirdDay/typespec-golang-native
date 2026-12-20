/**
 * Validation of generated types. What is checked where is decided by the verified generator
 * (verified/Validate.dfy); this file describes types to it and prints its statements as Go.
 */
import { unionVariants } from "./accessors.js";
import { Code, goString } from "./gowriter.js";
import type { Constraints, Decl, GoModelGenerator, GoType } from "./model.js";
import { type DeclShape, type Member, type Method, type Shape as PlanShape, type SiteConstraints, type Step, type Stmt, ValidationPlan } from "./verified/validate.js";

/** A check of one value: its declared constraints, or another check. */
export interface Site {
  constraints?: SiteConstraints;
  /** Prints the check of expression `val` with validator `v`. */
  print(val: string, v: string, out: Code): void;
}

export type Shape = PlanShape<Site, Decl>;
export type Plan = ValidationPlan<Site, Decl>;

export const UNCHECKED: Shape = { kind: "unchecked" };

/** A shape with one check that is not a declared constraint. */
export function openCheck(print: Site["print"], rest: Shape = UNCHECKED): Shape {
  return { kind: "checked", site: { print }, rest };
}

/** The shape of a value of type t with the constraints c; null satisfies every constraint. */
export function constrained(g: GoModelGenerator, t: GoType, c: Constraints, site: any): Shape {
  if (t.cat === "nullable") return { kind: "orNull", inner: constrained(g, t.elem!, c, site) };
  const s = g.constraintSite(t, c, site);
  return s ? { kind: "checked", site: s, rest: t.shape() } : t.shape();
}

/** Describes the validation of a declaration. */
export function declShape(g: GoModelGenerator, d: Decl): DeclShape<Site, Decl> {
  return { body: declBody(g, d), after: g.validationHooks && hookable(d) ? [{ print: printHook }] : [] };
}

/** Plans the validation of all declarations; call it once they are collected. */
export function planValidation(g: GoModelGenerator): Plan {
  return new ValidationPlan(g.decls, (d) => declShape(g, d), (s) => s.constraints);
}

/** Declarations whose ValidateWith calls the application's ValidateExtension (validation-hooks). */
function hookable(d: Decl): boolean {
  return d.kind !== "enum" && d.kind !== "tuple";
}

/**
 * Application-defined validation (option validation-hooks): ValidateWith calls the value's
 * ValidateExtension after the generated checks. It runs after decoding, on values that decoded
 * completely and outside union variant selection (Validator.RunExtensions), and can only add errors.
 */
function printHook(val: string, v: string, out: Code): void {
  out.open(`if ext, ok := any(&${val}).(tsgo.ValidationExtension); ok && ${v}.RunExtensions() {`).line(`ext.ValidateExtension(${v})`).close();
}

function declBody(g: GoModelGenerator, d: Decl): DeclShape<Site, Decl>["body"] {
  switch (d.kind) {
    case "model":
      return {
        kind: "object",
        members: checkedFields(d).map((f) => ({ step: f.json, optional: f.optional, shape: constrained(g, f.type, f.constraints, f.prop) })),
        reserved: d.fields!.map((f) => f.json),
        additional: d.additional?.shape(),
      };
    case "tuple":
      return { kind: "object", members: d.tupleItems!.map((t, i) => ({ step: i, optional: false, shape: t.shape() })), reserved: [] };
    case "union":
    case "poly": {
      const disc = d.discriminator;
      return {
        kind: "union",
        variants: unionVariants(d).map((v, i) => {
          // Without an envelope, the discriminator property is part of the variant's value.
          const field = v.type.decl?.fields?.find((f) => f.json === disc?.property);
          const open = disc?.envelope === "none" && (i >= d.variants!.length || (field && !field.literal));
          return { shape: v.type.shape(), sites: open ? [{ print: printDiscriminatorCheck }] : [] };
        }),
        // Enveloped variants are validated at the envelope property, where their values are.
        inner: disc?.envelope === "object" ? [disc.envelopeProperty] : [],
      };
    }
    case "enum": {
      const base = d.enumBase!;
      const allowed = enumMembers(d).map((v) => ", " + v).join("");
      const shape = d.enumOpen ? base.shape() : openCheck((val, v, out) => void out.line(`tsgo.OneOf(${v}, ${val}${allowed})`), base.shape());
      return { kind: "alias", shape };
    }
    case "scalar":
      return { kind: "alias", shape: constrained(g, d.scalarBase!, d.scalarConstraints!, d.source) };
    case "array": {
      const site = g.constraintSite({ cat: "array", expr: `[]${d.arrayElem!.expr}` }, d.arrayConstraints!, d.source);
      const items: Shape = { kind: "items", elem: d.arrayElem!.shape() };
      return { kind: "alias", shape: site ? { kind: "checked", site, rest: items } : items };
    }
  }
}

function printDiscriminatorCheck(val: string, v: string, out: Code): void {
  out.open(`if _, err := ${val}.MarshalJSON(); err != nil {`).line(`${v}.Add("discriminator", "%s", err.Error())`).close();
}

/** The fields of a model that are validated: literal and never properties have no Go field. */
export function checkedFields(d: Decl): NonNullable<Decl["fields"]> {
  return d.fields!.filter((f) => !f.literal && !f.never);
}

/** The declared values of an enum as Go expressions of its base type (distinct, in order). */
export function enumMembers(d: Decl): string[] {
  const lit = (v: string | number | bigint | boolean) => (typeof v === "string" ? goString(v) : String(v));
  return [...new Set(d.enumValues!.map((v) => lit(v.value)))].map((v) => `${d.enumBase!.expr}(${v})`);
}

// ------------------------------------------------------------------------------------------ Go

const at = (v: string, step: Step) => `${v}.At(${typeof step === "string" ? goString(step) : step})`;

/** gofmt writes `range *x`, not `range (*x)`. */
export function rangeExpr(v: string): string {
  return /^\(\*[\w.]+\)$/.test(v) ? v.slice(1, -1) : v;
}

/**
 * Prints statements that validate expression `val` with validator `v`. loops counts the
 * enclosing loops: each has its own variables (i, k, e, then i2, k2, e2, …).
 */
export function printStmts(g: GoModelGenerator, stmts: Stmt<Site>[], val: string, v: string, out: Code, loops = 0): void {
  const n = loops ? String(loops + 1) : "";
  for (const s of stmts) {
    switch (s.kind) {
      case "check":
        s.site.print(val, v, out);
        break;
      case "call":
        out.line(`${val}.ValidateWith(${v})`);
        break;
      case "items":
        out.open(`for i${n}, e${n} := range ${rangeExpr(val)} {`);
        printStmts(g, s.body, `e${n}`, `${v}.At(i${n})`, out, loops + 1);
        out.close();
        break;
      case "entries":
        out.open(`for k${n}, e${n} := range ${g.orderedRecords ? `${val}.All()` : rangeExpr(val)} {`);
        printStmts(g, s.body, `e${n}`, `${v}.At(k${n})`, out, loops + 1);
        out.close();
        break;
      case "ifSet":
        out.open(`if x, ok := ${val}.Get(); ok {`);
        printStmts(g, s.body, "x", v, out, loops);
        out.close();
        break;
    }
  }
}

/** Prints the validation of members whose Go fields are exprs. */
function printFields(g: GoModelGenerator, fields: ReturnType<Plan["fields"]>, exprs: string[], v: string, out: Code): void {
  for (const f of fields) {
    const x = exprs[f.i];
    if (f.guarded) {
      out.open(`if ${x} != nil {`);
      printStmts(g, f.body, `(*${x})`, at(v, f.step), out);
      out.close();
    } else printStmts(g, f.body, x, at(v, f.step), out);
  }
}

/** Validation of a member outside a declaration: a parameter, a body, a header, a part. */
export function printMember(g: GoModelGenerator, m: Member<Site, Decl>, expr: string, v: string, out: Code): void {
  printFields(g, g.plan.fields([m]), [expr], v, out);
}

/** Prints the body of the ValidateWith method of d (receiver recv, validator v). */
export function printMethod(g: GoModelGenerator, d: Decl, name: string, recv: string, out: Code): void {
  const m: Method<Site> = g.plan.method(declShape(g, d));
  switch (m.kind) {
    case "alias":
      printStmts(g, m.body, d.kind === "array" ? recv : `${(d.scalarBase ?? d.enumBase)!.expr}(${recv})`, "v", out);
      break;
    case "object": {
      const exprs = d.kind === "tuple" ? d.tupleItems!.map((_, i) => `${recv}.Item${i}`) : checkedFields(d).map((f) => `${recv}.${f.goName}`);
      printFields(g, m.fields, exprs, "v", out);
      if (m.extra) printExtra(g, m.extra, m.reserved, `${recv}.AdditionalProperties`, out);
      break;
    }
    case "union":
      printVariants(g, d, name, m, recv, out);
      break;
  }
  for (const s of m.after) s.print(recv, "v", out);
}

function printExtra(g: GoModelGenerator, body: Stmt<Site>[], reserved: string[], val: string, out: Code): void {
  out.open(`for k, e := range ${val}${g.orderedRecords ? ".All()" : ""} {`);
  if (reserved.length) {
    out.open("switch k {").line(`case ${reserved.map(goString).join(", ")}:`);
    out.line(`\tv.At(k).Add("additionalProperties", "additional property collides with a declared property")`).close();
  }
  printStmts(g, body, "e", "v.At(k)", out, 1);
  out.line("_ = e");
  out.close();
}

function printVariants(g: GoModelGenerator, d: Decl, name: string, m: Method<Site> & { kind: "union" }, recv: string, out: Code): void {
  out.open(`switch ${recv}.u.Kind {`);
  unionVariants(d).forEach((vr, i) => {
    const body = new Code();
    printStmts(g, m.bodies[i], "val", m.inner.reduce(at, "v"), body);
    for (const s of m.sites[i]) s.print(recv, "v", body);
    if (!m.bodies[i].length && !m.sites[i].length) return;
    out.line(`case ${i + 1}:`);
    if (m.bodies[i].length) out.line(`\tval := ${recv}.u.Value.(${vr.type.expr})`);
    // Diagnostics: the violations found in the held variant belong to it.
    const label = g.diagnosticMetadata ? d.labels?.[i] : undefined;
    if (label !== undefined) out.line("\tmark := v.Mark()");
    for (const l of body.toString().replace(/\n$/, "").split("\n")) out.line("\t" + l);
    if (label !== undefined) out.line(`\tv.InVariant(mark, ${goString(vr.name)}, ${goString(label)})`);
  });
  out.line("case 0:");
  out.line(`\tv.Add("union", "no variant of ${name} is set")`);
  out.close();
}
