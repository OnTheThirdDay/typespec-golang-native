/**
 * Real-world contracts (opt-in: `npm run test:real-world`, vitest --mode real-world): the TypeSpec
 * imports of the GitHub REST API (1,281 operations) and of the OpenAI API made by
 * typespec-axum-emitter, downloaded at a pinned commit and checked by SHA-256. They are test
 * input only and not redistributed (THIRD_PARTY_NOTICES.md).
 *
 * As published, each contract must produce exactly the diagnostics of real-world/expected.json:
 * the constructs that stay unsupported by design. Then, with the documented corrections below,
 * the GitHub server and the OpenAI models are generated, vetted and (GitHub) tested.
 */
import { createHash } from "node:crypto";
import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { generateGoPackage, gofmtList, runGo } from "../src/testing/index.js";

const COMMIT = "3a89699f3d5a91a018b45152a893bf2c6c94ad6f";
const CONTRACTS = {
  github: { path: "examples/github/typespec/github.tsp", sha256: "30a612ae8a9b41c1c6b7901a192cb4ec5a4023d99dfc03ba24e65a1b8294a91d" },
  openai: { path: "examples/openai/typespec/openai.tsp", sha256: "f135f182f54326091190a490c9bc42221159c2c835a61f2b3300be48c833b970" },
} as const;
type Name = keyof typeof CONTRACTS;

const here = join(import.meta.dirname, "real-world");
const cache = join(import.meta.dirname, ".tmp", "real-world-cache");
const expected: Record<Name, string[]> = JSON.parse(readFileSync(join(here, "expected.json"), "utf8"));

async function contract(name: Name): Promise<string> {
  const { path, sha256 } = CONTRACTS[name];
  const file = join(cache, `${name}-${COMMIT.slice(0, 8)}.tsp`);
  if (!existsSync(file)) {
    const r = await fetch(`https://raw.githubusercontent.com/seddonm1/typespec-axum-emitter/${COMMIT}/${path}`);
    expect(r.ok, `download ${path}: ${r.status}`).toBe(true);
    mkdirSync(cache, { recursive: true });
    writeFileSync(file, Buffer.from(await r.arrayBuffer()));
  }
  const text = readFileSync(file, "utf8");
  expect(createHash("sha256").update(text).digest("hex"), `${path} changed`).toBe(sha256);
  return text;
}

/** One line per distinct error, with its count: `<count> × <code>: <message>`. */
function summary(diagnostics: readonly { severity: string; code: string; message: string }[]): string[] {
  const counts = new Map<string, number>();
  for (const d of diagnostics.filter((x) => x.severity === "error")) {
    const k = `${d.code.replace("@onthethirdday/typespec-go/", "")}: ${d.message}`;
    counts.set(k, (counts.get(k) ?? 0) + 1);
  }
  return [...counts].map(([k, n]) => `${n} × ${k}`).sort();
}

/** Replaces every occurrence of `from`, which must occur `times` times. */
function correct(text: string, from: string, to: string, times: number): string {
  const parts = text.split(from);
  expect(parts.length - 1, `occurrences of ${from}`).toBe(times);
  return parts.join(to);
}

function vet(dir: string): void {
  expect(gofmtList(dir)).toBe("");
  const r = runGo(dir, ["vet", "./..."], 1_200_000);
  expect(r.ok, r.output).toBe(true);
}

// vitest --mode real-world (npm run test:real-world) or TSGO_REAL_WORLD=1.
const enabled = (import.meta as unknown as { env?: { MODE?: string } }).env?.MODE === "real-world" || process.env.TSGO_REAL_WORLD === "1";

describe.skipIf(!enabled)("real-world contracts", () => {
  it.each(Object.keys(CONTRACTS) as Name[])("%s as published: only the expected diagnostics", async (name) => {
    const r = await generateGoPackage(await contract(name), `real-world-${name}`, { module: `example.com/${name}` });
    expect(summary(r.diagnostics)).toEqual(expected[name]);
  }, 1_200_000);

  it("GitHub: the whole server builds, registers and dispatches overlapping routes", async () => {
    // GitHub documents this media type as application/vnd.github.object+json; the description
    // omits the suffix, without which the body is not JSON (RFC 6839).
    const text = correct(await contract("github"), '"application/vnd.github.object"', '"application/vnd.github.object+json"', 1);
    const r = await generateGoPackage(text, "real-world-github-corrected", { module: "example.com/github" });
    expect(summary(r.diagnostics)).toEqual([]);
    vet(r.dir);
    copyFileSync(join(here, "github_test.go"), join(r.dir, "github_test.go"));
    const test = runGo(r.dir, ["test", "-count=1", "."], 1_200_000);
    expect(test.ok, test.output).toBe(true);
  }, 1_800_000);

  it("OpenAI: the models build", async () => {
    // `(?![\s\S]*[\r\n])` forbids line breaks, which the character class after it already
    // excludes (and `$` matches only at the end without the m flag): removing it keeps the
    // language of the pattern and makes it RE2. The server is not generated: 17 operations
    // declare a model body for text/event-stream without saying what an event's data is.
    const B = "\\";
    const text = correct(await contract("openai"), `(?![${B}${B}s${B}${B}S]*[${B}${B}r${B}${B}n])`, "", 2);
    const r = await generateGoPackage(text, "real-world-openai-models", { module: "example.com/openai", "generate-server": false });
    expect(summary(r.diagnostics)).toEqual([]);
    vet(r.dir);
  }, 1_800_000);
});
