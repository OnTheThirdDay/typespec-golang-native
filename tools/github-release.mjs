// Creates the GitHub Release of published release tags, with the version's changelog section and
// its npm link. Skips tags that already have a release.
//
//   node tools/github-release.mjs <tag>... [--dry-run]
//
// A tag is <package directory>-v<version> (see RELEASING.md). Its version must be on npm: a
// GitHub Release is only made for a published version. Needs git, npm and, unless --dry-run, the
// GitHub CLI with GH_TOKEN.
import { execFileSync } from "node:child_process";
import { writeFileSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const packages = ["typespec-go", "typespec-structured-output"];
const args = process.argv.slice(2);
const dryRun = args.includes("--dry-run");
const tags = args.filter((a) => a !== "--dry-run");
const fail = (message) => {
  console.error(`github-release: ${message}`);
  process.exit(1);
};
if (tags.length === 0) fail("no tags given");
const run = (cmd, argv, options = {}) => execFileSync(cmd, argv, { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], ...options });
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// npm can take a few minutes to list a version that was just published.
async function published(name, version) {
  for (let attempt = 0; attempt < 20; attempt++) {
    const r = await fetch(`https://registry.npmjs.org/${name.replace("/", "%2f")}?t=${Date.now()}`, { headers: { Accept: "application/json", "Cache-Control": "no-cache" } }).catch(() => undefined);
    if (r?.ok && (await r.json()).versions?.[version]) return true;
    await sleep(30_000);
  }
  return false;
}

const scratch = mkdtempSync(join(tmpdir(), "github-release-"));
try {
  for (const tag of tags) {
    const match = /^(.+)-v(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)$/.exec(tag);
    if (!match || !packages.includes(match[1])) fail(`tag '${tag}' is not <${packages.join("|")}>-v<semver>`);
    const [, dir, version] = match;
    try {
      run("git", ["rev-parse", "--verify", "--quiet", `refs/tags/${tag}`]);
    } catch {
      fail(`${tag}: no such tag (fetch tags first)`);
    }
    const manifest = JSON.parse(run("git", ["show", `${tag}:packages/${dir}/package.json`]));
    if (manifest.version !== version) fail(`${tag}: packages/${dir}/package.json has version ${manifest.version}`);
    const name = manifest.name;

    // The changelog section of the version, as of the tagged commit.
    const changelog = run("git", ["show", `${tag}:packages/${dir}/CHANGELOG.md`]);
    const escaped = version.replaceAll(".", "\\.");
    const section = new RegExp(`^## \\[${escaped}\\][^\\n]*\\n([\\s\\S]*?)(?=^## \\[|(?![\\s\\S]))`, "m").exec(changelog);
    if (!section) fail(`${tag}: packages/${dir}/CHANGELOG.md has no entry for ${version}`);
    const npmUrl = `https://www.npmjs.com/package/${name}/v/${version}`;
    const notes = [
      `**[${name}@${version}](${npmUrl})** on npm`,
      "",
      "```sh",
      `npm install --save-dev ${name}@${version}`,
      "```",
      "",
      section[1].trim(),
      "",
    ].join("\n");
    const title = `${name} ${version}`;
    const prerelease = version.includes("-");

    if (!dryRun) {
      let exists = true;
      try {
        run("gh", ["release", "view", tag]);
      } catch {
        exists = false;
      }
      if (exists) {
        console.log(`${tag}: a release exists, skipped`);
        continue;
      }
    }
    if (!(await published(name, version))) fail(`${tag}: ${name}@${version} is not on npm`);
    const file = join(scratch, `${tag}.md`);
    writeFileSync(file, notes);
    const create = ["release", "create", tag, "--verify-tag", "--title", title, "--notes-file", file, ...(prerelease ? ["--prerelease", "--latest=false"] : [])];
    if (dryRun) {
      console.log(`--- ${tag}: gh ${create.join(" ")}\n${notes}`);
    } else {
      run("gh", create, { stdio: ["ignore", "inherit", "inherit"] });
      console.log(`${tag}: created release "${title}"`);
    }
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
