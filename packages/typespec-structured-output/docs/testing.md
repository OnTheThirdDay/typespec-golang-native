# Testing

How the emitter is tested against Pydantic, the official JSON Schema emitter and the OpenAI API.

* `test/fixtures/*`: TypeSpec/Pydantic pairs, compared with committed output of Pydantic 2.14.4
  and openai 3.59.0 in both schema modes. They include ports of the models in the OpenAI SDK's
  own `test_pydantic.py`. Further fixtures must be rejected with the expected diagnostics.
* `test/oracle.test.ts`: the keywords of each property match the official `@typespec/json-schema`
  emitter.
* `npm run refresh:pydantic-fixtures` (at the repository root) regenerates the reference output
  with `tools/pydantic-reference/generate.py`. It needs Python; the tests do not.
* `npm run test:openai` (optional, needs `OPENAI_API_KEY`) submits the emitted schemas to the
  OpenAI API. Each is reported as accepted, rejected or unverified (authentication, quota or
  infrastructure problems). It exits 0 only if all are accepted. See
  [openai-profile.md](../../../docs/openai-profile.md).
