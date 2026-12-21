// Glue between the emitter and the verified segments of URI templates (verified/Templates.dfy,
// compiled into dafny.generated.ts).
//
// Trusted: a plain conversion, so that it can be checked by reading.
import BigNumber from "bignumber.js";
import dafny from "./dafny.generated.js";
import type { TemplateSegment } from "./routes.js";
import { type PathElem, toElems } from "./uris.js";

const { _dafny, Templates } = dafny;

const text = (s: any): string => s.toVerbatimString(false);

/**
 * The segments of the path of a template after its leading slash (Templates.TemplateOf), each
 * literal one with its escaped text for printing. prefixed: the variables (counted from 0) with a
 * prefix modifier. Undefined: the path does not start with a slash, or a literal segment has an
 * invalid escape.
 */
export function templateOf(es: PathElem[], prefixed: number[]): { segment: TemplateSegment; escaped?: string }[] | undefined {
  const elems = toElems(es);
  if (!Templates.__default.NoEmptyLit(elems)) throw new Error("internal error: a URI template with empty literal text");
  const t = Templates.__default.TemplateOf(elems, _dafny.Set.fromElements(...prefixed.map((j) => new BigNumber(j))));
  if (t.is_None) return undefined;
  const texts = [...Templates.__default.SegmentTexts(elems).Elements];
  return [...t.dtor_value.Elements].map((s: any, i: number) => {
    if (s.is_TLit) return { segment: { kind: "literal", text: text(s.dtor_s) }, escaped: text(texts[i].dtor_value) };
    if (s.is_TVar) return { segment: { kind: "variable" } };
    if (s.is_TRest) return { segment: { kind: "rest" } };
    return { segment: { kind: "mixed", literals: s.dtor_literals.toNumber(), spans: s.dtor_spans } };
  });
}
