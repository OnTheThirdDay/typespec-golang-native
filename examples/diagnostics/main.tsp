import "@typespec/http";
import "@onthethirdday/typespec-go";

using Http;
using TypeSpecGo;

/** Orders whose validation errors are written for the people who send them. */
@service(#{ title: "Orders" })
namespace Orders;

model Order {
  /** What is ordered. */
  @minItems(1) items: Item[];

  /** Higher is sooner. */
  priority?: int32 | null;
}

/**
 * An ordered item. Books of both versions are accepted and told apart by their `type` and
 * `version` constants; diagnostics label them "book v1" and "book v2".
 */
@label("{type} v{version}")
union Item {
  bookV1: BookV1,
  bookV2: BookV2,
  @label("gift") gift: Gift,
}

model BookV1 {
  type: "book";
  version: 1;
  isbn: string;
  @minValue(1) @maxValue(100) quantity: int32;
}

model BookV2 {
  type: "book";
  version: 2;
  isbn: string;
  @minValue(1) @maxValue(100) quantity: int32;
  format?: "paper" | "ebook";
}

model Gift {
  type: "gift";
  @maxLength(140) message: string;
}

@route("/orders")
@post
op createOrder(@body order: Order): {
  @statusCode statusCode: 201;
  @body order: Order;
};
