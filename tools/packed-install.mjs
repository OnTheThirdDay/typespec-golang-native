// Release check. Each tarball is installed in its own fresh consumer outside the workspaces.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repo = fileURLToPath(new URL("../", import.meta.url));
const scratch = mkdtempSync(join(tmpdir(), "TypeSpec packed "));
const npm = (args, cwd) => execFileSync(process.execPath, [process.env.npm_execpath, ...args], { cwd, encoding: "utf8" });
try {
  const scope = "@onthethirdday/";
  // Files every tarball must contain, and the only paths it may contain.
  const required = {
    "typespec-go": ["package.json", "README.md", "CHANGELOG.md", "LICENSE", "THIRD_PARTY_NOTICES.md", "lib/main.tsp", "dist/src/index.js", "dist/src/index.d.ts",
      "runtime/go.mod", "runtime/go.sum", "runtime/uri/LICENSE.ogen", "runtime/uri/UPSTREAM-README.md"],
    "typespec-structured-output": ["package.json", "README.md", "CHANGELOG.md", "LICENSE", "LICENSE.apache", "THIRD_PARTY_NOTICES.md", "lib/main.tsp",
      "dist/src/index.js", "dist/src/index.d.ts", "dist/src/testing/index.js"],
  };
  const allowed = /^(?:package\.json|README\.md|CHANGELOG\.md|LICENSE(?:\.apache)?|THIRD_PARTY_NOTICES\.md|lib\/[^/]+\.tsp|dist\/src\/.+\.(?:js(?:\.map)?|d\.ts)|runtime\/(?:[^/]+\.go|go\.(?:mod|sum)|uri\/(?:[^/]+\.go|LICENSE\.ogen|UPSTREAM-README\.md)))$/;
  for (const dir of ["typespec-go", "typespec-structured-output"]) {
    const name = scope + dir;
    const go = dir === "typespec-go";
    const cwd = join(scratch, dir);
    mkdirSync(cwd);
    const source_ = resolve(repo, "packages", dir);
    const [pack] = JSON.parse(npm(["pack", "--json", "--pack-destination", scratch], source_));
    const version = JSON.parse(readFileSync(join(source_, "package.json"), "utf8")).version;
    assert.equal(pack.name, name);
    assert.equal(pack.version, version);
    const paths = pack.files.map(f => f.path);
    for (const f of required[dir]) assert(paths.includes(f), `${name}: ${f} missing from the tarball`);
    for (const f of paths) assert.match(f, allowed, `${name}: unexpected file ${f} in the tarball`);
    if (go) assert(paths.some(f => /^runtime\/[^/]+\.go$/.test(f)) && paths.some(f => /^runtime\/uri\/[^/]+\.go$/.test(f)), `${name}: runtime sources missing`);
    const deps = { [name]: "file:../" + pack.filename, "@typespec/compiler": "1.18.0" };
    if (go) deps["@typespec/http"] = "1.18.0";
    writeFileSync(join(cwd, "package.json"), JSON.stringify({ private: true, type: "module", dependencies: deps }));
    npm(["install", "--prefer-offline", "--ignore-scripts", "--no-audit", "--no-fund"], cwd);
    const installed = JSON.parse(readFileSync(join(cwd, "node_modules", name, "package.json"), "utf8"));
    assert.equal(installed.name, name);
    assert.equal(installed.repository.directory, `packages/${dir}`);
    assert.equal(installed.publishConfig.access, "public");
    for (const kind of ["dependencies", "peerDependencies"]) {
      for (const [dep, range] of Object.entries(installed[kind] ?? {})) assert.doesNotMatch(range, /^(?:file|link|workspace):/, `${name}: ${kind} ${dep}@${range}`);
    }
    // The other emitter and the optional peers are not installed with it.
    assert(!existsSync(join(cwd, "node_modules", scope + (go ? "typespec-structured-output" : "typespec-go"))));
    assert(!existsSync(join(cwd, "node_modules/@typespec/versioning")));
    // A documented union whose variants are identified by type and version constants.
    const source = go ? 'import "@typespec/http";\nusing Http;\n@service namespace Demo;\nmodel Item { n: int32; }\n' +
        'model EntryV1 { type: "entry"; name: string; }\nmodel EntryV2 { type: "entry"; version: 2; name: string; count: int32; }\n' +
        '/** An entry of any version. */\nunion Entry { v1: EntryV1, v2: EntryV2 }\n@route("/item") op read(): Item;\n'
                      : 'using StructuredOutput;\nnamespace Packed;\n@structuredOutput model Item { n: int32; }\n';
    writeFileSync(join(cwd, "main.tsp"), `import "${name}";\n${source}`);
    // The Go consumer is configured as the README shows: a quoted scoped key in tspconfig.yaml.
    if (go) writeFileSync(join(cwd, "tspconfig.yaml"), `emit:\n  - "${name}"\noptions:\n  "${name}":\n    module: example.com/packed\n    emit-go-mod: true\n`);
    const compile = () => execFileSync(process.execPath, [join(cwd, "node_modules/@typespec/compiler/cmd/tsp.js"), "compile", "main.tsp", ...(go ? [] : ["--emit", name])], { cwd, stdio: "pipe" });
    compile();
    const out = join(cwd, "tsp-output", name);
    const files = go ? ["models.go", "server.go", "tsgo/LICENSE", "tsgo/uri/LICENSE.ogen", "tsgo/THIRD_PARTY_NOTICES.md"] : ["Item.json"];
    const before = files.map(f => readFileSync(join(out, f)));
    compile();
    files.forEach((f, i) => assert.deepEqual(readFileSync(join(out, f)), before[i]));
    if (go) {
      writeFileSync(join(out, "consumer_test.go"), `package packed
import ("encoding/json"; "errors"; "testing"; "example.com/packed/tsgo")
func TestPackedModel(t *testing.T) {
  var item Item
  if err := json.Unmarshal([]byte("{\\"n\\":0}"), &item); err != nil { t.Fatal(err) }
  if err := json.Unmarshal([]byte("{}"), &item); err == nil { t.Fatal("accepted absent field") }
}
// version 2 identifies EntryV2 although EntryV1 declares no version: both failures are its.
func TestPackedUnionIdentification(t *testing.T) {
  var e Entry
  err := json.Unmarshal([]byte("{\\"type\\":\\"entry\\",\\"version\\":2,\\"name\\":1,\\"count\\":\\"x\\"}"), &e)
  var me *tsgo.MultiError
  var ve *tsgo.VariantError
  if !errors.As(err, &me) || len(me.Errors) != 2 || !errors.As(err, &ve) || ve.Variant != "V2" { t.Fatalf("%v", err) }
}
`);
      execFileSync("go", ["test", "-count=1", "./..."], { cwd: out, env: { ...process.env, GOWORK: "off" }, stdio: "inherit" });
      // The doc comments of the generated declarations attach (go/ast), the union's included.
      execFileSync("go", ["run", ".", out], { cwd: join(repo, "packages/typespec-go/test/doccheck"), env: { ...process.env, GOWORK: "off" }, stdio: "inherit" });
      // Another layout from the installed package: the manifest removes the previous models.go.
      execFileSync(process.execPath, [join(cwd, "node_modules/@typespec/compiler/cmd/tsp.js"), "compile", "main.tsp", "--emit", name, "--option", `${name}.module=example.com/packed`,
        "--option", `${name}.emit-go-mod=true`, "--option", `${name}.file-layout=per-source-file`], { cwd, stdio: "pipe" });
      assert(!existsSync(join(out, "models.go")) && existsSync(join(out, "models.main.go")));
      execFileSync("go", ["test", "-count=1", "./..."], { cwd: out, env: { ...process.env, GOWORK: "off" }, stdio: "inherit" });
      // Diagnostics from the installed package: labels and readable messages.
      execFileSync(process.execPath, [join(cwd, "node_modules/@typespec/compiler/cmd/tsp.js"), "compile", "main.tsp", "--emit", name, "--option", `${name}.module=example.com/packed`,
        "--option", `${name}.emit-go-mod=true`, "--option", `${name}.diagnostics=true`], { cwd, stdio: "pipe" });
      writeFileSync(join(out, "diagnostics_test.go"), `package packed
import ("encoding/json"; "slices"; "testing"; "example.com/packed/tsgo")
func TestPackedDiagnostics(t *testing.T) {
  data := []byte("{\\"type\\":\\"entry\\",\\"version\\":2,\\"name\\":1,\\"count\\":\\"x\\"}")
  var e Entry
  opts := tsgo.DiagnosticOptions{ExposeValues: true, Source: tsgo.JSONSource(data)}
  var got []string
  for _, d := range tsgo.Diagnose(json.Unmarshal(data, &e), opts).Problems() { got = append(got, d.Format(opts)) }
  want := []string{"name (v2): must be a string, got 1", "count (v2): must be an integer, got \\"x\\""}
  if !slices.Equal(got, want) { t.Fatalf("%q", got) }
}
`);
      execFileSync("go", ["test", "-count=1", "-run", "Diagnostics", "./..."], { cwd: out, env: { ...process.env, GOWORK: "off" }, stdio: "inherit" });
    } else {
      assert(existsSync(join(cwd, "node_modules", name, "LICENSE.apache")));
      const schema = JSON.parse(before[0]);
      assert.deepEqual(schema.required, ["n"]);
      assert.equal(schema.additionalProperties, false);
      assert.equal(schema.properties.n.maximum, 2147483647);
      execFileSync(process.execPath, [join(cwd, "node_modules/@typespec/compiler/cmd/tsp.js"), "compile", "main.tsp", "--emit", name,
        "--option", `${name}.file-layout=per-namespace`], { cwd, stdio: "pipe" });
      assert(!existsSync(join(out, "Item.json")));
      assert.deepEqual(readFileSync(join(out, "packed", "Item.json")), before[0]);
    }
    console.log(`${name}: packed consumer passed`);
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
