import type { DecoratorContext, Model, Program, Union, UnionVariant } from "@typespec/compiler";
import { StateKeys } from "./lib.js";

/** @TypeSpecGo.label: the diagnostic label (template) of a union variant, a model or a union. */
export function $label(context: DecoratorContext, target: UnionVariant | Model | Union, template: string): void {
  context.program.stateMap(StateKeys.label).set(target, { template, site: context.decoratorTarget });
}

/** @TypeSpecGo.objectName: the name of a model in diagnostics. */
export function $objectName(context: DecoratorContext, target: Model, name: string): void {
  context.program.stateMap(StateKeys.objectName).set(target, name);
}

export interface LabelDeclaration {
  template: string;
  site: unknown;
}

export function getLabel(program: Program, target: UnionVariant | Model | Union): LabelDeclaration | undefined {
  return program.stateMap(StateKeys.label).get(target) as LabelDeclaration | undefined;
}

export function getObjectName(program: Program, target: Model): string | undefined {
  return program.stateMap(StateKeys.objectName).get(target) as string | undefined;
}
