# SpecAssay

Every honest piece of work stands on three legs: the **intent** (why we're doing it), the **build** (the code that does it), and the **proof** (a test that answers for it). Kick out any leg and it topples. SpecAssay is the assay office for that work. It tests that all three legs are present and tied together, refuses to pass work as "done" when a leg is quietly missing, and strikes what it finds into a small file, the [*trace-manifest*](https://www.dryfoos.com/glossary#trace-manifest), so anyone can read the provenance long after everyone's gone home.

Assay offices have tested gold and struck it with a hallmark for seven hundred years, so provenance can be read at a glance. The office has a word for the failure SpecAssay exists to catch: [**gilt**](https://www.dryfoos.com/glossary#gilt), base metal dressed to gleam like the real thing. AI makes gilt cheap. Assaying is the answer.

**For a developer:** it's a [GitHub Spec Kit](https://github.com/github/spec-kit) bundle. It adds durable IDs to your templates, runs a deterministic Gate on every push, and emits a `trace-manifest.json` ([sample](./samples/homesflow.trace-manifest.json)) in your repo, readable raw or in [Loupe](https://loupe.dryfoos.com/). No fork, no daemon, no second system to keep in sync: the thread lives in the repo.

[`PROMOTION-CONTRACT.md`](./PROMOTION-CONTRACT.md) defines the rules of promotion: what counts as covered, what counts as debt, what gets refused. The contract is the spec; SpecAssay carries it into your templates and enforces it at the Gate.

## The three legs

- **Intent**: the why, minted once as a durable ID (`US-…`, `FR-…`, `NFR-…`, `AC-…`) in the registry (usually the PRD). Minted at intent, never inferred from code later, never renumbered.
- **Build**: the code that serves an intent leaves a one-line `@covers ID` mark where it lives. Greppable, author-written.
- **Proof**: the test that answers for an acceptance criterion encodes the AC's ID in its name (`test_AC_HOME_15_…`).

The [**Golden Thread**](https://www.dryfoos.com/glossary#golden-thread) is the line that ties the three together, intent to build to proof. When every leg is present and linked, the thread holds. When an acceptance criterion has neither a proof nor an openly-admitted debt, the thread frays. That's a silent gap, and the Gate refuses it.

## How it works (a day in the thread)

1. **Intend.** The business settles a story; you mint its IDs into the registry. Not building it yet? Mint the ID *and* write one open `Carries:` TODO. That's **anointed backlog**: an honest "coming soon," not a broken thread.
2. **Build.** You (or your AI, using the Spec Kit workflow) implement it, leaving `@covers ID` on the source that carries each intent and `**Carries**:` on each task.
3. **Prove.** You write the test named to the acceptance criterion it answers for.
4. **Gate.** `speckit.specassay-check.gate` (Gate 2) scans registry, specs, tasks, `@covers`, and named tests, and refuses on silent AC gaps, untraced scope, or registry↔spec↔tasks drift. It writes the trace-manifest **even when it fails**, so the break is visible, not hidden.
5. **Read.** [Loupe](https://loupe.dryfoos.com/) reads that trace-manifest and shows each intent walked top to bottom: proven (green), honest debt (amber), waiting (blue), or a frayed gap (red).

**CI is the property line.** A Gate on a compliant laptop is a courtesy; a cowboy (or a cold agent) with no local install can still push unmarked work. Run Gate 2 in CI on every PR and every commit to a protected branch, and fail the build when the thread breaks. Local Gate is optional hygiene; the CI Gate is what protects the thread. The emitted `trace-manifest.json` is the refusal's evidence trail.

## The honest states

Passing does not mean "everything is done." It means nothing *unfinished* is *hidden* at acceptance-criterion altitude. The states are named so debt can stay visible instead of hiding behind a false green:

| State            | Meaning                                                      |
| ---------------- | ------------------------------------------------------------ |
| **proven**       | A named carrier exists (an AC test, or `@covers`/proof for US/FR/NFR). A fact that a carrier exists, not a claim the code is correct. |
| **tracked-debt** | Started and admitted on an open task with `Carries:`. Visible, on the books. An ID that an unchecked task carries stays here even when it has a test or a mark: tick the task and the proof decides. |
| **backlog**      | A US/FR/NFR with no carrier yet, or an ID anointed into backlog (registry entry + open `Carries:` TODO). Planning altitude, not a silent gap. |
| **GAP**          | A silent AC gap: neither proof nor open debt. The Golden Thread is broken; the Gate refuses. |
| **retired**      | Withdrawn on purpose, not violated: an ID named in an explicit, dated `**Retires**:` record on an open task. Never a settable field — the record is the only way in. |

**Why the Gate is deterministic, with a receipt.** Row states move on parsed marks, named proofs, and exact-set registry checks, never on a model's opinion of a diff. That was a design assertion until it was measured. In a 163-run controlled trial, a blind LLM reviewer scoring the same work as hidden executable acceptance tests came out **uncorrelated with them (r = −0.031)**, and **of the 40 runs the tests called broken it called 29 excellent (72.5%)**. Its misses clustered: it reliably caught wrong wording and wrong branches, and it missed a notice that never fired 17 times out of 17. A Gate that asked a model whether the thread held would have passed most of the broken work. See [`docs/testing/completed/evidence-agent-thread-effect.md`](./docs/testing/completed/evidence-agent-thread-effect.md).

Silent-gap refusal is **AC-only** (acceptance criteria are the atomic unit of "covered"); US/FR/NFR without a carrier are `backlog`, not `GAP`.

`retired` is `trace-manifest.v5beta.json`-only: `trace-manifest.json` (v4) freezes at exactly the first four values, and a retired row instead leaves `rows[]` for a top-level `retired: [{id, date, reason}]` list, so nothing disappears silently from either document — see [`docs/trace-manifest-schema.md`](docs/trace-manifest-schema.md).

## Uncovered proof: report-only is the shipped default; blocking is earned

`orphan-covers` catches an `@covers` mark naming an ID that isn't real. Its mirror, `uncovered-proof`, catches the reverse: a real, tested, `proven` ID that no file's `@covers` mark ever claims — self-documentation nobody wrote, invisible until you cross-reference by hand.

**`uncovered-proof` ships as a diagnostic.** It never fails the Gate on its own — you'll see it in `gate.diagnostics[]`, `gate.ok` untouched, for any ID this applies to. Real projects carry a real backlog of these the first time this check runs on them; report-only is what lets you see the size of that backlog before anything blocks on it.

**`block_uncovered_proof` is a per-project ratchet, not a switch.** Clear your own backlog to zero, *then* flip it on in your `specassay-check-config.yml` — never as a global flag day across every project you maintain, and never reversed once flipped. The flip itself should carry a dated comment on that line, so *when* and *why* your project's enforcement status changed stays traceable, the same as any other decision this tool asks you to leave a record of.

## The trace-manifest (`trace-manifest.json`)

Gate 2 always writes a portable, vendor-neutral **[trace-manifest](./samples/homesflow.trace-manifest.json)** (default path `trace-manifest.json`, configurable as `manifest_path`):

- `format: "trace-manifest"`, `schemaVersion: 4`, `emitter: "specassay-check"`
- Rows: id, statement, status (`proven` | `tracked-debt` | `GAP` | `backlog`), implementations, proofs
- Top-level `gate: { ok, failures[] }` so non-row refusals (orphans, drift, missing `Carries:`) are visible to viewers
- Written even when the Gate fails, so silent AC gaps are visible in the file
- **Exact-set** registry ≡ specs ≡ tasks (no unclaimed registry IDs), except **anointed backlog**

The `format` value is deliberately vendor-neutral: `trace-manifest` belongs to no single tool, so any emitter can write one and any viewer can read it. Not ReqIF/OSLC; see [`docs/trace-manifest-schema.md`](./docs/trace-manifest-schema.md).

**Reading a trace-manifest in SDLC terms** (intent → build → proof → Gate → Loupe): [`docs/reading-a-manifest.md`](./docs/reading-a-manifest.md). Visual tour with screenshots: [**specassay.com/field-guide**](https://specassay.com/field-guide). **Does it work cold?** A zero-context agent on stock Spec Kit + this bundle delivered a PRD item end to end, Gate-clean: [`docs/testing/completed/evidence-cold-agent-trial.md`](./docs/testing/completed/evidence-cold-agent-trial.md). **Does it actually help an agent?** A pre-registered three-arm trial, 163 runs graded by hidden executable tests: on a task turning on stated intent the threaded arm scored 1.000 against 0.396 with no thread, and agents opened the spec exactly when the ticket needed it and never otherwise: [`docs/testing/completed/evidence-agent-thread-effect.md`](./docs/testing/completed/evidence-agent-thread-effect.md). **Want to test it on real work?** The runbook, setup through tear-out: [`docs/testing/4-real-work-test.md`](./docs/testing/4-real-work-test.md). **Something looks wrong?** [`docs/troubleshooting.md`](./docs/troubleshooting.md) — every entry taught by a real incident, not a guess.

## What you get

| Component | Id                | Role                                                         |
| --------- | ----------------- | ------------------------------------------------------------ |
| Preset    | `specassay`       | Appends durable-ID / `Carries:` grammar onto Spec Kit's `spec-template`, `tasks-template`, and `constitution-template` |
| Extension | `specassay-check` | Gate 2 check + **trace-manifest emitter** (`speckit.specassay-check.gate`) |

Bundle id: `specassay`.

## Before you install

**Want to be walked through it once, on a toy project?** [`ONBOARD.md`](./ONBOARD.md) is the quickstart in paste-blocks: a blank session to a first SpecAssay Report in one short sitting, pinned to the versions it was verified against, with the Gate's refusal demonstrated on purpose rather than described. This page is the reference; that one is the walk.

**New to Spec Kit?** Start with the official [Spec Kit README](https://github.com/github/spec-kit#readme), get one `specify init` project working, then come back here. SpecAssay assumes that vocabulary (spec, plan, tasks, implement) and adds to it.

**Three installs, each doing one job.** SpecAssay rides on Spec Kit, and Spec Kit installs through [uv](https://docs.astral.sh/uv/). So a cold machine does three installs, roughly ten minutes end to end: uv fetches Python tools, Spec Kit runs the spec-driven workflow, SpecAssay adds the Gate. That chain is by design, not an accident of packaging; none of the three does the others' work.

**Supported platforms.** macOS and Linux are first-class and are where every command in these docs is verified. Windows requires a bash environment: Git Bash or WSL. The Gate is a bash script, and it calls Python 3.8 or newer as `python3` or `python`, whichever your machine has (first Windows run on record: 2026-09-03, Git Bash, worked once the interpreter fallback landed). PowerShell alone is not supported.

**Spec Kit versions this release is verified on.** Each line names the SpecAssay release it was observed on, because these are separate observations and not one standing claim:

- **1.0.4** on SpecAssay **v0.7.0**, 2026-12-01: install by catalog, Gate, mint, the honest refusal and its repair, run as all thirteen blocks of `ONBOARD.md` in order against the published bundle. Block 13 ends with a person opening a file in a browser. The project's owner made that look on 2026-11-28 on the file an earlier replay wrote, and the file this replay wrote differs from it only in the folder it names and the time it was written.
- **1.0.4**, the upgrade path, on SpecAssay **v0.5.1**, 2026-09-17: upgrade from a real published v0.5.0 (`docs/submission/test-evidence.md`). That one is a different thing to check and is not re-run on every release. <!-- specassay:provenance -->
- **0.14.0**, the declared floor, on SpecAssay **v0.5.1**, 2026-09-17: the bundle installs and the Gate runs. That version does not scaffold the settings file, so the Gate reports `config: MISSING` and continues on `config-template.yml` defaults. Re-observing it means installing Spec Kit 0.14.0, so the floor is re-checked by the manifests and CI rather than by this line. <!-- specassay:provenance -->
- **0.15.3.dev0** on SpecAssay **v0.4.13**, 2026-09-04: install by catalog and by direct download, Gate, mint, refusal, upgrade from v0.4.12. Not re-checked since. <!-- specassay:stale-ok the only observation of Spec Kit 0.15.3.dev0 there is; kept as the record of that trial rather than deleted -->

The manifests require `>=0.14.0,<2.0.0`.

## Install (catalog path)

<!-- @covers FR-DOCS-10 -->
<!-- @covers FR-COLD-10, AC-COLD-10b -->


From a Spec Kit project (`specify init` already done). The last of the four lines
is the one that brings the Gate: `specify preset add specassay` on its own installs
the templates only, and leaves them naming a check the project does not have. A
preset-only install says so from Spec Kit 1.0.4 on, <!-- specassay:pinned Spec Kit -->
which reads the extension dependency the preset declares, and names the command that
fixes it.

```bash
specify preset catalog add \
  https://raw.githubusercontent.com/rdryfoos/specassay/main/catalogs/presets.json \
  --name specassay --install-allowed

specify extension catalog add \
  https://raw.githubusercontent.com/rdryfoos/specassay/main/catalogs/extensions.json \
  --name specassay --install-allowed

specify bundle catalog add \
  https://raw.githubusercontent.com/rdryfoos/specassay/main/catalogs/bundles.json \
  --id specassay --policy install-allowed

specify bundle install specassay
```

`specify extension add` scaffolds `.specify/extensions/specassay-check/specassay-check-config.yml` from the bundled template. Whether `specify bundle install` (the path above) does depends on your Spec Kit: 0.14.0 does not and 1.0.4 does (both observed on SpecAssay v0.5.1, 2026-09-17), and 0.15.3.dev0 did not (observed on v0.4.13, 2026-09-04). The change landed in Spec Kit 1.0.3, github/spec-kit#4285. Either way you never have to check by hand: every Gate run prints its own state on its first lines, either <!-- specassay:stale-ok the record of what was true at v0.4.13; re-observing it would mean re-running on that release, which is not what the sentence claims -->

```text
  config: .specify/extensions/specassay-check/specassay-check-config.yml (from specassay-check-config.yml)
```

or, when the file is not there,

```text
  config: MISSING at .specify/extensions/specassay-check/specassay-check-config.yml (looked via specassay-check-config.yml)
          running on config-template.yml defaults for now (registry PRD.md, specs/**, src/**, tests/**)
          scaffold it once: cp .specify/extensions/specassay-check/config-template.yml .specify/extensions/specassay-check/specassay-check-config.yml
```

If it says MISSING, run that one `cp` command, then edit `registry`, `src_globs`, and `test_globs` in the new file for your repo.

Run Gate 2 locally (fast feedback):

```bash
bash .specify/extensions/specassay-check/scripts/check-traceability.sh
# writes trace-manifest.json; or via the agent command: /speckit.specassay-check.gate
```

**A fresh project is green with nothing to show for it.** With nothing minted, the registry has zero IDs, so the Gate has nothing to check and exits 0. It says so instead of pretending that green means something, and prints the two on-ramps to a first ID: greenfield (mint before writing the Spec Kit spec) and brownfield (mint one ID against a requirement in a doc you already have, no backfill). The next run after that first mint is an honest refusal, and clearing it is your first real thread. The full text is in the [extension README](./extensions/specassay-check/README.md#first-run-on-a-fresh-project).

**See a real refusal, before you have anything of your own to break.** A
fresh install has nothing minted yet, so there's nothing local to break on
purpose — trust the bundled example instead. This is a real Gate 2 emit,
not a hand-written sample: `examples/example-app` in this repo, with one
proof (`AC-SYNC-01`'s test) renamed so it stops matching:

```text
FAIL: silent gap: AC-SYNC-01 has no test and no open tracked-debt task
Wrote trace-manifest.v5beta.json (10 rows, schemaVersion 5, beta)
Wrote trace-manifest.json (10 rows) gate.ok=False
SpecAssay Check (Gate 2): FAILED
```

`trace-manifest.json` still gets written — the refusal is recorded, not
hidden. Loaded into [Loupe](https://loupe.dryfoos.com/app/), the same break
looks like this: the thread frays exactly at `AC-SYNC-01`, everything else
unaffected. (Load [`samples/sample-gap.trace-manifest.json`](samples/sample-gap.trace-manifest.json)
yourself via Loupe's **Load Manifest…** button to see it live.)

![Loupe showing a broken Golden Thread: one row reads GAP in red, the header reads "Golden Thread broken · 1 refusal"](docs/images/loupe-gap-example-app-20260818.png)
*`example-app · manifest 2026-08-10T03:02:29.081Z` (visible in Loupe's
header) — `samples/sample-gap.trace-manifest.json`, loaded live at
loupe.dryfoos.com/app on 2026-08-18.*

Once you've minted your own first ID and it's carried by real spec/task/code,
the same move — remove or rename its proof, rerun the Gate — is how you
verify the refusal actually works on *your* thread, not just the sample.
Passing doesn't mean nothing's wrong; it means nothing's *hidden*.

*This quickstart is `FR-DOCS-10` in this repo's own registry — see [`PRD.md`](./PRD.md).*

**Direct download path (no catalogs):** both URLs redirect to the newest release, so they never go stale.

```bash
specify extension add specassay-check \
  --from https://github.com/rdryfoos/specassay/releases/latest/download/specassay-check.zip
specify preset add \
  --from https://github.com/rdryfoos/specassay/releases/latest/download/specassay-preset.zip
```

The CLI asks once to confirm each URL install. These URLs are version-agnostic, so they follow the newest release. <!-- specassay:stale-ok a dated verification against the v0.5.1 assets, which is the release it was run on; the claim is about the URLs being version-agnostic, and re-running it is a receipt task, not a wording fix -->
Verified 2026-09-17 in a clean project against the published v0.5.1: both report v0.5.1, the extension install scaffolds the config, and the unversioned assets are byte-identical to their versioned twins (`docs/submission/test-evidence.md`).

**Dev path:**

```bash
specify preset add --dev /path/to/specassay/presets/specassay
specify extension add --dev /path/to/specassay/extensions/specassay-check
```

**Already running an older install?** [`docs/migration.md`](./docs/migration.md) — three real upgrade frictions, each tested against the real CLI, with the workaround that actually worked for each.

## Samples

| File                                                         | Role                                                         |
| ------------------------------------------------------------ | ------------------------------------------------------------ |
| [`samples/homesflow.trace-manifest.json`](./samples/homesflow.trace-manifest.json) | Real Gate 2 emit against HomesFlow (82 rows, 0 GAP); **Loupe's preview default**, served at loupe.dryfoos.com |
| [`samples/sample.trace-manifest.json`](./samples/sample.trace-manifest.json) | Clean synthetic `example-app` demo (`gate.ok`, 0 GAP); the shareable "shape" artifact and dev fallback |
| [`samples/sample-gap.trace-manifest.json`](./samples/sample-gap.trace-manifest.json) | The `example-app` demo with one AC gilted into a silent **GAP** (`gate.ok: false`); shows the refusal / broken-thread state |

Samples can be viewed in [Loupe](https://loupe.dryfoos.com/app) by uploading a local copy via Loupe's `Load Manifest...` button.

*Screenshots in this README are real, self-dating captures of the actual
tool on real data (family standard, 2026-08-19), never mockups — the
manifest timestamp visible in each one is the proof. When Loupe's UI or
the underlying sample changes enough to make a capture stale, recapturing
it is part of that change.*

![Loupe rendering the real HomesFlow emit: "Golden Thread intact", 82 rows, 67 proven, 10 tracked-debt, 5 backlog, 0 GAP](docs/images/loupe-proven-homesflow-20260818.png)
*`HomesFlow · manifest 2026-08-07T19:43:36.458Z` (visible in Loupe's
header) — Loupe's own default preview at loupe.dryfoos.com/app, captured
2026-08-18.*

See [`samples/README.md`](./samples/README.md). 

## What SpecAssay is not

- **Not a fork of Spec Kit**, and not a replacement: a bundle that overlays the stock workflow.
- **Not Thorsten Schlathölter's [`clew`](https://ariadne-thread.io)** (an inner-loop, code-anchored constructor). SpecAssay is complementary altitude (promotion and refusal on the outer loop) and cites `clew` as prior art.
- **Not a visualizer.** [Loupe](https://loupe.dryfoos.com/) (or any viewer) may read `trace-manifest.json`; viewers never mint IDs or re-scan the target.
- **Not agent kanban / human-approval lanes**, and not HomesFlow-specific paths (those stay in HomesFlow as a worked example).

## License

MIT. See [`LICENSE`](./LICENSE).
