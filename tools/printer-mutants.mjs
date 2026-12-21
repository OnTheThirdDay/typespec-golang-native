#!/usr/bin/env node
// Plants bugs in the TypeScript that prints the generated Go (tools/printer-mutants.json) and
// checks that the tests against Go catch each one. The proofs cover the plans the printer gets;
// these bugs sit between a proven plan and the Go text, where only tests can see them.
//
//   node tools/printer-mutants.mjs [filter]
//
// Each entry: file (under packages/typespec-go), name, old (text that occurs once), new, tests
// (the test files to run). A bug is caught when a test fails. It is reported as caught by the Go
// compiler when the generated Go no longer compiles, which is a weaker catch: a bug that keeps
// the types right must be caught by values.
import { readFileSync, writeFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const pkg = join(root, "packages", "typespec-go");
const all = JSON.parse(readFileSync(join(root, "tools", "printer-mutants.json"), "utf8"));
const filter = process.argv[2];
const mutants = all.filter((m) => !filter || `${m.file}: ${m.name}`.includes(filter));

const run = (cmd, args) => spawnSync(cmd, args, { cwd: pkg, shell: true, encoding: "utf8", maxBuffer: 1 << 28 });
const goDoesNotCompile = /\[build failed\]|cannot use .* as|undefined: |declared and not used|mismatched types/;

let restore;
process.on("SIGINT", () => {
  restore?.();
  process.exit(130);
});

let missed = 0;
let invalid = 0;
for (const m of mutants) {
  const path = join(pkg, m.file);
  const original = readFileSync(path, "utf8");
  const label = `${m.file}: ${m.name}`;
  if (original.split(m.old).length !== 2) {
    console.log(`invalid ${label}: its text must occur once`);
    invalid++;
    continue;
  }
  restore = () => writeFileSync(path, original);
  try {
    writeFileSync(path, original.replace(m.old, () => m.new));
    const tsc = run("npx", ["tsc", "-p", "."]);
    if (tsc.status !== 0) {
      console.log(`invalid ${label}: the emitter does not compile\n${tsc.stdout}`);
      invalid++;
      continue;
    }
    const t = run("npx", ["vitest", "run", "--bail=1", ...m.tests]);
    const out = (t.stdout ?? "") + (t.stderr ?? "");
    if (t.status === 0) {
      console.log(`MISSED  ${label}`);
      missed++;
    } else {
      const failed = [...new Set([...out.replace(/\x1b\[[0-9;]*m/g, "").matchAll(/FAIL\s+(test\/\S+)/g)].map((x) => x[1]))].join(", ");
      console.log(`caught  ${label}${goDoesNotCompile.test(out) ? " (by the Go compiler)" : ""} [${failed}]`);
    }
  } finally {
    restore();
    restore = undefined;
  }
}
run("npx", ["tsc", "-p", "."]);
console.log(missed || invalid ? `${missed} missed, ${invalid} invalid, of ${mutants.length}` : `all ${mutants.length} planted bugs are caught`);
process.exit(missed || invalid ? 1 : 0);
