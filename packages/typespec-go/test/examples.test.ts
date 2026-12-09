/** End-to-end examples: compile each examples/<name> with its tspconfig.yaml, then build and test the Go program. */
import { existsSync, readFileSync, rmSync } from "node:fs";
import { join } from "node:path";
import { compile, NodeHost, resolveCompilerOptions } from "@typespec/compiler";
import { describe, expect, it } from "vitest";
import { runGo } from "../src/testing/index.js";

const examples = join(import.meta.dirname, "..", "..", "..", "examples");

async function generate(example: string): Promise<void> {
  rmSync(join(example, "api"), { recursive: true, force: true });
  rmSync(join(example, "schemas"), { recursive: true, force: true });
  const [options, diags] = await resolveCompilerOptions(NodeHost, { entrypoint: join(example, "main.tsp"), cwd: example });
  expect(diags).toEqual([]);
  const program = await compile(NodeHost, join(example, "main.tsp"), options);
  expect(program.diagnostics.map((d) => `${d.code}: ${d.message}`)).toEqual([]);
  expect(existsSync(join(example, "api", "server.go"))).toBe(true);
}

function goTest(example: string): void {
  const vet = runGo(example, ["vet", "./..."]);
  expect(vet.ok, vet.output).toBe(true);
  const test = runGo(example, ["test", "-count=1", "./..."]);
  expect(test.ok, test.output).toBe(true);
}

describe("examples", () => {
  it("widget-service generates, builds and passes its tests", async () => {
    const example = join(examples, "widget-service");
    await generate(example);
    const schema = JSON.parse(readFileSync(join(example, "schemas", "WidgetSuggestion.json"), "utf8"));
    expect(schema.additionalProperties).toBe(false);
    expect(schema.required).toEqual(["name", "color", "weight_grams", "confidence"]);
    goTest(example);
  });

  // Contracts of typespec-axum-emitter (see each example's README.md for the source).
  it("diagnostics generates, builds and passes its tests", async () => {
    const example = join(examples, "diagnostics");
    await generate(example);
    goTest(example);
  });

  it.each(["petstore", "pokeapi"])("%s generates, builds and passes its tests", async (name) => {
    const example = join(examples, name);
    await generate(example);
    goTest(example);
  });
});
