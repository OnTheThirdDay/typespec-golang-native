// Feature combination: union-accessors without default-getters (variant defaults are read
// inline), with optional-properties: nullable, ordered records, int64 integers and validation
// hooks (see unions_test.go).
import "@typespec/http";
using Http;

@service
namespace Uni;

model Email {
  kind: "email";
  address: string;
  priority?: integer = 5;
  labels?: Record<string> = #{ b: "2", a: "1" };
  note?: string;
}
model Sms {
  kind: "sms";
  address: string;
  priority?: integer = 1;
  labels?: Record<string> = #{ z: "0" };
  note?: string;
}

/** holds an e-mail or a text message. */
union Channel { email: Email, sms: Sms }

model Send { channel: Channel; }

@route("/send") @post op send(@body body: Send): Send;
