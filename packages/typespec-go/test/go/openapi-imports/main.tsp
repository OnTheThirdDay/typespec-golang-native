// Constructs that TypeSpec descriptions imported from OpenAPI use (the real-world contracts of
// test/real-world): @oneOf, void bodies, Unix timestamps as integer, object-valued form fields,
// nullable and union-typed parameters, overlapping routes and nested collections.
import "@typespec/http";
import "@typespec/openapi3";
using Http;
using OpenAPI;

@service
namespace Imports;

model Cat { name: string; lives: int32; }
model Dog { name: string; barks?: boolean; }

/** holds a cat or a dog; a value that both accept is rejected. */
@oneOf
union Pet { cat: Cat, dog: Dog }

/** holds a cat or a dog (anyOf): the first that decodes and validates is selected. */
union AnyPet { cat: Cat, dog: Dog }

model Sized { @maxLength(3) code: string; }
model Long { code: string; }

model Holder {
  pet?: Pet;
  anyPet?: AnyPet;
  /** On a property, @oneOf applies to its inline union. */
  @oneOf inline?: Sized | Long;
  /** Exclusive by JSON type: @oneOf never rejects these. */
  @oneOf kind?: string | int32 | null;
  @encode(DateTimeKnownEncoding.unixTimestamp, integer) createdAt?: utcDateTime;
  @encode(DurationKnownEncoding.seconds, integer) ttl?: duration;
  /** Nested collections with validation and defaults. */
  grid?: Sized[][];
  nested?: Record<Record<Defaulted>>;
  rows?: Defaulted[][];
}

model Defaulted { level?: int32 = 3; }

@error
model Problem {
  @body body: void;
}

model Category { id: int64; name: string; }
model Tag { id: int64; @maxLength(5) name: string; }
model PetForm {
  name: string;
  category?: Category;
  tags?: Tag[];
  photoUrls: string[];
}

@route("/holders") @post op echo(@body body: Holder): Holder | Problem;
@route("/void") @post op voidBody(@body body: void): { @statusCode _: 204; } | Problem;
@route("/pets/form") @post op form(@header contentType: "application/x-www-form-urlencoded", @body body: PetForm): PetForm;

@route("/search") @get op search(
  @query after?: string | null,
  @query fields?: string | string[],
  @query(#{ explode: true }) tags?: string | string[],
  @header("x-mode") mode?: int32 | string,
): { @body body: string; };

@route("/workflows/{id}") @get op workflow(@path id: int64 | string): { @body body: string; };

@route("/runners/deprecations/{version}") @get op deprecation(@path version: string): { @body body: string; };
@route("/runners/{id}/labels") @get op labels(@path id: int64): { @body body: string; };
