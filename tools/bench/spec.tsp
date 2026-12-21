import "@typespec/http";
using Http;
@service namespace Bench;

model Item {
  @minLength(1) @maxLength(32) sku: string;
  @minValue(1) @maxValue(1000) count: int32;
}
model Address {
  @maxLength(64) street: string;
  @maxLength(32) city: string;
  zip?: string;
}
model Order {
  @minLength(1) @maxLength(40) id: string;
  @minValue(1) @maxValue(1000) quantity: int32;
  price: float64;
  @maxItems(200) items?: Item[];
  address: Address;
  note?: string;
  priority?: int32 = 3;
}

@route("/stores/{store}/orders") @post
op create(@path store: string, @query @maxValue(100) limit?: int32 = 10, @header trace?: string, @body order: Order): Order;

@route("/stores/{store}/orders/{id}") @get
op read(@path store: string, @path id: int32, @query verbose?: boolean = false): Order;

model Node {
  @minLength(1) @maxLength(16) name: string;
  @maxItems(8) children?: Node[];
}

@route("/tree") @post
op tree(@body root: Node): Node;
