// Diagnostics benchmarks: generates test/go/diagnostics with the workspace emitter, with and
// without the diagnostics option, and optionally with a published release (the baseline), then
// runs the request benchmarks of bench_test.go (and report_bench_test.go where the option is on)
// and prints the median time, bytes and allocations per request.
//
//   npm run build && node tools/diagnostics-bench.mjs [--baseline 0.1.4] [--count 6] [--benchtime 1s]
import { execFileSync } from "node:child_process";
import { cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { parseArgs } from "node:util";

const { values: args } = parseArgs({ options: { baseline: { type: "string" }, count: { type: "string", default: "6" }, benchtime: { type: "string", default: "1s" } } });
const repo = fileURLToPath(new URL("../", import.meta.url));
const pkg = join(repo, "packages/typespec-go");
const fixture = join(pkg, "test/go/diagnostics");
const { generateGoPackage } = await import(pathToFileURL(join(pkg, "dist/src/testing/index.js")).href);
const source = readFileSync(join(fixture, "main.tsp"), "utf8");
const base = { "unknown-properties": "reject", "validation-hooks": true };
const scratch = mkdtempSync(join(tmpdir(), "diagnostics-bench-"));
const env = { ...process.env, GOWORK: "off", GOFLAGS: "-mod=mod" };

try {
  const configs = [];
  if (args.baseline) {
    // A release has no TypeSpecGo decorators: they are removed from its copy of the source.
    const dir = join(scratch, "baseline");
    mkdirSync(dir);
    const npm = (a) => execFileSync(process.execPath, [process.env.npm_execpath, ...a], { cwd: dir, encoding: "utf8" });
    writeFileSync(join(dir, "package.json"), JSON.stringify({ private: true, type: "module", dependencies: { "@onthethirdday/typespec-go": args.baseline, "@typespec/compiler": "1.18.0", "@typespec/http": "1.18.0" } }));
    npm(["install", "--ignore-scripts", "--no-audit", "--no-fund"]);
    writeFileSync(join(dir, "main.tsp"), source.replace(/^using TypeSpecGo;$/m, "").replace(/@label\([^)]*\)\s*/g, "").replace(/@objectName\([^)]*\)\s*/g, ""));
    const out = join(dir, "out");
    const opts = Object.entries({ ...base, module: "example.com/gen", "emit-go-mod": true, "emitter-output-dir": out }).flatMap(([k, v]) => ["--option", `@onthethirdday/typespec-go.${k}=${v}`]);
    execFileSync(process.execPath, [join(dir, "node_modules/@typespec/compiler/cmd/tsp.js"), "compile", "main.tsp", "--emit", "@onthethirdday/typespec-go", ...opts], { cwd: dir, stdio: "pipe" });
    configs.push({ name: `${args.baseline}`, dir: out, files: ["bench_test.go"] });
  }
  for (const [name, diagnostics] of [["off", false], ["on", true]]) {
    const r = await generateGoPackage(source, `bench-${name}`, { ...base, diagnostics });
    if (r.diagnostics.some((d) => d.severity === "error")) throw new Error(r.diagnostics.map((d) => d.message).join("\n"));
    const dir = join(scratch, name);
    cpSync(r.dir, dir, { recursive: true });
    configs.push({ name: `diagnostics ${name}`, dir, files: diagnostics ? ["bench_test.go", "report_bench_test.go", "diagnostics_test.go"] : ["bench_test.go"] });
  }
  const results = new Map(); // benchmark -> config -> [ns, B, allocs]
  for (const c of configs) {
    for (const f of c.files) cpSync(join(fixture, f), join(c.dir, f));
    // report_bench_test.go uses the acceptance test's options; the other tests are not run.
    const out = execFileSync("go", ["test", "-run", "^$", "-bench", ".", "-benchmem", "-count", args.count, "-benchtime", args.benchtime, "."], { cwd: c.dir, env, encoding: "utf8", maxBuffer: 1 << 26 });
    for (const m of out.matchAll(/^Benchmark(\S+?)(?:-\d+)?\s+\d+\s+([\d.]+) ns\/op(?:\s+[\d.]+ MB\/s)?\s+(\d+) B\/op\s+(\d+) allocs\/op/gm)) {
      const per = results.get(m[1]) ?? new Map();
      results.set(m[1], per);
      const runs = per.get(c.name) ?? [];
      runs.push([+m[2], +m[3], +m[4]]);
      per.set(c.name, runs);
    }
  }
  const median = (xs) => { const s = [...xs].sort((a, b) => a - b); return s[Math.floor(s.length / 2)]; };
  const fmt = (ns) => ns >= 1e6 ? `${(ns / 1e6).toFixed(2)} ms` : `${(ns / 1e3).toFixed(1)} µs`;
  console.log(`median of ${args.count} runs (go ${execFileSync("go", ["env", "GOVERSION"], { encoding: "utf8" }).trim()}, ${process.platform}/${process.arch})\n`);
  console.log(["benchmark", ...configs.map((c) => c.name)].join(" | "));
  for (const [bench, per] of results) {
    const cells = configs.map((c) => {
      const runs = per.get(c.name);
      if (!runs) return "-";
      return `${fmt(median(runs.map((r) => r[0])))}, ${median(runs.map((r) => r[1]))} B, ${median(runs.map((r) => r[2]))} allocs`;
    });
    console.log([bench, ...cells].join(" | "));
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
