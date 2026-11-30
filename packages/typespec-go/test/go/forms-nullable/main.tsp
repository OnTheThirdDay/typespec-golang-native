// Object-valued form fields under optional-properties: nullable: absent, null (JSON text) or a value.
import "@typespec/http";
using Http;

@service
namespace FormsNullable;

model Category { id: int64; name: string; }
model Entry { name: string; category?: Category; }

@route("/entries") @post op add(@header contentType: "application/x-www-form-urlencoded", @body body: Entry): Entry;
