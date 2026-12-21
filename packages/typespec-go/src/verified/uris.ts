// Glue between the emitter and the verified binding of path and query parameters
// (verified/UriSpec.dfy and verified/Uris.dfy, compiled into dafny.generated.ts).
//
// Trusted: it converts templates and parameters into the Dafny datatypes and the decisions back.
// Keep it a plain field-by-field conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";

const { _dafny, Spec, UriSpec, Uris } = dafny;

/** The operator of an RFC 6570 expression. */
export type UriOp = "" | "+" | "." | "/" | ";";

/** A variable of the path of a URI template (UriSpec.Var). */
export interface PathVar {
  op: UriOp;
  name: string;
  explode: boolean;
  optional: boolean;
  shape: "one" | "items" | "fields";
  /** The characters (bytes) of the texts of its values; undefined: any. */
  chars?: string;
}

/** Literal text, as it is written in an escaped path, or a variable (UriSpec.Elem). */
export type PathElem = { lit: string } | PathVar;

/** A part of the regular expression of a path (UriSpec.Part). */
export type PathPart =
  | { kind: "text"; text: string }
  | { kind: "plain"; prefix: string; without: string[]; optional: boolean }
  | { kind: "named"; name: string; without: string[]; repeated: boolean; optional: boolean };

/** What a query parameter reads (UriSpec.Reader). rest: what happens to undeclared names. */
export type QueryReader = { name: string } | { fields: string[]; rest: "kept" | "refused" | "ignored" };

/** The names an exploded object reads (UriSpec.Names). */
export type QueryNames = { except: string[] } | { only: string[] };

const nat = (n: number): any => new BigNumber(n);
const str = (s: string): any => _dafny.Seq.UnicodeFromString(s);
const seq = (xs: any[]): any => _dafny.Seq.of(...xs);
const list = (s: any): any[] => [...s.Elements];
const text = (s: any): string => s.toVerbatimString(false);

function toVar(v: PathVar): any {
  const { Op, Shape, Var } = UriSpec;
  const op = { "": Op.create_Simple(), "+": Op.create_Reserved(), ".": Op.create_Label(), "/": Op.create_Segment(), ";": Op.create_Matrix() }[v.op];
  const shape = { one: Shape.create_One(), items: Shape.create_Items(), fields: Shape.create_Fields() }[v.shape];
  const chars = v.chars === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(_dafny.Set.fromElements(...list(str(v.chars))));
  return Var.create_Var(op, str(v.name), v.explode, v.optional, shape, chars);
}

export const toElems = (es: PathElem[]): any =>
  seq(es.map((e) => ("lit" in e ? UriSpec.Elem.create_Lit(str(e.lit)) : UriSpec.Elem.create_Hole(toVar(e)))));

function fromParts(ps: any): PathPart[] {
  return list(ps).map((p): PathPart => {
    if (p.is_Text) return { kind: "text", text: text(p.dtor_text) };
    const without = [...p.dtor_without.Elements].map((c) => text(seq([c]))).sort();
    if (p.is_Plain) return { kind: "plain", prefix: text(p.dtor_prefix), without, optional: p.dtor_optional };
    return { kind: "named", name: text(p.dtor_name), without, repeated: p.dtor_repeated, optional: p.dtor_optional };
  });
}

/** The regular expression of a path; undefined: two choices of values have the same path (Uris.Plan). */
export function planPath(es: PathElem[]): PathPart[] | undefined {
  const plan = Uris.__default.Plan(toElems(es));
  return plan.is_None ? undefined : fromParts(plan.dtor_value);
}

/** The parts of a path before it is checked that its variables can be told apart (Uris.PartsOf). */
export function pathParts(es: PathElem[]): PathPart[] {
  return fromParts(Uris.__default.PartsOf(toElems(es), _dafny.Set.Empty));
}

/** Whether the items or fields of a value can run into each other (Uris.Blends). */
export function blends(v: PathVar): boolean {
  return Uris.__default.Blends(toVar(v));
}

/** Whether the variable at index k is read by the index of its segment (Uris.FillsSegments). */
export function fillsSegments(es: PathElem[], k: number): boolean {
  return Uris.__default.FillsSegments(toElems(es), nat(k));
}

/** The index of the segment, after the leading slash, at which element k starts (Uris.SegmentIndex). */
export function segmentIndex(es: PathElem[], k: number): number {
  return Uris.__default.SegmentIndex(toElems(es), nat(k)).toNumber();
}

export const toReaders = (rs: QueryReader[]): any => {
  const { Reader, Rest } = UriSpec;
  const rest = { kept: Rest.create_Kept(), refused: Rest.create_Refused(), ignored: Rest.create_Ignored() };
  return seq(rs.map((r) => ("name" in r ? Reader.create_Single(str(r.name)) : Reader.create_Exploded(seq(r.fields.map(str)), rest[r.rest]))));
};

/** Whether two parameters read the same names of the query (Uris.Shared). */
export function sharedNames(rs: QueryReader[]): boolean {
  return Uris.__default.Shared(toReaders(rs));
}

/** The names that the exploded object rs[i] reads (Uris.NamesFor). */
export function namesFor(rs: QueryReader[], literals: string[], i: number): QueryNames {
  const n = Uris.__default.NamesFor(toReaders(rs), seq(literals.map(str)), nat(i));
  const names = list(n.dtor_names).map(text);
  return n.is_Except ? { except: names } : { only: names };
}
