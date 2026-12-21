// Glue between the emitter and the verified steps of HTTP handlers (verified/HandlerSpec.dfy and
// verified/Handler.dfy, compiled into dafny.generated.ts).
//
// Trusted: it converts plain values into the Dafny datatypes and back. Keep it a plain
// field-by-field conversion, so that it can be checked by reading.
import dafny from "./dafny.generated.js";

const { _dafny, HandlerSpec, Handler } = dafny;

/** Where a parameter is read from (HandlerSpec.Param). */
export type HandlerParam = "simple" | "expansion" | "query" | "contentType";

/** HandlerSpec.Op. */
export interface HandlerOp {
  params: HandlerParam[];
  body: "none" | "whole" | "stream";
  streamsResponse: boolean;
}

const STEPS = [
  "Authenticate", "LimitBody", "MatchPath", "ParseQuery", "Negotiate", "DecodeBody", "OpenStream", "ApplyDefaults", "Report",
  "Validate", "Call", "FinishStream", "CheckError", "CheckResponse", "ValidateResponse", "StreamResponse", "WriteResponse",
] as const;

/** One step of a handler (HandlerSpec.Step). */
export type HandlerStep = { kind: (typeof STEPS)[number] } | { kind: "Bind"; param: number };

const PARAMS = { simple: "create_Simple", expansion: "create_Expansion", query: "create_Query", contentType: "create_ContentType" };
const BODIES = { none: "create_NoBody", whole: "create_Whole", stream: "create_Stream" };

export function toOp(op: HandlerOp): any {
  return HandlerSpec.Op.create_Op(_dafny.Seq.of(...op.params.map((p) => HandlerSpec.Param[PARAMS[p]]())), HandlerSpec.Body[BODIES[op.body]](), op.streamsResponse);
}

/** The steps of the handler of an operation, in order (Handler.Plan). */
export function planHandler(op: HandlerOp): HandlerStep[] {
  const o = toOp(op);
  if (!Handler.__default.WellFormed(o)) throw new Error("internal error: a Content-Type parameter without a body");
  return [...Handler.__default.Plan(o).Elements].map((s: any): HandlerStep => {
    if (s.is_Bind) return { kind: "Bind", param: s.dtor_param.toNumber() };
    const kind = STEPS.find((k) => s[`is_${k}`]);
    if (!kind) throw new Error(`internal error: unknown step ${s}`);
    return { kind };
  });
}
