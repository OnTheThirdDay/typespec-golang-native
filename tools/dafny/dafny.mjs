// Dafny toolchain for the verified core of the Go emitter (packages/typespec-go/verified).
//
//   node tools/dafny/dafny.mjs verify   check the proofs
//   node tools/dafny/dafny.mjs build    check the proofs, then regenerate the compiled core
//   node tools/dafny/dafny.mjs check    check the proofs, and fail if the compiled core is stale
//   node tools/dafny/dafny.mjs mutants  plant each bug of mutants.json, and fail if a proof still
//                                       passes (the proofs then say less than they should);
//                                       mutants <text> plants only those whose name has the text
//
// Dafny is a repo-local .NET tool (dotnet-tools.json, restored here). The Z3 solver it needs is
// downloaded once into .tools/ (checksum-pinned). The compiled core is committed, so building
// and testing the emitter needs neither .NET nor Dafny.
import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync, renameSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const project = join(root, "packages/typespec-go/verified/dfyconfig.toml");
const generated = join(root, "packages/typespec-go/src/verified/dafny.generated.ts");

const Z3_VERSION = "4.12.1"; // the version Dafny 4.11 expects
const Z3_ASSETS = {
  "win32-x64": ["x64-win", "ce2d658d007c4f5873d2279bd031d4e72500b388e1ef2d716bd5f86af19b20d2"],
  "linux-x64": ["x64-glibc-2.35", "c5360fd157b0f861ec8780ba3e51e2197e9486798dc93cd878df69a4b0c2b7c5"],
  "darwin-x64": ["x64-osx-10.16", "7601f844de6d906235140d0f76cca58be7ac716f3e2c29c35845aa24b24f73b9"],
  "darwin-arm64": ["arm64-osx-11.0", "91664cb7c10279e533f7ec568d63e0d04ada352217a6710655d41739c4ea1fc8"],
};

function run(cmd, args, opts = {}) {
  const r = spawnSync(cmd, args, { cwd: root, stdio: opts.capture ? "pipe" : "inherit", encoding: "utf8" });
  if (r.error) throw r.error;
  if (r.status !== 0) {
    if (opts.capture) process.stderr.write(r.stdout + r.stderr);
    throw new Error(`${cmd} ${args.join(" ")} exited with ${r.status}`);
  }
  return r.stdout;
}

function z3Path() {
  const key = `${process.platform}-${process.arch}`;
  const asset = Z3_ASSETS[key];
  if (!asset) throw new Error(`no pinned Z3 ${Z3_VERSION} build for ${key}; put z3 on PATH and pass --solver-path yourself`);
  const [suffix, sha256] = asset;
  const name = `z3-${Z3_VERSION}-${suffix}`;
  const dir = join(root, ".tools", "z3");
  const exe = join(dir, name, "bin", process.platform === "win32" ? "z3.exe" : "z3");
  if (existsSync(exe)) return exe;

  mkdirSync(dir, { recursive: true });
  const zip = join(dir, `${name}.zip`);
  const url = `https://github.com/Z3Prover/z3/releases/download/z3-${Z3_VERSION}/${name}.zip`;
  console.log(`downloading ${url}`);
  run("curl", ["-sSLf", "-o", zip, url]);
  const actual = createHash("sha256").update(readFileSync(zip)).digest("hex");
  if (actual !== sha256) {
    rmSync(zip);
    throw new Error(`checksum mismatch for ${name}.zip: expected ${sha256}, got ${actual}`);
  }
  // bsdtar (Windows, macOS) reads zip archives; GNU tar (Linux, and first on PATH in Git Bash)
  // does not.
  if (process.platform === "linux") run("unzip", ["-q", "-o", zip, "-d", dir]);
  else if (process.platform === "win32") run(join(process.env.SystemRoot ?? "C:\\Windows", "System32", "tar.exe"), ["-xf", zip, "-C", dir]);
  else run("tar", ["-xf", zip, "-C", dir]);
  rmSync(zip);
  if (!existsSync(exe)) throw new Error(`${exe} missing after extracting ${name}.zip`);
  return exe;
}

function dafny(args) {
  run("dotnet", ["tool", "restore"], { capture: true });
  return run("dotnet", ["dafny", ...args, "--solver-path", z3Path()]);
}

// Dafny 4.11 proves false lemmas by induction it adds itself (tools/dafny/induction-unsound.dfy).
// dfyconfig.toml turns that off, but an {:induction ...} attribute still asks for it: every
// induction step is written out instead.
function noInduction() {
  const dir = dirname(project);
  for (const f of readdirSync(dir).filter((f) => f.endsWith(".dfy"))) {
    const m = /\{:induction(?!\s+false\s*\})[^}]*\}/.exec(readFileSync(join(dir, f), "utf8"));
    if (m) throw new Error(`${f}: ${m[0]} asks Dafny for automatic induction, which is unsound in Dafny 4.11; write the induction steps instead`);
  }
}

function verify() {
  noInduction();
  dafny(["verify", project]);
}

async function mutants(only = "") {
  const list = JSON.parse(readFileSync(join(root, "tools/dafny/mutants.json"), "utf8")).filter((m) => `${m.file}: ${m.name}`.includes(only));
  if (!list.length) throw new Error(`no planted bug is named "${only}"`);
  run("dotnet", ["tool", "restore"], { capture: true });
  const z3 = z3Path();
  const missed = [];
  const test = async (m) => {
    const dir = mkdtempSync(join(tmpdir(), "dafny-mutant-"));
    try {
      cpSync(dirname(project), dir, { recursive: true });
      const file = join(dir, m.file);
      const source = readFileSync(file, "utf8").replace(/\r\n/g, "\n");
      if (source.split(m.old).length !== 2) throw new Error(`mutant "${m.name}": its text must occur once in ${m.file}`);
      writeFileSync(file, source.replace(m.old, () => m.new));
      // A bug in a model (*Spec.dfy) fails a proof in another file, named by "proof".
      const args = ["dafny", "verify", join(dir, "dfyconfig.toml"), "--filter-position", m.proof ?? m.file, "--solver-path", z3];
      const { code, output } = await new Promise((done, fail) => {
        const p = spawn("dotnet", args, { cwd: root });
        let output = "";
        p.stdout.on("data", (d) => (output += d));
        p.stderr.on("data", (d) => (output += d));
        p.on("error", fail);
        p.on("close", (code) => done({ code, output }));
      });
      const [, verified, errors] = (/finished with (\d+) verified, (\d+) error/.exec(output) ?? [, NaN, NaN]).map(Number);
      // A run that checked no proof says nothing about the mutant.
      if (!(verified + errors > 0)) throw new Error(`mutant "${m.name}": Dafny checked no proof in ${m.proof ?? m.file}\n${output}`);
      // A mutant must fail a proof: one that does not compile, or only times out, shows nothing.
      const caught = code !== 0 && errors > 0;
      console.log(`${caught ? "caught" : "MISSED"} ${m.file}: ${m.name} (${verified} verified, ${errors} errors)`);
      if (caught) return;
      missed.push(m.name);
      if (code !== 0) console.log(output);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  };
  const queue = [...list];
  const worker = async () => {
    for (let m = queue.shift(); m; m = queue.shift()) await test(m);
  };
  await Promise.all([worker(), worker()]); // Dafny itself runs a solver per core
  if (missed.length) throw new Error(`no proof fails for these planted bugs: ${missed.join("; ")}`);
  console.log(`all ${list.length} planted bugs are caught`);
}

// Dafny writes a CommonJS-style script; the emitter is an ES module package.
function compile() {
  const out = mkdtempSync(join(tmpdir(), "dafny-core-"));
  try {
    dafny(["translate", "js", "--no-verify", "--include-runtime", "--output", join(out, "core"), project]);
    let js = readFileSync(join(out, "core.js"), "utf8").replace(/\r\n/g, "\n");
    const req = "const BigNumber = require('bignumber.js');";
    if (!js.includes(req)) throw new Error("unexpected Dafny output: no bignumber.js require");
    js = js.replace(req, 'import BigNumber from "bignumber.js";');
    js = js.replace(/^\/\/ Dafny program .* compiled into JavaScript\n/m, "");
    return [
      "// @ts-nocheck",
      "// GENERATED by tools/dafny/dafny.mjs from packages/typespec-go/verified/*.dfy. Do not edit.",
      "// The Dafny runtime included below is MIT-licensed (https://github.com/dafny-lang/dafny).",
      js.trimEnd(),
      "",
      "// The compiled modules, for src/verified/*.ts.",
      "const dafny: any = { _dafny, Spec, GoModel, Lower, Merge, RouteSpec, Routes, ValidateSpec, Validate, UnionSpec, Unions, RegexSpec, Regex, HandlerSpec, Handler, DefaultsSpec, Defaults, ObjectSpec, Objects, UriSpec, Uris, ScalarSpec, Scalars, ValueSpec, Values, TemplateSpec, Templates, RegexTextSpec, RegexText };",
      "export default dafny;",
      "",
    ].join("\n");
  } finally {
    rmSync(out, { recursive: true, force: true });
  }
}

const cmd = process.argv[2];
try {
  if (cmd === "verify") {
    verify();
  } else if (cmd === "build") {
    verify();
    mkdirSync(dirname(generated), { recursive: true });
    writeFileSync(generated + ".tmp", compile());
    renameSync(generated + ".tmp", generated);
    console.log(`wrote ${generated}`);
  } else if (cmd === "check") {
    verify();
    const current = existsSync(generated) ? readFileSync(generated, "utf8") : "";
    if (current !== compile()) {
      throw new Error(`${generated} is out of date: run node tools/dafny/dafny.mjs build`);
    }
    console.log("compiled core is up to date");
  } else if (cmd === "mutants") {
    await mutants(process.argv[3]);
  } else {
    console.error("usage: node tools/dafny/dafny.mjs verify|build|check|mutants");
    process.exit(2);
  }
} catch (e) {
  console.error(e instanceof Error ? e.message : e);
  process.exit(1);
}
