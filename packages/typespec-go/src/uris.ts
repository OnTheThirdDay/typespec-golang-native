/**
 * Path and query parameters: how the path of a URI template is matched, and which names of a
 * query belong to which parameter. Both are decided by the verified core (verified/Uris.dfy);
 * this file describes templates and types to it and prints its decisions.
 */
import type { ModelProperty, Program, Type } from "@typespec/compiler";
import { getEncode, isArrayModelType } from "@typespec/compiler";
import { goString } from "./gowriter.js";
import { isMapType } from "./model.js";
import type { PathPart, QueryNames } from "./verified/uris.js";

/** Prints the regular expression of a path (UriSpec.Part). Each variable is a group. */
export function printPath(parts: PathPart[]): string {
  return `^${parts.map(printPart).join("")}$`;
}

function printPart(p: PathPart): string {
  if (p.kind === "text") return escapeRe(p.text);
  if (p.kind === "named") {
    const item = `(?:;${escapeRe(p.name)}(?:=${printClass(p.without)}*)?)`;
    return `(${item}${p.repeated ? (p.optional ? "*" : "+") : p.optional ? "?" : ""})`;
  }
  const body = printClass(p.without);
  if (!p.prefix) return `(${body}${p.optional ? "*" : "+"})`;
  return p.optional ? `((?:${escapeRe(p.prefix)}${body}*)?)` : `(${escapeRe(p.prefix)}${body}*)`;
}

/** [^…]: the separators a value cannot contain, then ";/?#" in that order. */
function printClass(chars: string[]): string {
  const fixed = ";/?#";
  const without = [...chars.filter((c) => !fixed.includes(c)), ...fixed.split("").filter((c) => chars.includes(c))];
  return `[^${without.map((c) => c.replace(/[\]\\^\-[]/, "\\$&")).join("")}]`;
}

/** Prints the names an exploded object reads (UriSpec.Names). */
export function printNames(n: QueryNames): string {
  return "only" in n ? `tsgo.OnlyNames(${n.only.map(goString).join(", ")})` : `tsgo.ExceptNames(${n.except.map(goString).join(", ")})`;
}

function escapeRe(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

/** The type of the values of a parameter, which never receives null. */
function valueType(t: Type | undefined): Type | undefined {
  if (t?.kind !== "Union") return t;
  const rest = [...t.variants.values()].map((v) => v.type).filter((x) => !(x.kind === "Intrinsic" && x.name === "null"));
  return rest.length === 1 ? valueType(rest[0]) : t;
}

export function shapeOf(type: Type | undefined): "one" | "items" | "fields" {
  const t = valueType(type);
  return t?.kind !== "Model" ? "one" : isArrayModelType(t) ? "items" : "fields";
}

export function isRecord(type: Type): boolean {
  const t = valueType(type);
  return t?.kind === "Model" && isMapType(t);
}

const DIGITS = "0123456789";
const SCALAR_CHARS: Record<string, string> = {
  uint8: DIGITS, uint16: DIGITS, uint32: DIGITS, uint64: DIGITS,
  int8: DIGITS + "-", int16: DIGITS + "-", int32: DIGITS + "-", int64: DIGITS + "-", safeint: DIGITS + "-", integer: DIGITS + "-",
  boolean: "truefals",
};

/**
 * The characters of the texts of a parameter's values (of the items of an array), as bytes;
 * undefined: any. Integers, booleans, enums and literals have few characters, so that
 * `{major}.{minor}` can be read when `major` is an integer.
 */
export function textChars(program: Program, prop: ModelProperty): string | undefined {
  if (getEncode(program, prop)) return undefined;
  const chars = (t: Type): string | undefined => {
    switch (t.kind) {
      case "Scalar":
        for (let s: typeof t | undefined = t; s; s = s.baseScalar) {
          if (getEncode(program, s)) return undefined;
          if (program.checker.isStdType(s)) return SCALAR_CHARS[s.name];
        }
        return undefined;
      case "String":
      case "Number":
      case "Boolean":
        return Buffer.from(String(t.kind === "Number" ? t.valueAsString : t.value), "utf8").toString("latin1");
      case "EnumMember":
        return Buffer.from(String(t.value ?? t.name), "utf8").toString("latin1");
      case "Enum":
        return join([...t.members.values()]);
      case "Union":
        return valueType(t) !== t ? chars(valueType(t)!) : join([...t.variants.values()].map((v) => v.type));
      case "Model":
        return isArrayModelType(t) ? chars(t.indexer!.value) : undefined;
      default:
        return undefined;
    }
  };
  const join = (types: Type[]): string | undefined => {
    const all = types.map(chars);
    return all.includes(undefined) ? undefined : all.join("");
  };
  return chars(prop.type);
}
