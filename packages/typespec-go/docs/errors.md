# Errors and application checks

## Error details

Every error that generated code returns can be read as data. `tsgo.Details(err, max)` returns
up to `max` `tsgo.ErrorDetail` records with:

* `Kind`: `decode`, `validation`, `parameter`, `content-type`, `unauthenticated`,
  `body-too-large`, `not-acceptable` or `traversal-limit`;
* `Location` and `Parameter`, also for validation errors of parameters and bodies;
* `Path`: the JSON Pointer of the problem;
* `Constraint` and `Limit`: the constraint and its parameter (the declared pattern, the bound,
  the length, the allowed values);
* `Value`: the offending value, at most 256 bytes;
* `Variant`: the innermost identified union variant; `Unions`: every identified union with its
  path, outermost first; `Variants`: the candidates when no variant was identified.

Decoding failures carry a `*tsgo.DecodeProblem` (find it with `errors.As`). Its `Kind` is one
of:

| Kind | Extra fields |
|---|---|
| `syntax`, `required`, `unknown-property`, `duplicate-property`, `never`, `union`, `precision`, `unicode` | |
| `type` | `Expected` (the JSON type), `Got` |
| `enum`, `literal`, `discriminator` | `Allowed` |
| `range` | `Expected` (the Go type), `Minimum`, `Maximum` |
| `format` | `Expected`: `date-time`, `duration`, `base64`, `int32`, … (also for parameters) |
| `items` | tuple length |

In `ErrorDetail`, the kind is the `Constraint`, and these fields fill `Expected`, `Got`,
`Allowed`, `Minimum` and `Maximum`. Use the fields, not the message text, to classify errors.

Closed enum errors carry values of the enum's underlying type (`Limit` is, for example,
`[]uint64` or `[]string`), so that undeclared and wide integer values stay exact. Numeric
discriminator values in `ErrorDetail.Allowed` are `json.Number`.

## Collected errors

Decoding keeps every independent failure in an object, array, record or tuple, up to
`tsgo.MaxCollectedErrors` per value. The first failure is still the error's message and what
`errors.As` finds, so code written for a single error works unchanged. An identified union
variant reports all of its failures, each with its path and the variant.

The server reports the first failure by default. With `ServerOptions.CollectErrors`, it decodes
every parameter and the body, validates what decoded, and passes all of it to
`RequestErrorHandler`. `ServerOptions.ErrorDetails` adds `details` to the default problem
response, and `ServerOptions.MaxErrors` limits them.

* After the operation is chosen, a malformed query string skips the query parameters, and an
  unsupported request media type skips the body. Everything else is still decoded and
  validated. The status is that of the first failure, and the handler is not called.
* Failures while choosing the operation are reported alone, and the request ends at once: a
  malformed query on a route whose operations differ by literal query values, or a
  `Content-Type` that no `@sharedRoute` operation accepts (415).
* A malformed query found while decoding parameters is a `*tsgo.DecodeProblem` of kind
  `format`.
* Metadata from custom hooks must be JSON-encodable to appear in a problem document.
  `tsgo.Details` returns the original metadata.

## Validating what decoded

When decoding fails, the decoder keeps what did decode (properties, items, entries, the
identified union variant) and records which positions failed. With `CollectErrors`, the server
validates the parts that decoded:

* a constraint violated next to a failure is reported;
* a value that did not decode (left at its zero value, a missing property, a union without an
  identified variant) is not checked;
* a collection that reached `MaxCollectedErrors` counts as failed as a whole;
* when request failures are joined, each branch must identify a retained body with
  `DecodedBodyError` for its surviving fields to be validated; a transport failure on any
  branch skips that part of the request.

Outside the server:

* `tsgo.Partial[T](err)` returns the partially decoded value of a generated type `T` (the
  `json.Unmarshal` target itself is not changed);
* `tsgo.FailedPaths(err)` returns the positions that failed;
* `tsgo.ValidateDecoded(err, partial.ValidateWith)` adds the violations of the parts that
  decoded.

Every generated type has `ValidateWith(v *tsgo.Validator)`, which records its violations at
`v`'s position.

## Application checks

With `validation-hooks: true`, you can add checks to a generated type by declaring a method in
the generated package:

```go
func (m Widget) ValidateExtension(v *tsgo.Validator) { ... }
```

Models, named arrays, unions and custom scalars support it. It runs after decoding and the
generated checks, at every depth, on values that decoded completely (with `CollectErrors`, also
next to failed siblings). It does not run on partially decoded values, and not while a union
variant is being chosen: variants are chosen by the declared constraints only, then checked
once.

A hook can only add errors:

* `v.Add(constraint, format, …)`;
* `v.AddLimit(constraint, limit, value, format, …)`;
* `v.AddError(constraint, err)`, where `errors.As` finds `err`;
* `v.AddErrorValue(constraint, value, err)`, which also reports the offending value.

To change input before decoding, use HTTP middleware.

## Wrapped and joined errors

`Details`, `FailedPaths`, `Validator.Merge` and both request problem handlers follow `Unwrap`
children in order.

* A custom error whose `Unwrap() error` is non-nil, or whose `Unwrap() []error` is non-empty,
  contributes its children. To publish validation entries together with technical causes,
  return `ValidationErrors` and set each entry's `Err` to its cause.
* An error without `Unwrap` can offer one representation through `As(any) bool`. A
  `*RequestError` supplies request metadata, and its cause, if any, is examined next. Otherwise
  the first match wins, in this order: a non-empty list of validation entries, one validation
  entry, a `*DecodeProblem` (values and pointers both work). An error with none of these counts
  as one plain failure.
* An adapter that forwards `errors.As` into a private join exposes only the first matching
  child. To expose every branch, expose the join through `Unwrap`, or publish all its failures
  in one representation.
* The same error used on several branches is reported once per occurrence.
* Validation entries, decoding problems and union failures are leaves. Their causes are still
  reachable with Go's error functions.
* `WithPath` and enclosing decoding errors prefix the JSON Pointer of everything below them. The
  nearest request with an explicit location supplies the location and parameter name.
* `Validator.Merge` keeps each validation entry's constraint, message, value, limit and cause at
  its prefixed path. Other failures become `invalid` entries. The `errors` list of the HTTP
  problem document also keeps validation messages, and its `detail` is the full message of the
  error.

**Messages.** A single problem keeps the text of the application's wrappers. For example,
wrapping `WithPath("sku", RequiredError("missing"))` in `fmt.Errorf("read: %w", err)` gives the
message `read: /sku: missing` with the path `/sku`. A join with one child can include the child's
path or `validation failed` prefix in its message. A wrapper around several branches keeps its
text on the group, and each branch has its own message.

## HTTP status and authentication

Generated authentication code and both problem handlers take the status from the first non-nil
`*tsgo.RequestError` in `errors.As` order. A wrapper can publish a status through `As` before its
children are searched, and a request error inside a validation check's cause counts too. For
example, an authenticator can return 413 that unwraps to two invalid credential fields, and both
fields keep their own paths, constraints and messages.

An authentication failure without a status is 401; other request errors without a status are 400.
Without `CollectErrors`, the authenticator classifies the first failure of a collection; with it,
the whole collection.

## Limits

`max` limits how many details are returned. Independently, one walk of an error examines at most
`MaxErrorTreeWork` (16,384) nodes and entries and queries at most `MaxErrorTreeViews` (100)
`As`-only adapters. Validation entries, recorded positions and the check of whether a request
kept its body share the work budget. Diagnostics use the budgets first; the status lookup uses
what remains, and if it cannot finish, the status comes from what diagnostics already found, or
the default.

When the budget runs out:

* the details found so far are kept, in order, followed by a `traversal-limit` record for the
  rest, which carries `ErrErrorTreeLimit`;
* `FailedPaths` returns the root, so validation of what decoded skips the whole value or request
  part;
* `Validator.Merge` records the limit at its current prefix;
* both HTTP handlers add the marker to `errors` and use its message as the summary; the detailed
  handler also adds it to `details` if `max` allows;
* a call that already returned `max` details stops there;
* if a collection is too large to copy, `WithPath` keeps the original error and partial value
  under one prefixed `DecodeError`;
* without `CollectErrors`, the limit is reported if the first failure cannot be reached.

These limits cover the runtime's own work. Your `Error`, `Unwrap` and `As` methods must limit
their own work and return the same causes on every call. An inconclusive check of the request
body size excludes the body from validation of what decoded.
