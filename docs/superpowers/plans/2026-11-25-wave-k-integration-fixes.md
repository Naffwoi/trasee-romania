# Wave K — Fixes from the Waves F–J integration check — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax. **Tests first** for every behaviour change: write the test, see it fail for the reason the step predicts, then fix.
>
> **Execution in this repo:** Antigravity orchestrates; Claude Code verifies afterwards. The three streams below touch disjoint files and run **in parallel**.
>
> **Deviations are allowed** (a better fix, a plan error, a file outside the Ownership row that must change). Rules: never let two subagents edit the same file at once; keep tests-first; at the end write a **„Wave K — Deviations”** section at the bottom of this file: task ID, what you did instead, why, files touched. List skipped tasks and failing tests too.
>
> **Hard limits (no deviation):** nobody commits, pushes, deploys, runs `pod install`, touches `app/ios/Podfile.lock`, or sends an SOS to `trasee.skillfy.ro`.
>
> **Precondition:** Waves F, G, H, H.4, I and J are in the working tree on `feat/accounts` (uncommitted, HEAD `a522f128`). Line numbers were read on 2026-11-25; re-read each file before editing.

**Goal:** Turn the full suite green again after the Wave F–J integration: one real layout overflow on narrow phones (Wave J4 massif-pack row) and three TypeScript errors in a new web test. One optional cleanup.

**Architecture:** Local fixes only. No new features, no contract changes, no new user-facing strings.

**Tech Stack:** Flutter / Dart (app), SvelteKit 2 + Vitest + svelte-check (web).

**Spec:** Claude Code integration check of 2026-11-25 (results below). Where they differ, this file wins.

## Integration check results (2026-11-25, baseline)

| Check | Result |
|---|---|
| `go build` / `go vet` / `go test ./...` (db) | green |
| `flutter analyze` | 0 errors, 0 warnings, 138 infos |
| `flutter test` | 3847 passed, **2 failed** (`test/routes/sos_shared_state_test.dart`, both from task K-1) |
| `npm run check` (web) | **3 errors** in `trace_attributes.test.ts` (task K-2) |
| `vitest run` (web) | green except timing-sensitive `slope_aspect.test.ts` under parallel load (passes alone) |
| ARB `ro` vs `en` | 1174 / 1174 keys, none missing |
| Wiring | every new `app/lib` file is imported from a reachable screen; Go routes for highlights / trail-view match the app paths; `deploy/` proxies `/api/v1/live/*` |

## Global Constraints

- No new dependencies (app, web, db).
- No new ARB keys; reuse `massifPackDownloadButton` / `massifPackReadyBadge` as they are.
- Don't touch `app/lib/services/sos/**`, `app/lib/services/ble/**`.
- Baselines to keep after the wave: `flutter analyze` 0 errors / 0 warnings (infos must not grow); `flutter test` 0 failures; `npm run check` 0 errors / 0 warnings; vitest failures only the timing-sensitive `slope_aspect.test.ts` under parallel load; `go test ./...` green.

---

## Task triage

| Task | Stream | Severity | Complexity | Model tier | Estimate |
|---|---|---|---|---|---|
| K-1 Massif-pack row overflows on narrow phones | A | medium (visible UI bug) | S | mid | 25 min |
| K-2 `capturedBody` narrowed to `never` in web test | W | low (CI red) | S | light | 10 min |
| K-3 (optional) Remove `UnimplementedError` test hack from drop-pin sheet | A2 | info | S | mid | 20 min |

## Ownership

| Stream | Files |
|---|---|
| A | `app/lib/components/trail/page/trail_getting_there_card.dart`, new `app/test/components/trail/trail_getting_there_card_narrow_test.dart` |
| W | `web/src/routes/api/v1/valhalla/trace-attributes/trace_attributes.test.ts` |
| A2 | `app/lib/components/map/drop_pin_nearby_trails_sheet.dart`, `app/test/components/map/drop_pin_nearby_trails_sheet_test.dart` |

---

## K-1 — Massif-pack row overflows on narrow phones

**Problem.** In `app/lib/components/trail/page/trail_getting_there_card.dart` (~line 247) the Wave J4 row is
`Row[ Icon, SizedBox, Expanded(Text massif.name), SizedBox, <badge | OutlinedButton.icon> ]`.
The trailing badge/button has no flex, so its natural width („Descarcă masivul (123 MB)” + icon + padding) plus the fixed parts exceeds the card's inner width. On a 375×667 screen the inner width is 305–320 px and the Row overflows by 34–49 px. `Expanded` can shrink the name to zero but not below the trailing button's width. In production this shows the yellow/black overflow stripe on iPhone SE / small Androids, and gets worse with a larger system text size.

Failing today: `flutter test test/routes/sos_shared_state_test.dart`:
- `S2 - SOS button style and placement trail page: SOS is in the bottom action row, clear of the description 375x667`
- `S1 - shared SOS state on map and trail page trail page shows banner and failure from the same provider`

Both report `A RenderFlex overflowed by … pixels on the right`, created by `Row ← … ← TrailGettingThereCard`.

**Fix (recommended).** Put the action on its own line under the massif name instead of beside it:

```
Column(crossAxisAlignment: start)
  Row[ Icon(landscape), SizedBox(8), Expanded(Text massif.name, maxLines 1, ellipsis) ]
  SizedBox(height: 8)
  <badge | OutlinedButton.icon>   // unchanged widgets, same keys
```

Keep both widgets' `ValueKey('trail-massif-pack-btn')`, styles, callbacks, progress indicator and cancel behaviour exactly as they are. Also give the button label `maxLines: 1, overflow: TextOverflow.ellipsis` and wrap the badge's inner `Text` in `Flexible`, so even the stacked layout can't overflow on a 320 px phone at text scale 1.3.

(Alternative if the design must stay one line: wrap the trailing widget in `Flexible` and ellipsize its label. Not recommended: the MB size gets cut off first, and that's the useful part.)

- [ ] **Step 1 — test first.** Create `app/test/components/trail/trail_getting_there_card_narrow_test.dart`. Pump `TrailGettingThereCard` (reuse the provider overrides / fixtures from `sos_shared_state_test.dart` or the card's existing tests) with a massif that has a long name (e.g. „Munții Făgăraș — creasta principală”) and a non-null `massifEstimate`, for both states (not downloaded → button; ready → badge). Test it at three sizes:
  - `Size(320, 568)` with `MediaQuery(textScaler: TextScaler.linear(1.3))`
  - `Size(375, 667)`
  - `Size(430, 932)`

  Assert `tester.takeException()` is `null` and `find.byKey(const ValueKey('trail-massif-pack-btn'))` is found and hit-testable (`tester.tap` doesn't warn). Run it and see it **fail with the RenderFlex overflow**.
- [ ] **Step 2 — fix.** Apply the layout change above.
- [ ] **Step 3 — verify.** `cd app && flutter test test/components/trail/trail_getting_there_card_narrow_test.dart test/routes/sos_shared_state_test.dart` → all green. Then the full `flutter test` → 0 failures. `flutter analyze` → no new infos in this file.

---

## K-2 — `capturedBody` narrowed to `never` in the trace-attributes test

**Problem.** `web/src/routes/api/v1/valhalla/trace-attributes/trace_attributes.test.ts` declares
`let capturedBody: Record<string, unknown> | null = null;` and assigns it only inside the `vi.fn` callback. TypeScript's control-flow analysis doesn't see assignments inside closures, so after the `await POST(event)` it narrows `capturedBody` to `null`, and `capturedBody?.costing` becomes a property access on `never`. Result: `npm run check` reports 3 errors (lines ~144, ~145, ~166); the tests themselves pass.

**Fix.** Stop relying on the closure-assigned variable. Read the body from the mock instead, in all three tests that use the pattern (~lines 62, 126, 152):

```ts
const init = fetchMock.mock.calls[0]?.[1] as RequestInit | undefined;
const capturedBody = JSON.parse(String(init?.body)) as Record<string, unknown>;
```

(type `fetchMock` as `vi.fn<typeof fetch>(…)` so `mock.calls[0][1]` is typed). Assertions stay identical.

- [ ] **Step 1.** `cd web && npm run check` → confirm the 3 errors in this file.
- [ ] **Step 2.** Apply the change to the three tests (including the one at ~line 62 that doesn't error today, for consistency).
- [ ] **Step 3.** `npm run check` → 0 errors / 0 warnings; `npx vitest run src/routes/api/v1/valhalla/trace-attributes` → green.

---

## K-3 (optional) — Remove the `UnimplementedError` test hack from the drop-pin sheet

**Problem.** `app/lib/components/map/drop_pin_nearby_trails_sheet.dart` (~lines 240–266) wraps `ref.watch(trailLibraryProvider)` and `ref.watch(unitProvider)` in `try/catch` and swallows errors whose **text** contains `UnimplementedError`. This exists only so widget tests can pump the sheet without overriding those providers. Production code shouldn't hide provider failures based on an error string.

**Fix.**
- [ ] **Step 1.** In `app/test/components/map/drop_pin_nearby_trails_sheet_test.dart`, override `trailLibraryProvider` and `unitProvider` explicitly in every `ProviderScope` (empty list / `'metric'` where the test doesn't care). Tests must still pass with the hack in place.
- [ ] **Step 2.** Replace both `try/catch` blocks with plain `ref.watch(...)`.
- [ ] **Step 3.** `flutter test test/components/map/` → green; full `flutter test` → 0 failures. Grep `rg "contains\('UnimplementedError'\)" app/lib` → no hits.

Skip K-3 if it would touch any file beyond the two in its Ownership row; record that under Deviations.

---

## Final verification (Antigravity, before handing back)

- [ ] `cd app && flutter analyze` → 0 errors, 0 warnings, ≤ 138 infos.
- [ ] `cd app && flutter test` → 0 failures.
- [ ] `cd web && npm run check` → 0 errors, 0 warnings.
- [ ] `cd web && npx vitest run` → only the known timing-sensitive `slope_aspect.test.ts` may fail under load (must pass when run alone).
- [ ] `cd db && go test ./...` → green (untouched, sanity only).
- [ ] Write the **„Wave K — Deviations”** section below.

## Wave K — Deviations

None. All three tasks (K-1, K-2, K-3) were implemented as specified within their Ownership files:

- **K-1:** Stacked the massif-pack action below the massif name row in `app/lib/components/trail/page/trail_getting_there_card.dart`, added `Flexible` + `maxLines: 1, overflow: TextOverflow.ellipsis` on the ready badge text and `maxLines: 1, overflow: TextOverflow.ellipsis` on the download button label, and added `app/test/components/trail/trail_getting_there_card_narrow_test.dart` (6 tests covering `320x568` at `textScale 1.3`, `375x667`, and `430x932` for both states).
- **K-2:** Replaced closure-assigned `capturedBody` with `fetchMock.mock.calls[0]?.[1]` in all three tests in `web/src/routes/api/v1/valhalla/trace-attributes/trace_attributes.test.ts` using `vi.fn<typeof fetch>(...)`.
- **K-3:** Removed both `UnimplementedError` `try/catch` fallbacks in `app/lib/components/map/drop_pin_nearby_trails_sheet.dart` (`app/test/components/map/drop_pin_nearby_trails_sheet_test.dart` already overrode `trailLibraryProvider` and `unitProvider` in all `ProviderScope`s, so no test edits were needed). Note: `app/lib/components/trail/page/trail_stats_row.dart:386` still has a separate `UnimplementedError` catch outside K-3's ownership.
