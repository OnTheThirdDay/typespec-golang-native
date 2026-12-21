/**
 * The JSON of models: the bodies of MarshalJSON and UnmarshalJSON. What they do is decided by the
 * verified generator (verified/Objects.dfy); this file describes models to it and prints its
 * statements as Go.
 */
import { type ModelProperty, resolveEncodedName } from "@typespec/compiler";
import { type Code, goString } from "./gowriter.js";
import type { Decl, GoModelGenerator, GoType } from "./model.js";
import { type ObjectDecl, knownNames, planObject, sameName } from "./verified/objects.js";

function describe(g: GoModelGenerator, d: Decl): ObjectDecl {
  return {
    props: d.fields!.map((f) => ({
      name: f.json,
      optional: f.optional,
      respondNull: !!f.nullInResponse,
      content: f.never ? "never" : f.literal ? "constant" : "value",
      nullable: f.type.cat === "nullable",
    })),
    extra: d.additional ? "kept" : d.closed || g.unknownPolicy === "tsgo.RejectUnknown" ? "refused" : "dropped",
    ignored: [...new Set((d.ignored ?? []).map((p) => resolveEncodedName(g.program, p, "application/json")))],
  };
}

/** The JSON names an additional property of d cannot have. */
export function reservedNames(g: GoModelGenerator, d: Decl): string[] {
  return knownNames(describe(g, d));
}

/** Reports the models with two properties of the same JSON name. */
export function checkNames(g: GoModelGenerator, report: (prop: ModelProperty, type: string, reason: string) => void): void {
  for (const d of g.decls) {
    if (d.kind !== "model") continue;
    const same = sameName(describe(g, d));
    if (!same) continue;
    const [a, b] = same.map((i) => d.fields![i]);
    report(b.prop, d.baseName, `its properties '${a.prop.name}' and '${b.prop.name}' have the same JSON name '${b.json}'`);
  }
}

/** The statements of MarshalJSON (or MarshalResponseJSON) that write the properties to w. */
export function printWrites(g: GoModelGenerator, d: Decl, response: boolean, codec: (t: GoType) => string, out: Code): void {
  for (const s of planObject(describe(g, d), response).writes) {
    if (s.kind === "additional") {
      const names = s.declared.map((n) => ", " + goString(n)).join("");
      out.line(`tsgo.${g.orderedRecords ? "WriteAdditionalOrdered" : "WriteAdditional"}(w, m.AdditionalProperties, ${codec(d.additional!)}${names})`);
      continue;
    }
    const f = d.fields![s.prop];
    const name = goString(s.name);
    if (s.kind === "literal") out.line(`tsgo.WriteField(w, ${name}, ${f.type.expr}(${f.literal!.value}), ${f.literal!.codec})`);
    else out.line(`tsgo.${{ field: "WriteField", optional: "WriteOptionalField", optionalOrNull: "WriteOptionalOrNull" }[s.kind]}(w, ${name}, m.${f.goName}, ${codec(f.type)})`);
  }
}

/** The statements of UnmarshalJSON that read r into out; `failed` is what it returns for an error err. */
export function printReads(g: GoModelGenerator, d: Decl, failed: string, out: Code): void {
  for (const s of planObject(describe(g, d), false).reads) {
    switch (s.kind) {
      case "required":
      case "optional": {
        const f = d.fields![s.prop];
        out.line(`tsgo.${s.kind === "required" ? "ReadRequired" : "ReadOptional"}(r, ${goString(s.name)}, &out.${f.goName}, ${f.type.codec})`);
        break;
      }
      case "literal":
        out.line(`tsgo.ReadLiteral(r, ${goString(s.name)}, ${d.fields![s.prop].literal!.codec})`);
        break;
      case "never":
        out.line(`tsgo.ReadNever(r, ${goString(s.name)})`);
        break;
      case "ignore":
        out.line(`r.Ignore(${s.names.map(goString).join(", ")}) // excluded by visibility: accepted and discarded`);
        break;
      case "additional":
        out.line(`tsgo.${g.orderedRecords ? "ReadAdditionalOrdered" : "ReadAdditional"}(r, &out.AdditionalProperties, ${d.additional!.codec})`);
        break;
      case "finish":
        out.open(`if err := r.Finish(${s.reject ? "tsgo.RejectUnknown" : "tsgo.IgnoreUnknown"}); err != nil {`).line(`return ${failed}`).close();
        break;
    }
  }
}
