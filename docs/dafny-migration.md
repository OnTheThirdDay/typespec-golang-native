# Tracking: move the proofs to a supported .NET and a newer Dafny

Status: **open**. Opened 2026-12-22.

## Why

- The proofs run on Dafny 4.11.0 (`dotnet-tools.json`, `rollForward: false`), which runs on
  .NET 8. .NET 8 reached end of life on 2026-11-10. CI pins its last SDK, `8.0.428`
  (`.github/workflows/conformance.yml`), which gets no more security fixes.
- Dafny 4.11's automatic induction proves false lemmas (`tools/dafny/induction-unsound.dfy`).
  The proofs turn it off and refuse `{:induction}` attributes, so they are not affected. The
  nightly build of 2026-12-20 refuses the false lemma, and the proofs pass with it. A release
  with that fix is the natural target.

Nothing here blocks a release of the emitter: the compiled core (`dafny.generated.ts`) is
committed, so building and using the emitter needs neither .NET nor Dafny.

## What pins what

| Pin | Where |
|---|---|
| Dafny version | `dotnet-tools.json` |
| .NET SDK for CI | `dotnet-version` in `.github/workflows/conformance.yml` |
| Z3 version and checksums (the one Dafny expects) | `Z3_VERSION`, `Z3_ASSETS` in `tools/dafny/dafny.mjs` |
| What the proofs trust | `tools/dafny/trusted.json` (checked by `dafny audit`) |

## Steps

1. Pick the first Dafny release that runs on a supported .NET (an LTS: .NET 10) and includes the
   fix for automatic induction. Note the Z3 version it expects.
2. Update `dotnet-tools.json`, `dotnet-version` in CI, and `Z3_VERSION` / `Z3_ASSETS` (with new
   checksums) in `tools/dafny/dafny.mjs`.
3. Run the checks below. Fix what a new Dafny reports (new warnings fail the build:
   `allow-warnings` is off), without weakening a statement or raising a time limit.
4. Regenerate the compiled core (`node tools/dafny/dafny.mjs build`) and review its diff: the
   new compiler may change the generated JavaScript. Run the tests against it.
5. Decide whether to keep `manual-lemma-induction` and the ban on `{:induction}`. Keeping them
   costs nothing and does not depend on the fix.

## Regression checks (all must pass before the switch)

- `node tools/dafny/dafny.mjs check`: every proof verifies within the per-proof time limit, and
  the compiled core is up to date. Compare the count of verified proofs with the last 4.11 run
  (1760): a drop means a proof is no longer checked.
- `node tools/dafny/dafny.mjs audit`: the trusted declarations are still exactly those of
  `tools/dafny/trusted.json`. A new entry needs a reason, not a quiet addition.
- `node tools/dafny/dafny.mjs mutants`: every planted bug in the proofs is still caught. A bug
  that is caught only by a timeout counts as missed.
- `tools/dafny/induction-unsound.dfy`: with automatic induction on, the new Dafny refuses it.
- `npm test`, `npm run test:real-world` and `node tools/printer-mutants.mjs` with the regenerated
  compiled core.
- CI passes on every job.
