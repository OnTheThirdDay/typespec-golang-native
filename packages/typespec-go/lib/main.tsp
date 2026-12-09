import "../dist/src/index.js";

using TypeSpec.Reflection;

namespace TypeSpecGo;

/**
 * Sets the label that diagnostics (tsgo.Diagnose, emitter option `diagnostics`) give a union
 * variant identified in a request. On a union variant or on a model used as a variant it is that
 * variant's label; on a union it applies to each of its variants. `{name}` is replaced by the
 * variant model's constant property `name` (a required property of a single literal type,
 * by its TypeSpec name), written as its value without quotes; `{{` and `}}` are literal braces.
 *
 * @param template The label, for example `"{type} {version}"`.
 */
extern dec label(target: UnionVariant | Model | Union, template: valueof string);

/**
 * Sets the name that diagnostics give a model in messages about undeclared properties
 * ("is not a field of <name>").
 */
extern dec objectName(target: Model, name: valueof string);
