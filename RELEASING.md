# Releasing

The two emitters are published to npm independently:

| Package | Directory | Release tag |
|---|---|---|
| `@onthethirdday/typespec-go` | `packages/typespec-go` | `typespec-go-v<version>` |
| `@onthethirdday/typespec-structured-output` | `packages/typespec-structured-output` | `typespec-structured-output-v<version>` |

## Versioning

Each package has its own [Semantic Versioning](https://semver.org/) version and its own
`CHANGELOG.md`. A change to one package does not release the other. While a major version is 0,
breaking changes bump the minor version and everything else bumps the patch version.

A change is breaking when existing specifications stop compiling, or when the output that users
depend on changes incompatibly:
* typespec-go: the generated Go API, its wire behaviour, the runtime, or the contract format of
  shared packages;
* typespec-structured-output: the emitted schemas, including the Pydantic compatibility profile
  version.

Prereleases (`0.2.0-rc.1`) are published under the npm dist-tag `next`, releases under `latest`.

## Making a release

1. Set the version in the package, without creating a git tag:
   `npm version <version> --no-git-tag-version -w @onthethirdday/<package>`.
2. In the package's `CHANGELOG.md`, describe the changes under `## [<version>] - <YYYY-MM-DD>`.
3. Check locally:
   `node tools/release-check.mjs <package>-v<version>`, `npm test` and `npm run test:packed`.
4. Commit, then tag the commit and push the tag:
   `git tag <package>-v<version>` and `git push origin <package>-v<version>`.
5. The [Release workflow](.github/workflows/release.yml) checks the tag against the package
   version, the changelog and the registry. It runs the full conformance suite and the packed
   install test, then packs the package. Publishing waits for approval of the `npm-publish`
   environment. Approve it in the workflow run on GitHub.

The published tarball is the one the workflow tested. It is published with npm provenance, which
links it to the workflow run and the commit. After publishing, the workflow creates the GitHub
Release of the tag (titled `<package> <version>`, with the changelog section, the install
command and the npm link).

To create GitHub Releases for tags published earlier, run the
[GitHub Release workflow](.github/workflows/github-release.yml) by hand (Actions → GitHub Release
→ Run workflow) with the tags separated by spaces. It skips tags that already have a release and
refuses versions that are not on npm. `node tools/github-release.mjs <tag>... --dry-run` shows
the notes locally.

## One-time setup

### GitHub

Create an environment named `npm-publish` (Settings → Environments):
* Under **Required reviewers**, add yourself, so that every publication waits for approval.
* Under **Deployment branches and tags**, allow only the tags `typespec-go-v*` and
  `typespec-structured-output-v*`.

### npm trusted publishing

For each package on npmjs.com, open Settings → Trusted publishing and add a GitHub Actions
publisher:

| Field | Value |
|---|---|
| Organization or user | `OnTheThirdDay` |
| Repository | `typespec-golang-native` |
| Workflow filename | `release.yml` |
| Environment name | `npm-publish` |

Allow `npm publish` for the publisher. The release workflow publishes directly, not with
`npm stage publish`.

All fields are case-sensitive. The `repository.url` in each `package.json` must match the
repository exactly. After the first trusted publication, set Settings → Publishing access to
"Require two-factor authentication and disallow tokens".

### First publication of a new package

Trusted publishing can only be configured for a package that exists on npm, so the first version
of a new package needs one publication by other means. Use one of these:
* **From the workflow with a temporary token.** Create a granular access token with permission
  "Read and write (publish and stage)" and a short expiry (allow it to bypass two-factor
  authentication if your account requires 2FA for publishing). Store it as the `NPM_TOKEN` secret
  of the `npm-publish` environment. In a commit for that release only, add
  `env: { NODE_AUTH_TOKEN: "${{ secrets.NPM_TOKEN }}" }` to the publish step of `release.yml`,
  then push the release tag. The workflow publishes with provenance. Afterwards, remove that
  `env` again, configure trusted publishing, delete the secret and revoke the token.
* **Manually.** Download the `package` artifact from the workflow run, then run
  `npm publish <tarball> --access public` from your machine. A manual publication has no
  provenance. Later versions then come from the workflow.

The publish step passes no token, so a package without a trusted publisher fails to publish.
Nothing falls back to token authentication silently.

A new trusted publisher configuration must complete one publication within 2 days, or it
expires. The registry metadata of a version shows how it was published: `npm view
<package>@<version> _npmUser` names a person for token or manual publications.
