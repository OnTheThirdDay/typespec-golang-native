// Glue between the emitter and the verified route planner (verified/RouteSpec.dfy and
// verified/Routes.dfy, compiled into dafny.generated.ts).
//
// Trusted: it converts operations into the Dafny datatypes and the plan back into plain values.
// Keep it a plain field-by-field conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";

const { _dafny, RouteSpec, Routes } = dafny;

/** A segment of an operation's URI template (RouteSpec.TSeg). */
export type TemplateSegment =
  | { kind: "literal"; text: string }
  | { kind: "variable" }
  | { kind: "rest" }
  | { kind: "mixed"; literals: number; spans: boolean };

/** RouteSpec.Op. */
export interface RouteOp {
  verb: string;
  template: TemplateSegment[];
  conditions: number;
}

/** A segment of a ServeMux pattern (RouteSpec.Seg). */
export type PatternSegment = { kind: "literal"; text: string } | { kind: "variable" } | { kind: "rest" };

/** A pattern to register and the operations (indexes) its handler tries, in order. */
export interface PlannedRoute {
  verb: string;
  pattern: PatternSegment[];
  ops: number[];
  /** The only operation accepts every request the pattern matches: no dispatcher is needed. */
  direct: boolean;
}

const str = (s: string): any => _dafny.Seq.UnicodeFromString(s);
const text = (s: any): string => s.toVerbatimString(false);

function verb(v: string): any {
  if (v === "GET") return RouteSpec.Verb.create_Get();
  if (v === "HEAD") return RouteSpec.Verb.create_Head();
  return RouteSpec.Verb.create_Other(str(v));
}

const verbText = (v: any): string => (v.is_Get ? "GET" : v.is_Head ? "HEAD" : text(v.dtor_name));

function templateSegment(s: TemplateSegment): any {
  switch (s.kind) {
    case "literal":
      return RouteSpec.TSeg.create_TLit(str(s.text));
    case "variable":
      return RouteSpec.TSeg.create_TVar();
    case "rest":
      return RouteSpec.TSeg.create_TRest();
    case "mixed":
      return RouteSpec.TSeg.create_TMixed(new BigNumber(s.literals), s.spans);
  }
}

function patternSegment(s: any): PatternSegment {
  if (s.is_Lit) return { kind: "literal", text: text(s.dtor_s) };
  if (s.is_Wild) return { kind: "variable" };
  if (s.is_Rest) return { kind: "rest" };
  throw new Error(`internal error: unknown pattern segment ${s}`);
}

const template = (t: TemplateSegment[]): any => _dafny.Seq.of(...t.map(templateSegment));

/** The ServeMux pattern of one template (RouteSpec.PatternOf). */
export function patternOf(t: TemplateSegment[]): PatternSegment[] {
  return [...RouteSpec.__default.PatternOf(template(t)).Elements].map(patternSegment);
}

/**
 * The patterns to register for the operations (Routes.Plan), or undefined when no plan was
 * found.
 */
export function planRoutes(ops: RouteOp[]): PlannedRoute[] | undefined {
  const dops = _dafny.Seq.of(...ops.map((o) => RouteSpec.Op.create_Op(verb(o.verb), template(o.template), new BigNumber(o.conditions))));
  const r = Routes.__default.Plan(dops);
  if (r.is_None) return undefined;
  return [...r.dtor_value.Elements].map((route: any) => ({
    verb: verbText(route.dtor_verb),
    pattern: [...route.dtor_pattern.Elements].map(patternSegment),
    ops: [...route.dtor_ops.Elements].map((i: any) => i.toNumber()),
    direct: Routes.__default.Direct(dops, route),
  }));
}
