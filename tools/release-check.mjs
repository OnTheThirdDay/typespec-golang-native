// Checks that a release tag can be published and prints its parameters as key=value lines
// (GitHub Actions step outputs).
//
//   node tools/release-check.mjs <tag> [--skip-registry]
//
// Tags are <package directory>-v<version>, for example typespec-go-v0.1.0 or
// typespec-structured-output-v0.2.0-rc.1. The tag's version must equal the package version, the
// changelog must have a dated entry for it, and the version must not be on npm yet.
import { execSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const packages = ["typespec-go", "typespec-structured-output"];
const repo = fileURLToPath(new URL("../", import.meta.url));
const [tag, ...flags] = process.argv.slice(2);
const fail = (message) => {
  console.error(`release-check: ${message}`);
  process.exit(1);
};

const match = /^(.+)-v(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)$/.exec(tag ?? "");
if (!match || !packages.includes(match[1])) fail(`tag '${tag ?? ""}' is not <${packages.join("|")}>-v<semver>`);
const [, dir, version] = match;
const manifest = JSON.parse(readFileSync(join(repo, "packages", dir, "package.json"), "utf8"));
if (manifest.version !== version) fail(`tag ${tag} names ${version}, but packages/${dir}/package.json has ${manifest.version}`);
if (manifest.private) fail(`${manifest.name} is private`);

const changelog = readFileSync(join(repo, "packages", dir, "CHANGELOG.md"), "utf8");
const escaped = version.replaceAll(".", "\\.");
const entry = new RegExp(`^## \\[${escaped}\\] - (\\S+)$`, "m").exec(changelog);
if (!entry) fail(`packages/${dir}/CHANGELOG.md has no '## [${version}] - <date>' entry`);
if (!/^\d{4}-\d{2}-\d{2}$/.test(entry[1])) fail(`packages/${dir}/CHANGELOG.md: set the release date of ${version} (found '${entry[1]}')`);

if (!flags.includes("--skip-registry")) {
  let published = "";
  try {
    // The name comes from the manifest and the version matched the semver pattern above.
    published = execSync(`npm view ${manifest.name}@${version} version`, { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();
  } catch (e) {
    if (!/E404/.test(String(e.stderr))) fail(`cannot query the npm registry for ${manifest.name}: ${String(e.stderr).trim()}`);
  }
  if (published) fail(`${manifest.name}@${version} is already published`);
}

console.log(`directory=packages/${dir}`);
console.log(`package=${manifest.name}`);
console.log(`version=${version}`);
console.log(`dist-tag=${version.includes("-") ? "next" : "latest"}`);
