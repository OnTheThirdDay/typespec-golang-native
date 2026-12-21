#!/usr/bin/env node
// Benchmarks generated handlers against handwritten net/http handlers that do the same work
// (tools/bench/handlers_test.go, for tools/bench/spec.tsp): latency (ns/op), throughput (MB/s,
// and the parallel benchmark), memory (B/op, allocs/op), and validation and decoding alone.
//
//   node tools/bench/handlers.mjs [go test -bench pattern] [-count n]
//
// It builds the emitter, generates the Go package into packages/typespec-go/test/.tmp, checks
// that both handlers give the same answers (TestSameAnswers), then runs the benchmarks. Run it on
// a quiet machine: other load changes the numbers.
import { copyFileSync, readFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const pkg = join(here, "..", "..", "packages", "typespec-go");
const args = process.argv.slice(2);
const countAt = args.indexOf("-count");
const count = countAt >= 0 ? args.splice(countAt, 2)[1] : "3";
const pattern = args[0] ?? ".";

const run = (cmd, argv, cwd, env = {}) => {
  const r = spawnSync(cmd, argv, { cwd, stdio: "inherit", shell: cmd === "npx" && process.platform === "win32", env: { ...process.env, ...env } });
  if (r.status !== 0) process.exit(r.status ?? 1);
};

run("npx", ["tsc", "-p", "."], pkg);
const { generateGoPackage } = await import(pathToFileURL(join(pkg, "dist", "src", "testing", "index.js")).href);
const { diagnostics, dir } = await generateGoPackage(readFileSync(join(here, "spec.tsp"), "utf8"), "bench-handlers");
if (diagnostics.length) throw new Error(diagnostics.map((d) => d.message).join("\n"));
copyFileSync(join(here, "handlers_test.go"), join(dir, "handlers_test.go"));
const go = { GOWORK: "off" };
run("go", ["test", "-count=1", "-run", "TestSameAnswers", "."], dir, go);
run("go", ["test", "-run", "^$", "-bench", pattern, "-benchmem", "-count", count, "."], dir, go);
