// Glue between the emitter and the verified generator of ValidateWith methods
// (verified/ValidateSpec.dfy and verified/Validate.dfy, compiled into dafny.generated.ts).
//
// Trusted: it converts shapes and declarations into the Dafny datatypes and the generated
// statements back into plain values. Keep it a plain field-by-field conversion, so that it can be
// checked by reading.
import BigNumber from "bignumber.js";
import { type CheckedType, type DeclaredConstraints, goType, toDafny } from "./constraints.js";
import dafny from "./dafny.generated.js";

const { _dafny, Spec, ValidateSpec, Validate } = dafny;

/** The constraints of a site (ValidateSpec.Site.Constraints); absent for other checks (Open). */
export interface SiteConstraints {
  type: CheckedType;
  declared: DeclaredConstraints;
}

/**
 * What there is to validate in the values of a type (ValidateSpec.Shape). S is the emitter's
 * description of a check, D its declarations.
 */
export type Shape<S, D> =
  | { kind: "unchecked" }
  | { kind: "checked"; site: S; rest: Shape<S, D> }
  | { kind: "named"; decl: D }
  | { kind: "items"; elem: Shape<S, D> }
  | { kind: "entries"; elem: Shape<S, D> }
  | { kind: "orNull"; inner: Shape<S, D> };

/** A property name or an array index (ValidateSpec.Step). */
export type Step = string | number;

/** ValidateSpec.Member. */
export interface Member<S, D> {
  step: Step;
  optional: boolean;
  shape: Shape<S, D>;
}

/** ValidateSpec.Decl: a body, and the checks that run last. */
export interface DeclShape<S, D> {
  body:
    | { kind: "alias"; shape: Shape<S, D> }
    | { kind: "object"; members: Member<S, D>[]; reserved: string[]; additional?: Shape<S, D> }
    | { kind: "union"; variants: { shape: Shape<S, D>; sites: S[] }[]; inner: Step[] };
  after: S[];
}

/** A generated statement (ValidateSpec.Stmt). */
export type Stmt<S> =
  | { kind: "check"; site: S }
  | { kind: "call" }
  | { kind: "items" | "entries" | "ifSet"; body: Stmt<S>[] };

/** ValidateSpec.FieldStmt: the statements of member i, inside a nil check when guarded. */
export interface FieldStmts<S> {
  i: number;
  step: Step;
  guarded: boolean;
  body: Stmt<S>[];
}

/** The body of a ValidateWith method (ValidateSpec.Method). */
export type Method<S> =
  | { kind: "alias"; body: Stmt<S>[]; after: S[] }
  | { kind: "object"; fields: FieldStmts<S>[]; reserved: string[]; extra?: Stmt<S>[]; after: S[] }
  | { kind: "union"; bodies: Stmt<S>[][]; sites: S[][]; inner: Step[]; after: S[] };

const str = (s: string): any => _dafny.Seq.UnicodeFromString(s);
const text = (s: any): string => s.toVerbatimString(false);
const seq = (xs: any[]): any => _dafny.Seq.of(...xs);
const list = (s: any): any[] => [...s.Elements];
const option = (x: any): any => (x === undefined ? Spec.Option.create_None() : Spec.Option.create_Some(x));

const toStep = (s: Step): any => (typeof s === "string" ? ValidateSpec.Step.create_Key(str(s)) : ValidateSpec.Step.create_Index(new BigNumber(s)));
const fromStep = (s: any): Step => (s.is_Key ? text(s.dtor_name) : s.dtor_i.toNumber());

/** The validation of a set of declarations: decides which of their methods have statements. */
export class ValidationPlan<S, D> {
  private readonly index = new Map<D, number>();
  private readonly marks: any;

  constructor(decls: D[], describe: (d: D) => DeclShape<S, D>, private readonly constraintsOf: (s: S) => SiteConstraints | undefined) {
    decls.forEach((d, i) => this.index.set(d, i));
    const sites = this.sites();
    const ds = decls.map((d) => this.toDecl(describe(d), sites));
    this.marks = Validate.__default.Needed(sites.all(), seq(ds)).dtor_decls;
  }

  /** The statements that validate a value of a shape (Validate.Gen). */
  statements(shape: Shape<S, D>): Stmt<S>[] {
    const sites = this.sites();
    const s = this.toShape(shape, sites);
    return this.fromStmts(Validate.__default.Gen(this.need(sites), s), sites);
  }

  /** The statements that validate members outside a declaration (Validate.GenFields). */
  fields(members: Member<S, D>[]): FieldStmts<S>[] {
    const sites = this.sites();
    const ms = seq(members.map((m) => this.toMember(m, sites)));
    return this.fromFields(Validate.__default.GenFields(this.need(sites), ms, new BigNumber(0)), sites);
  }

  /** The ValidateWith method of a declaration (Validate.GenMethod). */
  method(d: DeclShape<S, D>): Method<S> {
    const sites = this.sites();
    const decl = this.toDecl(d, sites);
    const m = Validate.__default.GenMethod(this.need(sites), decl);
    const after = sites.from(m.dtor_after);
    if (m.is_MAlias) return { kind: "alias", body: this.fromStmts(m.dtor_body, sites), after };
    if (m.is_MObject) {
      const extra = m.dtor_extra.is_None ? undefined : this.fromStmts(m.dtor_extra.dtor_value, sites);
      return { kind: "object", fields: this.fromFields(m.dtor_fields, sites), reserved: list(m.dtor_reserved).map(text), extra, after };
    }
    return {
      kind: "union",
      bodies: list(m.dtor_bodies).map((b) => this.fromStmts(b, sites)),
      sites: list(m.dtor_sites).map((s) => sites.from(s)),
      inner: list(m.dtor_inner).map(fromStep),
      after,
    };
  }

  private need(sites: Sites<S>): any {
    return Validate.Need.create_Need(Validate.__default.Live(sites.all()), this.marks);
  }

  private sites(): Sites<S> {
    return new Sites(this.constraintsOf);
  }

  private toShape(s: Shape<S, D>, sites: Sites<S>): any {
    switch (s.kind) {
      case "unchecked":
        return ValidateSpec.Shape.create_Unchecked();
      case "checked":
        return ValidateSpec.Shape.create_Checked(sites.add(s.site), this.toShape(s.rest, sites));
      case "named": {
        const i = this.index.get(s.decl);
        if (i === undefined) throw new Error("internal error: validation of a declaration that is not planned");
        return ValidateSpec.Shape.create_Named(new BigNumber(i));
      }
      case "items":
        return ValidateSpec.Shape.create_Items(this.toShape(s.elem, sites));
      case "entries":
        return ValidateSpec.Shape.create_Entries(this.toShape(s.elem, sites));
      case "orNull":
        return ValidateSpec.Shape.create_OrNull(this.toShape(s.inner, sites));
    }
  }

  private toMember(m: Member<S, D>, sites: Sites<S>): any {
    return ValidateSpec.Member.create_Member(toStep(m.step), m.optional, this.toShape(m.shape, sites));
  }

  private toDecl(d: DeclShape<S, D>, sites: Sites<S>): any {
    const b = d.body;
    let body: any;
    if (b.kind === "alias") body = ValidateSpec.Body.create_Alias(this.toShape(b.shape, sites));
    else if (b.kind === "object") {
      const members = seq(b.members.map((m) => this.toMember(m, sites)));
      body = ValidateSpec.Body.create_Object(members, seq(b.reserved.map(str)), option(b.additional && this.toShape(b.additional, sites)));
    } else {
      const variants = b.variants.map((v) => ValidateSpec.Variant.create_Variant(this.toShape(v.shape, sites), seq(v.sites.map((s) => sites.add(s)))));
      body = ValidateSpec.Body.create_Union(seq(variants), seq(b.inner.map(toStep)));
    }
    return ValidateSpec.Decl.create_Decl(body, seq(d.after.map((s) => sites.add(s))));
  }

  private fromStmts(b: any, sites: Sites<S>): Stmt<S>[] {
    return list(b).map((s): Stmt<S> => {
      if (s.is_Check) return { kind: "check", site: sites.get(s.dtor_site) };
      if (s.is_Call) return { kind: "call" };
      const body = this.fromStmts(s.dtor_body, sites);
      if (s.is_ForItems) return { kind: "items", body };
      if (s.is_ForEntries) return { kind: "entries", body };
      if (s.is_IfSet) return { kind: "ifSet", body };
      throw new Error(`internal error: unknown statement ${s}`);
    });
  }

  private fromFields(fs: any, sites: Sites<S>): FieldStmts<S>[] {
    return list(fs).map((f) => ({ i: f.dtor_i.toNumber(), step: fromStep(f.dtor_step), guarded: f.dtor_guarded, body: this.fromStmts(f.dtor_body, sites) }));
  }
}

/** Numbers the sites of one conversion (a site number is only a label in the proofs). */
class Sites<S> {
  private readonly list: S[] = [];
  constructor(private readonly constraintsOf: (s: S) => SiteConstraints | undefined) {}

  add(s: S): any {
    return new BigNumber(this.list.push(s) - 1);
  }
  get(n: any): S {
    return this.list[n.toNumber()];
  }
  from(ns: any): S[] {
    return list(ns).map((n) => this.get(n));
  }
  /** Every site, as ValidateSpec.Site. */
  all(): any {
    return seq(
      this.list.map((s) => {
        const c = this.constraintsOf(s);
        return c ? ValidateSpec.Site.create_Constraints(goType(c.type), toDafny(c.declared)) : ValidateSpec.Site.create_Open();
      }),
    );
  }
}
