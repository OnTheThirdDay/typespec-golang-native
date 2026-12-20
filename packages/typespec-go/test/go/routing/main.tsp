import "@typespec/http";
using TypeSpec.Http;

@service
namespace Routing;

// Three routes that overlap pairwise; literal segments win from left to right.
@route("/chain/a/b/{x}") op chainFirst(@path x: string): void;
@route("/chain/{y}/b/c") op chainC(@path y: string): void;
@route("/chain/{y}/b/d") op chainD(@path y: string): void;

// A partly literal segment against a variable one.
@route("/mixed/{id}") op mixedId(@path id: string): void;
@route("/mixed/{name}.json") op mixedJson(@path name: string): void;

// A narrower template that does not match every path below its literal prefix.
@route("/nested/{+rest}") op nestedRest(@path rest: string): void;
@route("/nested/a/{x}.json") op nestedJson(@path x: string): void;

// A HEAD route wider than a GET route: net/http.ServeMux rejects the two patterns as written.
@route("/head/{x}") @head op headAny(@path x: string): void;
@route("/head/b") @get op headGet(): void;

// A HEAD route that does not accept every path of its pattern: GET answers the others.
@route("/partial/{x}.json") @head op partialHead(@path x: string): void;
@route("/partial/{+rest}") @get op partialGet(@path rest: string): void;

// The same path with and without a literal query parameter, the general one first.
@route("/query") op queryAny(): void;
@route("/query?kind=x") op queryX(): void;
