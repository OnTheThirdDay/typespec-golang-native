/**
 * Diagnostic labels of union variants (option diagnostics). A variant's label is, in order:
 * its own @TypeSpecGo.label (on the union variant), the label of the model it holds, the
 * union's label template, then the default: the discriminator value (discriminated unions and
 * models with @discriminator), the default variant's or base model's name, the union variant's
 * name, or the Go variant name. Templates are resolved against the variant model's constants.
 */
import type { Diagnostic, Model, Type, Union, UnionVariant } from "@typespec/compiler";
import { unionVariants } from "./accessors.js";
import { getLabel, type LabelDeclaration } from "./decorators.js";
import { createDiagnostic } from "./lib.js";
import type { Decl, GoModelGenerator } from "./model.js";

/** Computes d.labels for every union; reports invalid and ambiguous labels. */
export function computeLabels(g: GoModelGenerator, decls: Decl[], diagnostics: Diagnostic[]): void {
  const program = g.program;
  const reported = new Set<string>();
  const report = (site: unknown, reason: string) => {
    if (reported.has(reason)) return; // a labelled model can be a variant of several unions
    reported.add(reason);
    diagnostics.push(createDiagnostic({ code: "invalid-label", target: site as Type, format: { reason } }));
  };
  for (const d of decls) {
    if (d.kind !== "union" && d.kind !== "poly") continue;
    const variants = unionVariants(d);
    const unionLabel = d.source.kind === "Union" ? getLabel(program, d.source as Union) : undefined;
    const declared: (LabelDeclaration | undefined)[] = [];
    d.labels = variants.map((v, i) => {
      const src = v.source;
      const own = src?.kind === "UnionVariant" ? getLabel(program, src as UnionVariant) : undefined;
      const model = v.type.decl?.kind === "model" ? (v.type.decl.source as Model) : undefined;
      const decl = own ?? (model && getLabel(program, model)) ?? unionLabel;
      declared[i] = decl;
      if (decl) return resolveTemplate(decl, v.type.decl, report) ?? v.name;
      if ("tag" in v && v.tag !== undefined) return v.tag;
      if (i >= (d.variants?.length ?? 0)) {
        // The default variant of a discriminated union, or the base model of a polymorphic one.
        const t = src?.kind === "UnionVariant" ? (src as UnionVariant).type : src;
        return t && "name" in t && typeof t.name === "string" && t.name ? t.name : v.name;
      }
      if (src?.kind === "UnionVariant" && typeof (src as UnionVariant).name === "string") return (src as UnionVariant).name as string;
      return v.name;
    });
    // Two variants with the same declared label could not be told apart in diagnostics.
    const seen = new Map<string, number>();
    d.labels.forEach((label, i) => {
      const j = seen.get(label);
      if (j !== undefined && (declared[i] || declared[j])) {
        report((declared[i] ?? declared[j])!.site, `variants ${variants[j].name} and ${variants[i].name} of ${d.baseName} both have the label "${label}"`);
      }
      seen.set(label, i);
    });
  }
}

/** Resolves a label template against the constants of a variant model (undefined on error). */
function resolveTemplate(decl: LabelDeclaration, model: Decl | undefined, report: (site: unknown, reason: string) => void): string | undefined {
  const t = decl.template;
  let out = "";
  for (let i = 0; i < t.length; i++) {
    const c = t[i];
    if ((c === "{" || c === "}") && t[i + 1] === c) {
      out += c;
      i++;
      continue;
    }
    if (c === "}") {
      report(decl.site, `unmatched "}" in "${t}" (write "}}" for a literal brace)`);
      return undefined;
    }
    if (c !== "{") {
      out += c;
      continue;
    }
    const end = t.indexOf("}", i + 1);
    if (end < 0) {
      report(decl.site, `unmatched "{" in "${t}" (write "{{" for a literal brace)`);
      return undefined;
    }
    const name = t.slice(i + 1, end);
    i = end;
    if (!/^[A-Za-z_$][\w$]*$/.test(name)) {
      report(decl.site, `"{${name}}" in "${t}" does not name a property`);
      return undefined;
    }
    if (!model || model.kind !== "model") {
      report(decl.site, `"{${name}}" in "${t}" needs a model variant with that constant property`);
      return undefined;
    }
    const field = (model.fields ?? []).find((f) => f.prop.kind === "ModelProperty" && f.prop.name === name);
    if (!field) {
      report(decl.site, `${model.baseName} has no property "${name}" (template "${t}")`);
      return undefined;
    }
    if (field.constant === undefined) {
      report(decl.site, `property "${name}" of ${model.baseName} is not a constant (a required property of a single literal type), so it cannot identify the variant (template "${t}")`);
      return undefined;
    }
    const value = JSON.parse(field.constant);
    out += typeof value === "string" ? value : field.constant;
  }
  if (out === "") {
    report(decl.site, `the label "${t}" is empty`);
    return undefined;
  }
  return out;
}
