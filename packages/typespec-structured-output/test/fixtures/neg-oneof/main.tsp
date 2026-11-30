import "@typespec/openapi3";
import "@onthethirdday/typespec-structured-output";
using StructuredOutput;
using OpenAPI;

model A { a: string; }
model B { b: string; }

// Pydantic unions are anyOf: an exclusive oneOf has no Pydantic equivalent.
@structuredOutput
model M { @oneOf u: A | B; }
