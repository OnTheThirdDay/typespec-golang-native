// Structured diagnostics (option diagnostics): typed paths, readable messages, original source
// values and positions, union labels, object names, ordering and application problems.
import "@typespec/http";
import "@onthethirdday/typespec-go";
using Http;
using TypeSpecGo;

@service
namespace Diag;

// The acceptance example. TypeSpec 1.18 accepts @discriminator only on models; a union
// discriminated by "kind" is declared with @discriminated.
model Order {
  items: Item[];
  priority?: int32 | null;
}

@discriminated(#{ envelope: "none", discriminatorPropertyName: "kind" })
union Item {
  book: Book,
  gift: Gift,
}

model Book {
  kind: "book";
  @minValue(1) @maxValue(100) quantity: int32;
  format?: "paper" | "ebook";
}

model Gift {
  kind: "gift";
  @maxLength(140) message: string;
}

@route("/orders") @post op createOrder(@body body: Order): void;

// Paths: wire names, records, tuples, nested objects, missing, null, empty and zero values.
model Profile {
  @encodedName("application/json", "display_name") displayName: string;
  labels?: Record<int32>;
  pair?: [string, int32];
  @minItems(1) tags?: string[];
  nickname?: string | null;
  @minValue(1) count?: int32;
  @minLength(1) note?: string;
  address?: Address;
}

model Address {
  street: string;
  @minLength(2) city: string;
  zip: string;
}

@route("/profiles") @post op createProfile(@body body: Profile): void;
@route("/batch") @post op batch(@body body: Profile[]): void;

// Variants identified by a combination of constants, labelled by a template.
@label("{type} {version}")
union Doc {
  v1: DocV1,
  v2: DocV2,
}

model DocV1 {
  type: "doc";
  version: 1;
  title: string;
}

model DocV2 {
  type: "doc";
  version: 2;
  @minLength(3) title: string;
  pages: int32;
}

// Nested and recursive discriminated unions.
@discriminated(#{ envelope: "none", discriminatorPropertyName: "kind" })
union Shape {
  circle: Circle,
  group: Group,
}

model Circle {
  kind: "circle";
  @minValue(0) radius: float64;
}

model Group {
  kind: "group";
  members: Shape[];
}

// An explicit variant label and an object name.
@discriminated(#{ envelope: "none", discriminatorPropertyName: "kind" })
union Pet {
  @label("kitty") cat: Cat,
  dog: Dog,
}

model Cat {
  kind: "cat";
  lives: int32;
}

@objectName("pet dog")
model Dog {
  kind: "dog";
  name: string;
}

model Library {
  docs?: Doc[];
  shapes?: Shape[];
  pets?: Pet[];
  owner?: Owner;
}

@objectName("owner record")
model Owner {
  name: string;
}

@route("/library") @post op library(@body body: Library): void;

// Parameters.
@route("/search") @get op search(@query @minValue(1) limit: int32, @header("x-tag") tag?: "a" | "b"): void;

// Visibility: the request representation of Widget has no read-only id.
model Widget {
  @visibility(Lifecycle.Read) id: string;
  name: string;
}

model Shelf {
  widget: Widget;
}

@route("/shelves") @post op putShelf(@body shelf: Shelf): void;
