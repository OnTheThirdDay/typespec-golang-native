/**
 * Opt-in read accessors (options `default-getters` and `union-accessors`). Both only read: field
 * representation, presence, serialization and ApplyDefaults are unchanged.
 *
 * Default-aware getters: an optional model property with a declared default gets
 * `Get<Field>() T`, the stored value when present (an explicit null included) and otherwise a
 * freshly decoded copy of the default, the value ApplyDefaults would store.
 *
 * Common-property union accessors: a property that every variant of a union has, read the same
 * way, gets `Get<Field>() (T, bool)`; false means that no variant is set. A variant model reads a
 * property as its Go field type, except that an optional property with a default reads as its
 * effective value: required or defaulted properties read as T, optional ones without a default as
 * *T (nil when absent). A variant that is itself a union (a nested union, a derived model with its
 * own discriminator) contributes the properties its own accessors read. Properties of every
 * variant that are read differently are listed, with the reason, in the union's doc comment.
 */
import { Code, docComment, goRawString, goString } from "./gowriter.js";
import type { Type } from "@typespec/compiler";
import type { Decl, Field, GoModelGenerator, GoType } from "./model.js";

/** Methods a generated model or union can have besides its getters or accessors. */
const RESERVED_METHODS = [
  "MarshalJSON", "MarshalResponseJSON", "UnmarshalJSON", "MarshalText", "UnmarshalText", "Validate", "ValidateWith",
  "ApplyDefaults", "ValidateExtension", "FromXMLNode", "ToXMLNode", "Kind",
];

/** Whether a field gets a default-aware getter: optional with a declared default. */
function hasGetter(f: Field): boolean {
  return f.optional && f.defaultJson !== undefined && !f.literal && !f.never;
}

const getterNames = new WeakMap<Decl, Map<Field, string>>();

/**
 * Getter names of a model: `Get<Field>`, followed by `_` until it differs from every field,
 * generated method and earlier getter (fields keep their names). Deterministic: field order.
 */
export function modelGetterNames(d: Decl): Map<Field, string> {
  let names = getterNames.get(d);
  if (names) return names;
  names = new Map();
  const fields = d.fields ?? [];
  const taken = new Set([...RESERVED_METHODS, "AdditionalProperties", ...fields.filter((f) => !f.literal && !f.never).map((f) => f.goName)]);
  for (const f of fields) {
    if (!hasGetter(f)) continue;
    let n = "Get" + f.goName;
    while (taken.has(n)) n += "_";
    taken.add(n);
    names.set(f, n);
  }
  getterNames.set(d, names);
  return names;
}

/** Statements returning the effective value of defaulted field `f` of `val`, then `ret`. */
function effectiveValue(f: Field, val: string, ret: string, out: Code): void {
  out.open(`if ${val}.${f.goName} != nil {`).line(`return *${val}.${f.goName}${ret}`).close();
  out.line(`return tsgo.MustDecode(${f.type.codec}, ${goRawString(f.defaultJson!)})${ret}`);
}

/** Wraps a paragraph at word boundaries (doc comments of generated declarations). */
function wrap(text: string, width = 96): string {
  const lines: string[] = [];
  let line = "";
  for (const word of text.split(/\s+/).filter(Boolean)) {
    if (line && line.length + 1 + word.length > width) {
      lines.push(line);
      line = word;
    } else line = line ? `${line} ${word}` : word;
  }
  if (line) lines.push(line);
  return lines.join("\n");
}

/** Default-aware getters of a model (option default-getters). */
export function emitDefaultGetters(g: GoModelGenerator, d: Decl, N: string, out: Code): void {
  if (!g.defaultGetters) return;
  for (const [f, name] of modelGetterNames(d)) {
    const json = f.defaultJson!;
    out.raw(docComment(wrap(
      `${name} returns the ${goString(f.json)} property, or its default value when the property is absent` +
        (json.length <= 60 && !/[\r\n]/.test(json) ? ` (JSON ${json}).` : ".") +
        (f.type.cat === "nullable" ? " An explicit null is returned as null." : "") +
        " A present value is returned as stored; the default is decoded on every call, so it shares no memory with the model or with other results.",
    )));
    out.open(`func (m ${N}) ${name}() ${f.type.expr} {`);
    effectiveValue(f, "m", "", out);
    out.close();
    out.line();
  }
}

// ------------------------------------------------------------------------------- union accessors

/** How a variant reads a property. */
interface Read {
  /** "value": always present (required or defaulted); "optional": *T, nil when absent. */
  form: "value" | "optional";
  /** Go type of the value: T, or *T for "optional". */
  type: string;
  /** The property's Go field type, for messages. */
  field: string;
  /** Base of the accessor name: the Go field name, or a nested accessor's name without Get. */
  base: string;
  /** Whether an absent property reads as its default (here or in a nested variant). */
  defaulted: boolean;
  /** Statements returning the property of `val` (a value of the variant type) and true. */
  emit(val: string, out: Code): void;
}

type Member = { read: Read } | { reason: string };

interface Accessor {
  json: string;
  name: string;
  /** The read of each variant, in Kind order. */
  reads: Read[];
}

interface Accessors {
  list: Accessor[];
  omitted: { json: string; reason: string }[];
}

const accessorCache = new WeakMap<Decl, Accessors | null>();

/** Variants of a union or polymorphic declaration in Kind order (1, 2, …), fallback last. */
export function unionVariants(d: Decl): { name: string; type: GoType; tag?: string; source?: Type }[] {
  const fallback = d.fallback && (d.discriminator || d.kind === "poly") ? [d.fallback] : [];
  return [...(d.variants ?? []), ...fallback];
}

function isUnion(d: Decl | undefined): d is Decl {
  return !!d && (d.kind === "union" || d.kind === "poly");
}

/** Whether a union reaches itself through variants that are unions (it has no accessors then). */
function nestsItself(d: Decl): boolean {
  const seen = new Set<Decl>();
  const visit = (x: Decl): boolean => {
    for (const v of unionVariants(x)) {
      const n = v.type.decl;
      if (!isUnion(n)) continue;
      if (n === d) return true;
      if (!seen.has(n)) {
        seen.add(n);
        if (visit(n)) return true;
      }
    }
    return false;
  };
  return visit(d);
}

/** Properties of a variant by JSON name; undefined if the variant is not a model or union. */
function variantMembers(g: GoModelGenerator, t: GoType): Map<string, Member> | undefined {
  const d = t.decl;
  if (!d || t.cat !== "named") return undefined;
  if (d.kind === "model") {
    const getters = g.defaultGetters ? modelGetterNames(d) : undefined;
    const out = new Map<string, Member>();
    for (const f of d.fields ?? []) {
      if (f.never) continue;
      if (f.literal) {
        out.set(f.json, { reason: `constant ${f.literal.display}` });
        continue;
      }
      const defaulted = hasGetter(f);
      const getter = getters?.get(f);
      const optional = f.optional && !defaulted;
      out.set(f.json, {
        read: {
          form: optional ? "optional" : "value",
          type: optional ? `*${f.type.expr}` : f.type.expr,
          field: f.optional ? `*${f.type.expr}` : f.type.expr,
          base: f.goName,
          defaulted,
          emit: (val, o) => {
            if (!defaulted) o.line(`return ${val}.${f.goName}, true`);
            else if (getter) o.line(`return ${val}.${getter}(), true`);
            else effectiveValue(f, val, ", true", o);
          },
        },
      });
    }
    return out;
  }
  if (isUnion(d)) {
    const a = unionAccessors(g, d);
    if (!a) return undefined;
    const out = new Map<string, Member>();
    for (const { json, name, reads } of a.list) {
      out.set(json, {
        read: { ...reads[0], base: name.slice(3), defaulted: reads.some((r) => r.defaulted), emit: (val, o) => o.line(`return ${val}.${name}()`) },
      });
    }
    for (const { json, reason } of a.omitted) out.set(json, { reason: `no accessor: ${reason}` });
    return out;
  }
  return undefined;
}

/** A Go type without the pointer of an optional property and one level of tsgo.Nullable. */
function nonNull(type: string): string {
  return type.replace(/^\*/, "").replace(/^tsgo\.Nullable\[(.*)\]$/, "$1");
}

/**
 * Accessors of a union: the properties of every variant with the same read form, Go type and
 * nullability. Null when a variant is not a model or union, or when the union nests itself.
 */
export function unionAccessors(g: GoModelGenerator, d: Decl): Accessors | null {
  let a = accessorCache.get(d);
  if (a === undefined) {
    a = computeAccessors(g, d);
    accessorCache.set(d, a);
  }
  return a;
}

function computeAccessors(g: GoModelGenerator, d: Decl): Accessors | null {
  const variants = unionVariants(d);
  if (!variants.length || nestsItself(d)) return null;
  const members: Map<string, Member>[] = [];
  for (const v of variants) {
    const m = variantMembers(g, v.type);
    if (!m) return null;
    members.push(m);
  }
  const list: Accessor[] = [];
  const omitted: Accessors["omitted"] = [];
  const taken = new Set([...RESERVED_METHODS, ...variants.map((v) => "As" + v.name)]);
  // In the order of the first variant's properties.
  for (const json of members[0].keys()) {
    if (!members.every((m) => m.has(json))) continue;
    const per = members.map((m) => m.get(json)!);
    const bad = per.findIndex((m) => "reason" in m);
    if (bad >= 0) {
      omitted.push({ json, reason: `${(per[bad] as { reason: string }).reason} in ${variants[bad].name}` });
      continue;
    }
    const reads = per.map((m) => (m as { read: Read }).read);
    const differs = (f: (r: Read) => string) => reads.some((r) => f(r) !== f(reads[0]));
    if (differs((r) => r.type)) {
      const groups = new Map<string, string[]>();
      reads.forEach((r, i) => groups.set(r.field, [...(groups.get(r.field) ?? []), variants[i].name]));
      const shown = [...groups].map(([type, names]) => `${type} in ${names.join(" and ")}`).join(", ");
      const reason = differs((r) => nonNull(r.type)) ? "Go types differ" : differs((r) => r.form) ? "optional without a default in some variants only" : "nullability differs";
      omitted.push({ json, reason: `${reason} (${shown})` });
      continue;
    }
    let name = "Get" + reads[0].base;
    while (taken.has(name)) name += "_";
    taken.add(name);
    list.push({ json, name, reads });
  }
  return { list, omitted };
}

/** Doc comment paragraph of a union listing the shared properties without an accessor. */
export function omittedAccessorsDoc(g: GoModelGenerator, d: Decl): string {
  if (!g.unionAccessors) return "";
  const a = unionAccessors(g, d);
  // The discriminator is not repeated: Kind identifies the variant.
  const omitted = (a?.omitted ?? []).filter((o) => o.json !== d.discriminator?.property);
  if (!omitted.length) return "";
  return docComment(`\nProperties of every variant without an accessor:\n${omitted.map((o) => `  - ${goString(o.json)}: ${o.reason}`).join("\n")}`);
}

/** Common-property accessors of a union (option union-accessors). */
export function emitUnionAccessors(g: GoModelGenerator, d: Decl, N: string, out: Code): void {
  if (!g.unionAccessors) return;
  const a = unionAccessors(g, d);
  if (!a) return;
  const variants = unionVariants(d);
  for (const { json, name, reads } of a.list) {
    const type = reads[0].type;
    out.raw(docComment(wrap(
      `${name} returns the ${goString(json)} property of the held variant${reads[0].form === "optional" ? " (nil when absent)" : ""} and true, or false if no variant is set.` +
        (reads.some((r) => r.defaulted) ? " An absent property with a default reads as the variant's default value." : ""),
    )));
    out.open(`func (x ${N}) ${name}() (${type}, bool) {`);
    out.open("switch x.u.Kind {");
    variants.forEach((v, i) => {
      out.line(`case ${i + 1}:`);
      const body = new Code();
      body.open(`if val, ok := x.u.Value.(${v.type.expr}); ok {`);
      reads[i].emit("val", body);
      body.close();
      for (const l of body.toString().replace(/\n$/, "").split("\n")) out.line("\t" + l);
    });
    out.close();
    out.line(`var zero ${type}`);
    out.line("return zero, false");
    out.close();
    out.line();
  }
}
