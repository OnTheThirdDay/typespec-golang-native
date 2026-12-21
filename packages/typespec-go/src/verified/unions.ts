// Glue between the emitter and the verified decisions behind unions (verified/UnionSpec.dfy and
// verified/Unions.dfy, compiled into dafny.generated.ts).
//
// Trusted: it converts types into the Dafny datatypes and the decisions back into plain values.
// Keep it a plain field-by-field conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";

const { _dafny, Spec, UnionSpec, Unions } = dafny;

export type Kind = "object" | "array" | "string" | "number" | "bool" | "null";
const KINDS: Kind[] = ["object", "array", "string", "number", "bool", "null"];

/** The JSON a type reads (UnionSpec.Reader); D is a declaration. */
export type Reader<D> = { kind: "codec"; kinds: Kind[] } | { kind: "nullable"; inner: Reader<D> } | { kind: "named"; decl: D };

/** UnionSpec.ReaderDecl. */
export type ReaderDecl<D> = { kind: "single"; reader: Reader<D> } | { kind: "anyOf"; variants: Reader<D>[] };

/** How the objects of a type use the discriminator property (UnionSpec.Layout). */
export type Layout =
  | { kind: "constant"; value: string }
  | { kind: "variable" }
  | { kind: "undeclared"; open: boolean }
  | { kind: "choice"; of: Layout[] }
  | { kind: "noObject" };

/** How the object of a variant is written (UnionSpec.Write). */
export type Write = { kind: "asIs" } | { kind: "checked" } | { kind: "added"; mayHave: boolean };

/** Why a union cannot be generated (Unions.Problem). */
export type UnionProblem = { kind: "sameNames" } | { kind: "duplicateTag" | "wrongConstant" | "someDeclare" | "notAnObject" | "tagLost"; variant: number };

/** A discriminated union (UnionSpec.Union): how each named variant is written. */
export interface UnionPlan {
  writes: Write[];
  /** MarshalJSON can fail for the variant (the fallback is last). */
  mayFail: boolean[];
}

const str = (s: string): any => _dafny.Seq.UnicodeFromString(s);
const seq = (xs: any[]): any => _dafny.Seq.of(...xs);
const option = (x: any): any => (x === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(x));

const toKind = (k: Kind): any => UnionSpec.Kind[`create_K${k[0].toUpperCase()}${k.slice(1)}`]();
const fromKinds = (s: any): Kind[] => KINDS.filter((k) => s.contains(toKind(k)));

function toLayout(l: Layout): any {
  switch (l.kind) {
    case "constant":
      return UnionSpec.Layout.create_Constant(str(l.value));
    case "variable":
      return UnionSpec.Layout.create_Variable();
    case "undeclared":
      return UnionSpec.Layout.create_Undeclared(l.open);
    case "choice":
      return UnionSpec.Layout.create_Choice(seq(l.of.map(toLayout)));
    case "noObject":
      return UnionSpec.Layout.create_NoObject();
  }
}

function fromWrite(w: any): Write {
  if (w.is_AsIs) return { kind: "asIs" };
  if (w.is_Checked) return { kind: "checked" };
  if (w.is_Added) return { kind: "added", mayHave: w.dtor_mayHave };
  throw new Error(`internal error: unknown write ${w}`);
}

function fromProblem(p: any): UnionProblem {
  if (p.is_SameNames) return { kind: "sameNames" };
  const variant = p.dtor_variant.toNumber();
  if (p.is_DuplicateTag) return { kind: "duplicateTag", variant };
  if (p.is_WrongConstant) return { kind: "wrongConstant", variant };
  if (p.is_SomeDeclare) return { kind: "someDeclare", variant };
  if (p.is_NotAnObject) return { kind: "notAnObject", variant };
  if (p.is_TagLost) return { kind: "tagLost", variant };
  throw new Error(`internal error: unknown problem ${p}`);
}

/** Plans a discriminated union (Unions.PlanOf); the layouts are those of the tagged variants. */
export function planUnion(prop: string, envelope: string | undefined, tags: string[], layouts: Layout[], fallback?: Layout): UnionPlan | UnionProblem {
  const r = Unions.__default.PlanOf(str(prop), option(envelope === undefined ? undefined : str(envelope)), seq(tags.map(str)), seq(layouts.map(toLayout)), option(fallback && toLayout(fallback)));
  if (r.is_Rejected) return fromProblem(r.dtor_problem);
  const count = tags.length + (fallback ? 1 : 0);
  return {
    writes: [...r.dtor_union.dtor_writes.Elements].map(fromWrite),
    mayFail: Array.from({ length: count }, (_, k) => Unions.__default.MayFail(r.dtor_union, new BigNumber(k))),
  };
}

/** The JSON kinds that each type of a set of declarations reads (Unions.Kinds). */
export class KindPlan<D> {
  private readonly index = new Map<D, number>();
  private readonly sets: any;
  /** The declarations that read the same JSON value again and again (Unions.Cyclic). */
  readonly cyclic: D[];

  constructor(decls: D[], describe: (d: D) => ReaderDecl<D>) {
    decls.forEach((d, i) => this.index.set(d, i));
    const ds = seq(
      decls.map((d) => {
        const r = describe(d);
        return r.kind === "single" ? UnionSpec.ReaderDecl.create_Single(this.toReader(r.reader)) : UnionSpec.ReaderDecl.create_AnyOf(seq(r.variants.map((v) => this.toReader(v))));
      }),
    );
    this.sets = Unions.__default.Kinds(ds);
    const layered = Unions.__default.Layered(ds).is_Some;
    const marks: boolean[] = layered ? [] : [...Unions.__default.Cyclic(ds).Elements];
    this.cyclic = decls.filter((_, i) => marks[i]);
  }

  /** The kinds a reader reads (Unions.KindsOf). */
  kinds(r: Reader<D>): Kind[] {
    return fromKinds(Unions.__default.KindsOf(this.sets, this.toReader(r)));
  }

  private toReader(r: Reader<D>): any {
    switch (r.kind) {
      case "codec":
        // The id of a codec only matters in the proofs.
        return UnionSpec.Reader.create_Codec(new BigNumber(0), _dafny.Set.fromElements(...r.kinds.map(toKind)));
      case "nullable":
        return UnionSpec.Reader.create_Nullable(this.toReader(r.inner));
      case "named": {
        const i = this.index.get(r.decl);
        if (i === undefined) throw new Error("internal error: kinds of a declaration that is not planned");
        return UnionSpec.Reader.create_Named(new BigNumber(i));
      }
    }
  }
}
