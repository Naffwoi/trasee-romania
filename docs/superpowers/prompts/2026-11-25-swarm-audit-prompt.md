# Wave L — Full hard audit with [swarm] (simplify, dead code, redundancy, optimisation, suggestions) — Plan for Antigravity

> **Run with [swarm].** This is a **read-only audit**. The swarm writes reports only; nobody edits source code. The findings become a fix plan later (written by Claude Code after verification).
>
> **Hard limits (no deviation):** do not edit, format, delete or generate any file outside `docs/superpowers/audits/2026-11-25-swarm/`. No commit, push, deploy, `pod install`, `flutter pub get/upgrade`, `npm install`, `go get`, `go mod tidy`, `build_runner`, `gen-l10n`, migrations, docker, or any request to `trasee.skillfy.ro`. At the end, `git status --porcelain` must show **only** new files under `docs/superpowers/audits/2026-11-25-swarm/` compared to the start (record both outputs in the report).
>
> **Precondition:** working tree on `feat/accounts`, HEAD `a522f128`, with Waves F–J (and possibly Wave K) **uncommitted**. Audit the working tree as it is. Line numbers move; always cite what you read today.

---

## 0. Why this audit is built the way it is

The previous external audit (`docs/superpowers/audits/2026-11-23-external-audit.md`) was checked line by line in `docs/superpowers/audits/2026-11-23-external-audit-verification.md`. Read that verification first. Its lessons are the rules of this audit:

- The **facts were mostly right, but severity was inflated systematically**: 19 findings marked „critical”, realistically none.
- Findings **ignored protections that already existed**: middleware, per-device rate limits, rehydration from the DB, PocketBase `listRule`.
- Some cited **the wrong file** or described **an exploit path that can't be reached**.

So this audit must be **hard on the code, strict on evidence**. Being harsh means finding real waste and real risk, not using strong words. A finding without proof is worth less than no finding at all.

## 1. Scope and size

| Area | Hand-written size (approx.) | Notes |
|---|---|---|
| `app/lib` (Flutter) | ~185k lines + ~70k generated l10n | Grew ~90k lines in the last week (Waves F–J, mostly uncommitted). `routes/navigation_screen.dart` = 6102 lines. |
| `web/src` (SvelteKit) | ~130k lines | `navigate/+page.svelte` 3116, `trail/edit/[id]/+page.svelte` 2720, `live_client.ts` 1854, `off_trail_router.ts` 1823 |
| `db` (Go / PocketBase) | ~158k lines incl. tests | `routes/trail_live.go` 2238 |
| `scripts` (Python) | ~8k lines | |
| CI, `deploy/`, `Makefile` | small | |

**Exclude** from findings (you may read them for context): `*.g.dart`, `*.freezed.dart`, `app/lib/i18n/app_localizations*.dart`, `app/lib/objectbox.g.dart`, `web/src/lib/vendor/**`, `db/migrations/1742167087_collections_snapshot.go`, `node_modules`, `build`, `.dart_tool`, `graphify-out`.

**Read for intent, never trust as proof:** `docs/superpowers/plans/2026-11-2{1,3,4}-*.md` and their folders (Waves F–J contracts and owner decisions `DI-*`, `DJ-*`), `docs/superpowers/plans/2026-11-23-wave-g-audit-simplify.md` (the previous simplify audit), `docs/superpowers/plans/2026-11-25-wave-k-integration-fixes.md`.

## 2. What to look for (the six lenses)

Every finding belongs to exactly one lens.

### L1 — Dead code
Unused files, classes, functions, providers, parameters, enum values, ARB keys, CSS classes, Go handlers and helpers, Python functions, feature flags that are always on or always off, unreachable branches, commented-out code blocks, test-only production code.

**Proof required (all of these, quoted in the finding):**
1. Search the symbol in **every** place it could be referenced:
   - Dart: `app/lib`, `app/test`, `app/integration_test`. Generated files count as callers: a `@riverpod` function named `fooBar` is used through `fooBarProvider`; Freezed and json_serializable use `fromJson`/`toJson`.
   - Strings: router paths, `MethodChannel` and `EventChannel` method names, matching Kotlin/Swift code in `app/android/**` and `app/ios/Runner/**`, JSON keys, ObjectBox entities, `pubspec.yaml` assets.
   - Web: SvelteKit file-based routes (`+page`, `+server`, `+layout` are entry points), `$lib` / `#lib` imports, dynamic `import()`, `svelte:component`, string-keyed i18n.
   - Go: routes registered in `db/routes/*`, hook and `OnServe` registrations, `init()`, migrations (**migrations are never dead**), the plugin SDK in `plugins/`, reflection or `json` tags.
   - Python: `if __name__ == "__main__"`, CLI flags, `Makefile` and CI calls.
2. State the exact command and its output, e.g. `rg -n "\bFooBar\b" app web db plugins scripts` → only its own definition.
3. Classify as one of:
   - **dead**: no reference at all
   - **test-only**: only tests reference it
   - **write-only**: stored or computed, never read
   - **flag-dead**: behind a constant flag

   Test-only is **not** dead. Report it separately and say whether the test is still valuable.

If the repo already has `dart_code_metrics`, `deadcode`, `staticcheck`, `knip` or `ts-prune`, use them. **Do not install anything.** If none exists, use the search method above and say so.

### L2 — Redundant structures and duplication
- The same concept implemented more than once in one language. Known suspicious families to **verify, not assume**:
  - geo distance (`6371` appears in 17 Dart, 7 TS and 3 Go files)
  - atomic file writes (`.rename(` appears in 15 Dart files)
  - altitude filtering: `baro_altitude_filter`, `weighted_gps_altitude_filter`, EWMA logic elsewhere
  - track smoothing and fusion: `step_kalman_filter`, `lookahead_trail_smoother`, `cooperative_gps_fusion`
  - detectors that each re-walk the route per fix: off-trail, alternate route, wrong direction, return to start, climb segments
  - preference stores: `SmartOutdoorPrefsStore` vs ObjectBox settings vs SharedPreferences
  - weather services and caches
  - offline download paths (regions, massif packs, archives)
- The same rule implemented in Dart, TS and Go with **different thresholds**. Quote both values.
- Parallel state: the same fact held in two providers, in a provider and a widget field, or in a store and a cache, which can go out of sync. Show the write paths of both copies.
- Wrapper layers that only forward calls.

**Proof required:** quote both (or all) implementations with file:line, and say exactly what differs, including small differences, because those are often the real bugs. Name the one that should stay and why.

### L3 — Simplify (the `/simplify` rubric: reuse, simplification, altitude)
- Logic re-implemented instead of calling an existing helper. Name the helper and its file:line.
- God files and classes. For the **15 largest hand-written files**, propose concrete split seams: which lines and responsibilities move where, and what the new file is called. Don't say „split this file” without the seams.
- Derivable state that is stored; deep nesting; nested ternaries; boolean parameters that should be enums; copy-paste blocks with small variations.
- **Altitude:** symptom patches layered on shared code; the same field bug patched separately in app, web and backend; special cases that signal the mechanism is wrong.
- Layering violations: services importing widgets, utilities returning localized strings, screens doing persistence.

### L4 — Optimisation (battery, CPU, memory, network, startup, bundle)
- Work per GPS fix that is O(track length) or O(members × track), or repeated several times per fix. **Count** the detectors and listeners attached to one fix in `navigation_screen.dart` and `nav_fix_pipeline.dart`, and list them.
- UI-isolate blocking: large JSON decode, file I/O, A*/grid search, image decode.
- Startup: everything awaited before the first frame in `app/lib/main.dart`; sequential awaits that could run in parallel.
- Map: sources or layers re-added instead of `setData`; style re-parsed; per-frame handlers.
- Unbounded growth: lists, caches, maps, timers, and Go in-memory stores without TTL.
- Network: N+1 requests, sequential independent requests, polling where SSE exists, missing caching.
- Go hot paths: allocation in loops, missing indexes for filters used on hot routes, lock contention in `db/services/live`.
- Web bundle: heavy imports used only for types; modules that should be lazy.

**Rule:** don't invent numbers. Say „O(n) per fix with n = route points (≈ 5–20k for a long trail)”, not „uses 40% CPU”. Give a number only if you measured it with a command you can show.

### L5 — Robustness smells exposed by the above
Only where an L1–L4 finding reveals a correctness risk: two copies that disagree, a dead branch that was supposed to run, a race between duplicated state. **Do not** re-audit security or SOS from scratch; that was done on 2026-11-23 and fixed in Waves H/H.4. If you think a fixed issue is back, quote the current code.

### L6 — Suggestions (brainstorm, clearly separated)
Ideas, not defects:
- what to delete outright (features, flags, dependencies whose cost exceeds their value)
- where one source of truth would remove a whole class of bugs
- shared golden test vectors across Dart, TS and Go
- lint rules or CI checks that would stop these findings from coming back

Each suggestion needs: what, why (link to finding IDs), gain, cost, risk, and a first small step.

## 3. Do NOT report (known decisions)

These are deliberate. Report one only if the code **contradicts** the decision.
- `GatedHealthSyncService` is a stub by design (`DI-15`).
- `SmartOutdoorPrefsStore` exists to avoid ObjectBox schema churn (Wave J §1.5). You may still report duplication *inside* it or overlap with other stores.
- SOS/BLE code is deliberately separate from navigation; SOS lock-screen flags are deliberately isolated from `wakeForTurns`.
- Dart ↔ TS ports of the same algorithm (off-trail router, peak finder, slope/aspect, ETA) are deliberate, because web and app both need them. Report **drift** between them, not their existence.
- `flutter_tts` and `fake_async` dependencies (Wave I / H.4).
- Migrations are never dead code.
- Style-only `flutter analyze` infos. Mention the count once; don't list them.

## 4. Swarm layout

Use one **orchestrator** and three phases. Finders and verifiers must be **different agents**. A verifier must not see the finder's reasoning, only the claim and the citation.

### Phase 0 — Baseline (orchestrator, before any agent starts)
Run these and store the outputs in `00-baseline.md`:
- `git status --porcelain | wc -l`
- `git rev-parse HEAD`
- `cd app && flutter analyze` (counts only)
- `cd web && npm run check` (summary line)
- `cd db && go vet ./...`
- `staticcheck ./...` **only if already installed**
- `wc -l` for the top 30 hand-written files per package

Do **not** run the full test suites; they don't help this audit and take ~15 minutes.

### Phase 1 — Finders (parallel)
One agent per area. Each applies **all six lenses** to its area only, and writes `10-finder-<area>.md`.

| Agent | Area (files it owns) |
|---|---|
| F-NAV | `app/lib/routes/navigation_screen.dart`, `app/lib/services/navigation/**`, `app/lib/util/navigation/**`, `app/lib/components/navigation/**` (except `sos_*`, `my_sos_overlay.dart`) |
| F-PLAN | `app/lib/routes/route_planner_screen.dart`, `multi_day_planner_screen.dart`, `trip_assistant_screen.dart`, `app/lib/components/route_planner/**`, `app/lib/util/route/**`, `app/lib/provider/route_anchor_provider.dart` |
| F-TRAIL | `app/lib/components/trail/**`, `app/lib/routes/trail_*`, `tour_done_screen.dart`, `app/lib/components/tour/**`, `app/lib/util/trail/**`, `app/lib/util/tour/**`, highlights/weather/seasonality services |
| F-MAP | `app/lib/routes/map_screen.dart`, `app/lib/components/map/**`, `app/lib/components/base/**`, `app/lib/util/map/**`, tile proxy, offline downloads, massif packs |
| F-CORE | `app/lib/main.dart`, `app/lib/provider/**` (except route anchor), `app/lib/store/**`, `app/lib/services/**` (except navigation, sos, ble), `app/lib/util/**` (rest), `app/lib/theme/**`, remaining `app/lib/routes/**`, ARB usage |
| F-SAFE | `app/lib/services/sos/**`, `app/lib/services/ble/**`, SOS components, `incoming_sos_screen.dart`, the native plugins (`MainActivity.kt`, `MountainMotionPlugin.kt/.swift`, `AppDelegate.swift`). **L1–L4 only**; robustness only via L5. |
| F-WEB | `web/src/**` (except `lib/vendor`) |
| F-GO | `db/**` (except the snapshot migration), `plugins/**` |
| F-OPS | `scripts/**`, `.github/workflows/**`, `Makefile`, `deploy/**`, `docker-compose.yml`, `app/pubspec.yaml`, `web/package.json`, `db/go.mod` (unused or duplicate dependencies) |
| X-DUP | **Cross-cutting.** Duplication and drift across Dart / TS / Go / Python for the families in L2, plus thresholds shared by app and web (off-trail distance, ETA speeds, stationary detection, SOS timeouts). Reads anywhere, owns no area. |
| X-DEAD | **Cross-cutting.** A global dead-code sweep: every **public** top-level symbol declared in the files that are new or modified in `git status`, checked with the L1 proof rules. Writes a table: symbol → references → class. |

Rules for every finder:
- **Hard cap of 40 findings per agent.** Rank by value and drop the weakest. Depth beats count.
- Every finding uses the **Finding schema** (§5). An entry missing a verbatim quote or a proof command is invalid and the orchestrator discards it.
- Before writing a finding, look for **existing protections or callers** that make it moot: guards, middleware, `dispose`, caps, TTLs, tests. Write what you checked in `checked:`.
- If you are less than sure, set `confidence: speculative`. Don't upgrade wording to compensate.

### Phase 2 — Adversarial verification (parallel)
The orchestrator collects all findings, removes exact duplicates, and splits them into batches of ~15. Each batch goes to a **fresh verifier agent** with this brief:

> „Your job is to **refute** each finding. For each one:
> (1) open the file and check that the quote exists verbatim at or near the cited line, since line drift up to ±30 is fine;
> (2) re-run the proof command and compare the output;
> (3) look for a caller, a guard or a protection the finder missed;
> (4) re-grade severity with the rubric in §6.
>
> Verdict: `CONFIRMED`, `PARTLY` (say which part is wrong), or `REJECTED` (say why). Default to `REJECTED` if you can't reproduce the evidence.”

Verifiers write `20-verify-<batch>.md`. A finding whose quote doesn't exist in the file is `REJECTED` automatically, with no discussion.

### Phase 3 — Synthesis (orchestrator)
Only `CONFIRMED` and `PARTLY` findings go into the final report, with the severity the verifier gave. `PARTLY` findings are rewritten to drop the wrong part. Merge findings that describe the same root cause (keep all citations). Then write `99-report.md` (§7).

## 5. Finding schema (mandatory)

```yaml
id: NAV-07                       # area prefix + number
lens: L2                         # L1..L6
title: <one plain sentence>
where:
  - app/lib/util/navigation/foo.dart:120-148
  - web/src/lib/navigation/foo.ts:88-110
quote: |                         # verbatim, ≤ 12 lines per location, copied from the file
  ...
proof:                           # commands you ran + the relevant output lines
  - cmd: rg -n "\bfooBar\b" app web db
    out: "app/lib/util/navigation/foo.dart:120: double fooBar(...)"
checked: <protections, callers, tests you looked for and what you found>
cost: <concrete: what breaks / what is wasted / when; complexity with n defined>
fix: <specific change; name the helper/file to keep; what to delete>
effort: S | M | L                # S < 1h, M < 1 day, L > 1 day
severity: high | medium | low | info   # per §6, never "critical" unless §6 allows it
confidence: verified | likely | speculative
uncommitted: yes | no            # is the file new/modified in git status
```

**Banned in findings:**
- „could potentially”, „may lead to issues”, „best practice”, „consider refactoring” without a concrete seam
- percentages or timings not measured
- „unused” without the search output
- „duplicate” without both quotes
- recommending a new dependency
- recommending a rewrite of a whole module
- anything about code you didn't open

## 6. Severity rubric (calibrated, use it literally)

| Severity | Only when |
|---|---|
| **critical** | You can show a concrete path, with quotes at every step, where **an SOS is lost or not delivered, or a hiker gets a wrong safety instruction**, and no existing guard stops it. Expect 0. |
| **high** | A **verified** behaviour bug a user will hit in normal use, caused by duplication or drift (two copies disagree), dead code that was meant to run, or work per GPS fix that grows with track length on long hikes. |
| **medium** | Real waste or risk with a concrete trigger: redundant state that can desync, a measurable startup or bundle cost, a god file blocking safe change, duplicated logic in 3+ places. |
| **low** | Dead code, small duplication, simplification with a clear gain. |
| **info** | Suggestions (L6), style, tidy-ups. |

If the rubric and your instinct disagree, follow the rubric and explain in `cost`.

## 7. Final report — `docs/superpowers/audits/2026-11-25-swarm/99-report.md`

Write the report **in Romanian, in plain language**: the owner is not a programmer. Keep code identifiers and file paths in English. Structure:

1. **Rezumat** (≤ 15 lines): overall verdict; the 5 most valuable fixes; how much code could realistically be deleted (sum of verified L1 + L2 removals, in lines, with how you counted).
2. **Ce am rulat:** the baseline commands, the agent list, finding counts per phase (found → confirmed / partly / rejected per agent). The rejection rate must be visible.
3. **Tabelul constatărilor** confirmate, sorted by severity, then value: ID, lens, severity, file:line, problem (one line), fix (one line), effort, confidence, uncommitted.
4. **Cod mort:** the X-DEAD table plus the L1 findings: symbol, file, class (dead / test-only / write-only / flag-dead), lines removable.
5. **Harta duplicărilor:** concept → every implementation (file:line) → what differs → which one to keep.
6. **Cele 15 fișiere mari:** for each, the concrete split seams.
7. **Optimizări:** L4 findings grouped as battery / startup / memory / network / bundle, each with its complexity statement.
8. **Sugestii (L6),** separate from defects.
9. **Plan de lucru propus:** waves ordered by value / risk. Each wave has streams that touch **disjoint files** so they can run in parallel, and names the tests each stream must add first. The deletion wave goes first: it shrinks every later wave.
10. **Respinse:** one line per rejected finding with the reason. This keeps the audit honest.
11. **Întrebări pentru owner:** product decisions you must not make yourself, e.g. „delete feature X?”.
12. **Final `git status --porcelain`** compared to the start.

## 8. Done when

- [ ] `00-baseline.md`, one `10-finder-*.md` per agent, the `20-verify-*.md` files and `99-report.md` exist in `docs/superpowers/audits/2026-11-25-swarm/`.
- [ ] Every finding in `99-report.md` has a verifier verdict, a verbatim quote and a proof.
- [ ] No source file changed (the final `git status` proves it).
- [ ] The rejected list is present, even if it is short.

Claude Code will then re-verify a sample of the confirmed findings and turn them into an implementation plan.
