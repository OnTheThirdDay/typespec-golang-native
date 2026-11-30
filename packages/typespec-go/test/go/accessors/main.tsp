// Options default-getters and union-accessors: default-aware getters of optional properties and
// accessors of the properties every union variant has (see accessors_test.go).
import "@typespec/http";
using Http;

@service
namespace Acc;

enum Color { Red: "red", Green: "green" }

model Inner { x?: int32 = 2; y?: string; }

/** Defaults of every kind: scalars, enums, nullable, null, collections, models, exact numbers. */
model Widget {
  size?: int32 = 1;
  label?: string = "w";
  note?: string | null = "n";
  cleared?: string | null = null;
  tags?: string[] = #["a", "b"];
  labels?: Record<string> = #{ k: "v" };
  inner?: Inner = #{ x: 5 };
  color?: Color = Color.Green;
  when?: utcDateTime = utcDateTime.fromISO("2024-01-02T03:04:05Z");
  @encode(DateTimeKnownEncoding.unixTimestamp, int64) stamp?: utcDateTime = utcDateTime.fromISO("2024-01-02T03:04:05Z");
  big?: decimal = 123456789012345678901234567890.5;
  ratio?: float32 = 0.1;
  plain?: string;
  required: int32 = 7;
}

/** The property getSize claims the Go name GetSize: the getter of size is GetSize_. */
model Clash {
  getSize?: string;
  size?: int32 = 3;
}

model Base { level?: int32 = 1; name: string; }
model Derived extends Base { extra?: string = "e"; }

model Bag { items: Inner[]; byName: Record<Inner>; first?: Inner; }

/** Visibility: Create and Read projections keep the getters of their properties. */
model Item {
  @visibility(Lifecycle.Read) id?: string = "generated";
  @visibility(Lifecycle.Create) secret?: string = "s";
  name?: string = "item";
}

// ---------------------------------------------------------------- unions

model Circle {
  kind: "circle";
  name: string;
  sides?: int32 = 0;
  color?: Color;
  area: float64;
  tag: string | null;
  opt?: string;
  note?: string | null = "circle";
}
model Square {
  kind: "square";
  name: string;
  sides?: int32 = 4;
  color?: Color;
  area: float32;
  tag: string;
  opt: string;
  note?: string | null = "square";
}
model Triangle { kind: "triangle"; name: string; sides: int32; color?: Color; note?: string | null = "triangle"; }

/** holds a Circle or a Square (undiscriminated): name, sides, color and note are read alike. */
union Shape { circle: Circle, square: Square }

/** nests Shape, which contributes the properties of its accessors. */
union Outer { shape: Shape, triangle: Triangle }

/** has a variant that is not a model, so it has no accessors. */
union Mixed { text: string, circle: Circle }

model Cat { type: "cat"; name: string; lives?: int32 = 9; }
model Dog { type: "dog"; name: string; lives?: int32 = 1; }
model Other { type: string; name: string; lives: int32; }

@discriminated(#{ envelope: "none", discriminatorPropertyName: "type" })
union Pet { cat: Cat, dog: Dog }

/** wraps the variant in an envelope; the accessors read the variant value, not the envelope. */
@discriminated
union Wrapped { cat: Cat, dog: Dog }

/** has a default variant: undeclared discriminator values decode into Other. */
@discriminated(#{ envelope: "none", discriminatorPropertyName: "type" })
union Open { cat: Cat, Other }

@discriminator("kind")
model Animal { kind: string; name: string; legs?: int32 = 4; }
model Bird extends Animal { kind: "bird"; wings: int32; }
model Fish extends Animal { kind: "fish"; legs?: int32 = 0; }

/** has variants with properties name and Name: accessors GetName and GetName_. */
model V1 { name: string; Name: string; }
model V2 { name: string; Name: string; }
union Twin { one: V1, two: V2 }

model Zoo {
  shape?: Shape | null;
  outer?: Outer;
  mixed?: Mixed;
  pet?: Pet;
  wrapped?: Wrapped;
  open?: Open;
  animal?: Animal;
  twin?: Twin;
  shapes?: Shape[];
}

@route("/widgets") @post op createWidget(@body widget: Widget): Widget;
@route("/items") @post op createItem(@body item: Item): Item;
@route("/items/{id}") @patch(#{ implicitOptionality: false }) op updateItem(@path id: string, @header("content-type") contentType: "application/merge-patch+json", @body patch: Item): Item;
@route("/zoo") @post op zoo(@body zoo: Zoo): Zoo;
@route("/misc") @post op misc(@body clash: Clash, @header("x-x") x?: string): { @body derived: Derived; };
@route("/bag") @post op bag(@body bag: Bag): Bag;
