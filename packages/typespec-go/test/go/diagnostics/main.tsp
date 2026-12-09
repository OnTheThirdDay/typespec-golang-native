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
