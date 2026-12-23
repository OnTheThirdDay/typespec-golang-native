# Strict server

```go
type StrictServerInterface interface {
	WidgetsRead(ctx context.Context, request WidgetsReadRequestObject) (WidgetsReadResponseObject, error)
	// ...
}

h := api.NewHandler(impl, api.ServerOptions{
	Authenticate:        myAuth,  // without it, operations with @useAuth answer 401
	Middlewares:         []api.StrictMiddlewareFunc{logging},
	ValidateResponses:   true,
	MaxRequestBodyBytes: 1 << 20, // default 10 MiB
})
// or api.RegisterHandlers(mux, impl, opts) on an existing *http.ServeMux
```

**Requests and responses**

* Request objects hold the decoded, defaulted and validated parameters and body. Struct tags
  such as `tsp:"query,name"` show the wire names.
* Each operation has its own response interface, implemented only by its responses
  (`WidgetsRead200JSONResponse`, `WidgetsRead404JSONResponse`, `…4XXJSONResponse` with a
  `StatusCode`, `…DefaultJSONResponse`). Returning another operation's response does not
  compile.
* Errors are RFC 9457 problem documents by default (`RequestErrorHandler`,
  `ResponseErrorHandler`). Errors returned by handlers are not shown to clients. The statuses
  400, 401, 406, 413 and 415 are used for their specific causes.
* Cancellation reaches handlers through `r.Context()`, and streams stop when the client
  disconnects.
* `@server` URLs are deployment configuration: mount the handler under the server's path
  (`http.StripPrefix`).

**Routing**

* Routes use Go 1.22 `ServeMux` patterns.
* Routes that `ServeMux` cannot express use a compiled template behind a `{tail...}` pattern:
  RFC 6570 expressions inside path segments, label, matrix and path styles, optional `{/x}`,
  records and literal query text. Expressions with several variables (`{a,b}`) and prefix
  modifiers (`{s:3}`, when `@maxLength` does not exceed the prefix) are supported.
* How the variables are read is [proven correct](../verified/README.md): the path a client builds
  from the template binds each variable to its value. A template in which different values give
  the same path (`{x}{y}`, `{x}-{y}`, `{.x}{.y}`) is a compile error: separate the variables with a
  character their values cannot contain, such as `/`. A label (`{.x*}`) or reserved (`{+x}`) list
  whose items may contain its separator gets the warning `ambiguous-expansion`, because RFC 6570
  does not escape it.
* When several operations match a path, the first difference between their templates decides:
  literal text first, then an expression with literal text (`{name}.json`), then a variable, then
  the rest of the path. The order of declaration does not matter. This also holds for routes that
  `ServeMux` rejects side by side (`/runners/deprecations/{version}` and `/runners/{id}/labels`).
* The patterns and the choice of the operation are [proven correct](../verified/README.md): the
  server registers without a panic, and the preferred operation answers. A path with a segment
  `%2F` gets 404, because `ServeMux` reads that segment as a trailing slash.
* `@sharedRoute` operations are chosen by `Accept` (the most specific matching media range,
  then q-value) and `Content-Type`; 406 or 415 when none matches.
* A malformed query string is a 400.

**Parameters**

* A model in a path parameter binds from RFC 6570 key/value pairs: `/items/{filter}` accepts
  `/items/n,2,label,a%2Cb`. Binding checks required fields, encoded property names and closed
  models. Exploded matrix keys with an empty value are written `;label`.
* An exploded query model or record reads its own names: a model the names it declares, a record
  the names no other query parameter reads. Two parameters that would read the same names are a
  compile error. A required exploded model whose names are all absent is an empty model.
* A nullable parameter (`@query after?: string | null`, common in OpenAPI imports) binds as its
  non-null type, because a query string cannot carry null.
* A union of scalars and arrays of scalars (`string | string[]`, `integer | string`) binds by the
  union rule: the first variant, in declaration order, that decodes and meets its constraints,
  else the first that decodes. `?tags=a` is the string; `?tags=a&tags=b` is the array.

**Bodies**

* JSON (`*/*+json`), text, binary, `Http.File` and JSON merge patch.
* `multipart/form-data`, as a model or a tuple, in requests and responses.
* `application/x-www-form-urlencoded`, in requests and responses. Fields holding objects (a
  nested model, an array of models) are JSON text, the OpenAPI default for form fields.
* XML, following the `@typespec/xml` rules.
* `@body body: void`: no body.
* Server-sent events: `SSEStream<E>` becomes `iter.Seq[tsgo.SSE[E]]`, flushed after each event.
  Union-typed events, nested `@data` envelopes and text events of any type with a text form are
  supported.
* JSON Lines: `JsonlStream<T>` responses are `iter.Seq[T]`; requests are `iter.Seq2[T, error]`,
  decoded as they are read.

A request stream is the request body: an invalid item fails the request with 400, even if the
handler stopped reading early (the rest is read, up to the body limit). With
`ValidateResponses`, each streamed response item is validated. An invalid first item gives a
500 problem response; a later one closes the connection, because the status was already sent.
