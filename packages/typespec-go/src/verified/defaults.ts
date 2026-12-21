// Glue between the emitter and the verified generator of ApplyDefaults methods
// (verified/DefaultsSpec.dfy and verified/Defaults.dfy, compiled into dafny.generated.ts).
//
// Trusted: it converts types into the Dafny datatypes and statements back. Keep it a plain
// field-by-field conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";

const { _dafny, Spec, DefaultsSpec, Defaults } = dafny;

/** Where a value can have defaults inside (DefaultsSpec.Shape); D is a declaration. */
export type DefaultShape<D> =
  | { kind: "plain" }
  | { kind: "named"; decl: D }
  | { kind: "items" | "entries" | "orNull"; of: DefaultShape<D> };

/** The values a default can decode to (DefaultsSpec.Pattern). */
export type Pattern =
  | { kind: "atom" | "absent" }
  | { kind: "present" | "of"; of: Pattern }
  | { kind: "array" | "dict"; items: Pattern[] }
  | { kind: "struct"; fields: Pattern[]; extra: Pattern[] }
  | { kind: "case"; options: [number, Pattern][] };

/** DefaultsSpec.Field; V is what the emitter knows about the default value. */
export interface DefaultField<D, V> {
  optional: boolean;
  shape: DefaultShape<D>;
  default?: { value: V; pattern: Pattern };
}

/** DefaultsSpec.Body. */
export type DefaultBody<D, V> =
  | { kind: "alias"; shape: DefaultShape<D> }
  | { kind: "object"; fields: DefaultField<D, V>[]; additional?: DefaultShape<D> }
  | { kind: "union"; variants: DefaultShape<D>[] };

/** A statement that applies defaults to one value (DefaultsSpec.Stmt). */
export type DefaultStmt = { kind: "skip" | "call" } | { kind: "items" | "entries" | "ifSet"; body: DefaultStmt };

/** DefaultsSpec.FieldStmt. */
export interface DefaultFieldStmt<V> {
  default?: V;
  guarded: boolean;
  body: DefaultStmt;
}

/** The body of an ApplyDefaults method (DefaultsSpec.Method). */
export type DefaultMethod<V> =
  | { kind: "alias"; body: DefaultStmt }
  | { kind: "object"; fields: DefaultFieldStmt<V>[]; extra: DefaultStmt }
  | { kind: "union"; bodies: DefaultStmt[] };

const nat = (n: number): any => new BigNumber(n);
const seq = (xs: any[]): any => _dafny.Seq.of(...xs);
const list = (s: any): any[] => [...s.Elements];
const option = (x: any): any => (x === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(x));

function toPattern(p: Pattern): any {
  const P = DefaultsSpec.Pattern;
  switch (p.kind) {
    case "atom":
      return P.create_PAtom();
    case "absent":
      return P.create_PAbsent();
    case "present":
      return P.create_PPresent(toPattern(p.of));
    case "of":
      return P.create_POf(toPattern(p.of));
    case "array":
      return P.create_PArray(seq(p.items.map(toPattern)));
    case "dict":
      return P.create_PDict(seq(p.items.map(toPattern)));
    case "struct":
      return P.create_PStruct(seq(p.fields.map(toPattern)), seq(p.extra.map(toPattern)));
    case "case":
      return P.create_PCase(seq(p.options.map(([k, x]) => _dafny.Tuple.of(nat(k), toPattern(x)))));
  }
}

function fromStmt(s: any): DefaultStmt {
  if (s.is_Skip) return { kind: "skip" };
  if (s.is_Call) return { kind: "call" };
  const body = fromStmt(s.dtor_body);
  if (s.is_ForItems) return { kind: "items", body };
  if (s.is_ForEntries) return { kind: "entries", body };
  if (s.is_IfSet) return { kind: "ifSet", body };
  throw new Error(`internal error: unknown statement ${s}`);
}

/** The defaults of a set of declarations: which methods have statements, and whether they end. */
export class DefaultsPlan<D, V> {
  private readonly index = new Map<D, number>();
  private readonly need: any;
  /** The defaults that applying defaults would fill in again and again (Defaults.Rank is None). */
  readonly endless: V[];

  constructor(decls: D[], describe: (d: D) => DefaultBody<D, V>) {
    decls.forEach((d, i) => this.index.set(d, i));
    const found: DefaultField<D, V>[] = [];
    const ds = seq(decls.map((d) => this.toBody(describe(d), found)));
    this.need = Defaults.__default.Needed(ds);
    const patterns = seq(found.map((f) => toPattern(f.default!.pattern)));
    const shapes = seq(found.map((f) => this.toShape(f.shape)));
    if (Defaults.__default.Rank(ds, patterns, shapes).is_Some) this.endless = [];
    else {
      const ranks = list(Defaults.__default.Search(ds, patterns, shapes));
      const unranked = found.filter((_, n) => ranks[n].gt(found.length + 1));
      this.endless = (unranked.length ? unranked : found).map((f) => f.default!.value);
    }
  }

  /** The statement for a value (Defaults.Gen). */
  statement(s: DefaultShape<D>): DefaultStmt {
    return fromStmt(Defaults.__default.Gen(this.need, this.toShape(s)));
  }

  /** The statements for a property, also one outside a declaration (Defaults.GenField). */
  field(f: DefaultField<D, V>): DefaultFieldStmt<V> {
    const found: DefaultField<D, V>[] = [];
    return this.fromField(Defaults.__default.GenField(this.need, this.toField(f, found)), found);
  }

  /** The ApplyDefaults method of a declaration (Defaults.GenMethod). */
  method(b: DefaultBody<D, V>): DefaultMethod<V> {
    const found: DefaultField<D, V>[] = [];
    const m = Defaults.__default.GenMethod(this.need, this.toBody(b, found));
    if (m.is_MAlias) return { kind: "alias", body: fromStmt(m.dtor_body) };
    if (m.is_MUnion) return { kind: "union", bodies: list(m.dtor_bodies).map(fromStmt) };
    return { kind: "object", fields: list(m.dtor_fields).map((f) => this.fromField(f, found)), extra: fromStmt(m.dtor_extra) };
  }

  private toShape(s: DefaultShape<D>): any {
    const S = DefaultsSpec.Shape;
    switch (s.kind) {
      case "plain":
        return S.create_Plain();
      case "named": {
        const i = this.index.get(s.decl);
        if (i === undefined) throw new Error("internal error: defaults of a declaration that is not planned");
        return S.create_Named(nat(i));
      }
      case "items":
        return S.create_Items(this.toShape(s.of));
      case "entries":
        return S.create_Entries(this.toShape(s.of));
      case "orNull":
        return S.create_OrNull(this.toShape(s.of));
    }
  }

  /** found numbers the defaults of one conversion, in order. */
  private toField(f: DefaultField<D, V>, found: DefaultField<D, V>[]): any {
    return DefaultsSpec.Field.create_Field(f.optional, option(f.default && nat(found.push(f) - 1)), this.toShape(f.shape));
  }

  private toBody(b: DefaultBody<D, V>, found: DefaultField<D, V>[]): any {
    const B = DefaultsSpec.Body;
    if (b.kind === "alias") return B.create_Alias(this.toShape(b.shape));
    if (b.kind === "union") return B.create_Union(seq(b.variants.map((v) => this.toShape(v))));
    return B.create_Object(seq(b.fields.map((f) => this.toField(f, found))), option(b.additional && this.toShape(b.additional)));
  }

  private fromField(s: any, found: DefaultField<D, V>[]): DefaultFieldStmt<V> {
    const value = s.dtor_default.is_Some ? found[s.dtor_default.dtor_value.toNumber()].default!.value : undefined;
    return { ...(value === undefined ? {} : { default: value }), guarded: s.dtor_guarded, body: fromStmt(s.dtor_body) };
  }
}
