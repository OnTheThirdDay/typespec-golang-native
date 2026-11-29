import "@typespec/http";
import "@onthethirdday/typespec-structured-output";
using StructuredOutput;

@structuredOutput
model M { @TypeSpec.Http.header etag: string; }
