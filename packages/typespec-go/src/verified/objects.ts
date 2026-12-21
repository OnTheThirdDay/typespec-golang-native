// Glue between the emitter and the verified generator of MarshalJSON and UnmarshalJSON bodies
// (verified/ObjectSpec.dfy and verified/Objects.dfy, compiled into dafny.generated.ts).
//
// Trusted: it converts a model into the Dafny datatypes and statements back. Keep it a plain
// field-by-field conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";

const { _dafny, Spec, ObjectSpec, Objects } = dafny;

/** A property as the proofs see it (ObjectSpec.Prop). */
export interface ObjectProp {
  name: string;
  optional: boolean;
  /** In responses, null is written while the property is unset. */
  respondNull: boolean;
  /** value: a Go field; constant: a required literal without one; never: it must be absent. */
  content: "value" | "constant" | "never";
  /** The type of a value is nullable. */
  nullable: boolean;
}

/** A model (ObjectSpec.Decl.Object). extra: what happens to undeclared properties. */
export interface ObjectDecl {
  props: ObjectProp[];
  extra: "dropped" | "refused" | "kept";
  ignored: string[];
}

/** ObjectSpec.Read; prop is the index of the property. */
export type ReadStmt =
  | { kind: "required" | "optional" | "literal"; name: string; prop: number }
  | { kind: "never"; name: string }
  | { kind: "ignore"; names: string[] }
  | { kind: "additional" }
  | { kind: "finish"; reject: boolean };

/** ObjectSpec.Write. */
export type WriteStmt =
  | { kind: "field" | "optional" | "optionalOrNull" | "literal"; name: string; prop: number }
  | { kind: "additional"; declared: string[] };

const nat = (n: number): any => new BigNumber(n);
const str = (s: string): any => _dafny.Seq.UnicodeFromString(s);
const seq = (xs: any[]): any => _dafny.Seq.of(...xs);
const list = (s: any): any[] => [...s.Elements];
const text = (s: any): string => s.toVerbatimString(false);

// Codecs are numbered by property: the statements only name them.
const leaf = (codec: number): any => ObjectSpec.Type.create_Leaf(nat(codec));

function toDecl(d: ObjectDecl): any {
  const { Content, Extra, Prop, Decl, Type, Val } = ObjectSpec;
  const props = d.props.map((p, i) => {
    const content =
      p.content === "never" ? Content.create_Never()
      : p.content === "constant" ? Content.create_Constant(nat(i), Val.create_Atom(nat(0)))
      : Content.create_Holds(p.nullable ? Type.create_OrNull(leaf(i)) : leaf(i));
    return Prop.create_Prop(str(p.name), p.optional, p.respondNull, content);
  });
  const extra = d.extra === "kept" ? Extra.create_Kept(leaf(d.props.length)) : d.extra === "refused" ? Extra.create_Refused() : Extra.create_Dropped();
  return Decl.create_Object(seq(props), extra, seq(d.ignored.map(str)));
}

/** Two properties with the same JSON name (Objects.SameName), if any. */
export function sameName(d: ObjectDecl): [number, number] | undefined {
  const r = Objects.__default.SameName(toDecl(d).dtor_props);
  return r.is_Some ? [r.dtor_value[0].toNumber(), r.dtor_value[1].toNumber()] : undefined;
}

/** The statements of UnmarshalJSON and MarshalJSON, or of MarshalResponseJSON (Objects.GenDecl). */
export function planObject(d: ObjectDecl, response: boolean): { reads: ReadStmt[]; writes: WriteStmt[] } {
  const decl = toDecl(d);
  if (!Objects.__default.Writable(decl)) throw new Error("internal error: a model that cannot be written reached code generation");
  const m = Objects.__default.GenDecl(decl, response);
  return { reads: list(m.dtor_decoding).map(fromRead), writes: list(m.dtor_encoding).map(fromWrite) };
}

/** The names the model gives a meaning to: no additional property can have one (ObjectSpec.Known). */
export function knownNames(d: ObjectDecl): string[] {
  return [...new Set([...d.props.map((p) => p.name), ...d.ignored])];
}

/** Whether a property of a merge patch gets a nullable type (Objects.PatchType). */
export function patchAddsNull(optional: boolean, nullable: boolean): boolean {
  const t = nullable ? ObjectSpec.Type.create_OrNull(leaf(0)) : leaf(0);
  return Objects.__default.PatchType(optional, t).is_OrNull && !nullable;
}

function fromRead(s: any): ReadStmt {
  if (s.is_ReadRequired) return { kind: "required", name: text(s.dtor_name), prop: s.dtor_field.toNumber() };
  if (s.is_ReadOptional) return { kind: "optional", name: text(s.dtor_name), prop: s.dtor_field.toNumber() };
  if (s.is_ReadLiteral) return { kind: "literal", name: text(s.dtor_name), prop: s.dtor_codec.toNumber() };
  if (s.is_ReadNever) return { kind: "never", name: text(s.dtor_name) };
  if (s.is_Ignore) return { kind: "ignore", names: list(s.dtor_names).map(text) };
  if (s.is_ReadAdditional) return { kind: "additional" };
  if (s.is_Finish) return { kind: "finish", reject: s.dtor_reject };
  throw new Error(`internal error: unknown statement ${s}`);
}

function fromWrite(s: any): WriteStmt {
  if (s.is_WriteField) return { kind: "field", name: text(s.dtor_name), prop: s.dtor_field.toNumber() };
  if (s.is_WriteOptionalField) return { kind: "optional", name: text(s.dtor_name), prop: s.dtor_field.toNumber() };
  if (s.is_WriteOptionalOrNull) return { kind: "optionalOrNull", name: text(s.dtor_name), prop: s.dtor_field.toNumber() };
  if (s.is_WriteLiteral) return { kind: "literal", name: text(s.dtor_name), prop: s.dtor_codec.toNumber() };
  if (s.is_WriteAdditional) return { kind: "additional", declared: list(s.dtor_declared).map(text) };
  throw new Error(`internal error: unknown statement ${s}`);
}
