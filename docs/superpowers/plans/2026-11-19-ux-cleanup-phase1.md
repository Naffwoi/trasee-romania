# UX Cleanup Phase 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Execution in this repo:** each task is implemented by Antigravity CLI (`agy-real -p … --model gemini-4-neon-high`) and reviewed by Claude Code before the next task starts. The implementer must NOT commit or push; the reviewer stages each accepted task (`git add -A`) so the next diff stays isolated.

**Goal:** Fix the Phase-1 problems found in the 2026-11-19 UX review: empty map until "Caută în zonă", clusters that need ~10 taps, confusing labels, the Salvamont "+"/"0-SALVAMONT" confusion, an unreachable SOS button in navigation, the bare exit dialog, silent off-trail detection, and the text-heavy trail action buttons.

**Architecture:** Small, independent changes in the Flutter app (`app/`) plus one SvelteKit endpoint change (`web/`). Logic that can be unit-tested is pulled into pure helpers under `app/lib/util/…`; UI changes stay in the existing screens. All new user-facing text goes into `app/lib/i18n/app_en.arb` (template) and `app/lib/i18n/app_ro.arb`, never `isRo ? … : …`.

**Tech Stack:** Flutter 3 / Dart, Riverpod, maplibre (Flutter), flutter_local_notifications; SvelteKit + supercluster + vitest.

**Spec:** Redesign canvas "Wanderer RO — redesign" (https://claude.ai/artifact/PGaYU3n2YXtcbUAj9rDvAN), boards "Diagnostic", "Glosar", "3 · Navigare", "4 · Termini tura?", "16 · Ai ieșit de pe traseu", "Abateri: cum e azi, ce propunem".

## Global Constraints

- Flutter app lives in `app/`; run Flutter commands from `app/`. Web lives in `web/`; run npm/vitest from `web/`.
- After any `.arb` edit run `flutter gen-l10n` from `app/` and keep the regenerated `lib/i18n/app_localizations*.dart` and `lib/i18n/untranslated_messages.json`.
- Only `app_en.arb` and `app_ro.arb` get new values; other locales fall back to English via the untranslated report.
- Romanian copy must be exactly as written in this plan (plain words, no jargon).
- Every task ends with `flutter analyze` (from `app/`) reporting no new errors, plus the task's own tests.
- Do not touch files outside each task's **Files** list unless a compile error forces it; say so in the summary.
- Do not commit, push, or bump versions.
- The national Salvamont number is `0725 826 668` (dial `+40725826668`).

---

### Task 1: Cluster bounding box from the server

**Files:**
- Modify: `web/src/routes/api/v1/search/trails/cluster/+server.ts` (the `normalizedSmallFeatures` map, ~lines 93-101)
- Test: `web/src/routes/api/v1/search/trails/cluster/server.test.ts`

**Interfaces:**
- Produces: every cluster feature (`properties.cluster === true`) carries numeric `bbox_w`, `bbox_s`, `bbox_e`, `bbox_n` (degrees) covering all its leaf trails. Scalars, not an array, because MapLibre `featuresAtPoint` may stringify array properties.

- [ ] **Step 1: Write the failing test** — append inside `describe("native map search", …)`:

```ts
    it("gives every cluster the bounding box of its trails", async () => {
        const multiSearch = vi.fn(async (_body: any) => ({ results: [
            { hits: [
                { id: "a", _geo: { lat: 47.0, lng: 7.0 }, bounding_box_diagonal: 10 },
                { id: "b", _geo: { lat: 47.2, lng: 7.6 }, bounding_box_diagonal: 10 },
            ], estimatedTotalHits: 2 },
        ] }));
        const event = {
            request: new Request("http://localhost/api/v1/search/trails/cluster", {
                method: "POST",
                body: JSON.stringify({ ...bounds, zoom: 5, q: "" }),
            }),
            locals: {
                user: { id: "user1" },
                ms: { multiSearch },
                pb: { filter: vi.fn(() => ""), collection: vi.fn(() => ({ getFullList: async () => [] })) },
            },
        } as unknown as RequestEvent;
        const result = await (await POST(event)).json();
        const cluster = result.features.find((f: any) => f.properties.cluster === true);
        expect(cluster).toBeDefined();
        expect(cluster.properties.bbox_w).toBeCloseTo(7.0);
        expect(cluster.properties.bbox_e).toBeCloseTo(7.6);
        expect(cluster.properties.bbox_s).toBeCloseTo(47.0);
        expect(cluster.properties.bbox_n).toBeCloseTo(47.2);
    });
```

- [ ] **Step 2: Run it, expect FAIL** — `cd web && npx vitest run src/routes/api/v1/search/trails/cluster/server.test.ts` → `bbox_w` is undefined.

- [ ] **Step 3: Implement** — in the `f.properties.cluster` branch:

```ts
            if (f.properties.cluster) {
                f.properties.point_count_abbreviated = abbreviateCount(f.properties.point_count);
                const leaves = index.getLeaves(f.properties.cluster_id, Infinity);
                let w = Infinity, s = Infinity, e = -Infinity, n = -Infinity;
                for (const leaf of leaves) {
                    const [lng, lat] = leaf.geometry.coordinates;
                    if (lng < w) w = lng;
                    if (lng > e) e = lng;
                    if (lat < s) s = lat;
                    if (lat > n) n = lat;
                }
                f.properties.bbox_w = w;
                f.properties.bbox_s = s;
                f.properties.bbox_e = e;
                f.properties.bbox_n = n;
            } else {
```

- [ ] **Step 4: Run, expect PASS** (both tests in the file).

---

### Task 2: One tap on a cluster frames the whole cluster

**Files:**
- Create: `app/lib/util/map/cluster_tap_target.dart`
- Test: `app/test/util/map/cluster_tap_target_test.dart`
- Modify: `app/lib/routes/map_screen.dart` (the `MapEventClick` cluster branch, ~lines 626-667)

**Interfaces:**
- Consumes: `bbox_w/s/e/n` from Task 1.
- Produces:

```dart
typedef ClusterBox = ({double west, double south, double east, double north});
ClusterBox? clusterBoxFromProperties(Map<Object?, Object?> props);
```

- [ ] **Step 1: Write the failing test** `app/test/util/map/cluster_tap_target_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/map/cluster_tap_target.dart';

void main() {
  test('reads a valid box from numeric properties', () {
    final box = clusterBoxFromProperties(
        {'bbox_w': 7.0, 'bbox_s': 47.0, 'bbox_e': 7.6, 'bbox_n': 47.2});
    expect(box, (west: 7.0, south: 47.0, east: 7.6, north: 47.2));
  });

  test('accepts ints and numeric strings', () {
    final box = clusterBoxFromProperties(
        {'bbox_w': 7, 'bbox_s': '47', 'bbox_e': '7.6', 'bbox_n': 47.2});
    expect(box, (west: 7.0, south: 47.0, east: 7.6, north: 47.2));
  });

  test('returns null when a side is missing', () {
    expect(clusterBoxFromProperties({'bbox_w': 7.0, 'bbox_s': 47.0}), isNull);
  });

  test('returns null when all trails share one point', () {
    expect(
        clusterBoxFromProperties(
            {'bbox_w': 7.0, 'bbox_s': 47.0, 'bbox_e': 7.0, 'bbox_n': 47.0}),
        isNull);
  });

  test('returns null for an inverted box', () {
    expect(
        clusterBoxFromProperties(
            {'bbox_w': 8.0, 'bbox_s': 47.0, 'bbox_e': 7.0, 'bbox_n': 47.2}),
        isNull);
  });
}
```

- [ ] **Step 2: Run, expect FAIL** — `cd app && flutter test test/util/map/cluster_tap_target_test.dart` (file missing).

- [ ] **Step 3: Implement** `app/lib/util/map/cluster_tap_target.dart`:

```dart
/// Bounding box of all trails inside a map cluster, as sent by
/// `POST /search/trails/cluster` (`bbox_w/s/e/n`, degrees).
typedef ClusterBox = ({double west, double south, double east, double north});

double? _num(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

/// The box to frame when a cluster is tapped, or null when the server sent
/// none or every trail sits on one point (caller then zooms in instead).
ClusterBox? clusterBoxFromProperties(Map<Object?, Object?> props) {
  final w = _num(props['bbox_w']);
  final s = _num(props['bbox_s']);
  final e = _num(props['bbox_e']);
  final n = _num(props['bbox_n']);
  if (w == null || s == null || e == null || n == null) return null;
  if (w > e || s > n) return null;
  if (w == e && s == n) return null;
  return (west: w, south: s, east: e, north: n);
}
```

- [ ] **Step 4: Run, expect PASS.**

- [ ] **Step 5: Wire it into `map_screen.dart`.** In the `clusterHits.isNotEmpty` branch read the first hit's properties (inspect the maplibre feature type in the existing code to get the properties map). If `clusterBoxFromProperties` returns a box, call

```dart
final media = MediaQuery.paddingOf(context);
controller.fitBoundsKeepingRotation(
  bounds: ml.LngLatBounds(
    longitudeWest: box.west, latitudeSouth: box.south,
    longitudeEast: box.east, latitudeNorth: box.north),
  padding: EdgeInsets.fromLTRB(48, media.top + 136, 48, media.bottom + 276),
  nativeDuration: const Duration(milliseconds: 500),
);
```

(check the actual `ml.LngLatBounds` constructor parameter names in `lib/routes/profile_trail_map_screen.dart:257` and match them). Otherwise keep the current fallback but zoom `currentZoom + 3`. Remove the `.then(…searchInBounds…)` block here; Task 3 makes camera-idle do the search.

- [ ] **Step 6:** `flutter analyze` clean for the touched files; `flutter test test/util/map/cluster_tap_target_test.dart` PASS.

---

### Task 3: Trails load by themselves; remove "Caută în această zonă"

**Files:**
- Modify: `app/lib/routes/map_screen.dart`

**Interfaces:**
- Produces: private method `void _searchVisibleRegion()` in `_MapScreenState` that runs `mapClusterSearchProvider(authorId: null, filterId: 'map').notifier.searchInBounds(bounds, zoom)` and `mapTrailSearchProvider(authorId: null, filterId: 'map').notifier.searchInBounds(bounds)` for the current visible region (both providers are already debounced).

- [ ] **Step 1:** Add `_searchVisibleRegion()` and replace every duplicated "getVisibleRegion → searchInBounds ×2" block in the file with a call to it (initial load, GPS center `.then`, `didUpdateWidget` `.then`, online-recovery path, cluster tap).
- [ ] **Step 2:** In `onMapEvent`, inside the existing `if (event is ml.MapEventCameraIdle)` block, call `_searchVisibleRegion()` after saving the camera.
- [ ] **Step 3:** Delete the "search this area" button (`ScaleTransition` + `FilledButton.icon` using `search_this_area`, ~lines 820-870), the `_searchAreaController` / `_searchAreaScale` fields, their init/dispose, and the `MapEventStartMoveCamera … apiGesture` branch that showed the button. Leave the `search_this_area` arb key in place.
- [ ] **Step 4:** `flutter analyze` clean; run `flutter test test/routes test/provider` and confirm no new failures compared with before the change (record the baseline first).
- [ ] **Step 5 (reviewer, simulator):** open the app, pan the map: the trail list and clusters refresh on their own, no button appears.

---

### Task 4: Plain-language labels (glossary)

**Files:**
- Modify: `app/lib/i18n/app_en.arb`, `app/lib/i18n/app_ro.arb` (+ regenerated `app_localizations*.dart`, `untranslated_messages.json`)
- Modify: `app/lib/components/navigation/group_sheet.dart`, `app/lib/routes/trail_source_select_screen.dart`, `app/lib/components/navigation/waze_report_sheet.dart`, `app/lib/routes/navigation_screen.dart`, `app/lib/components/trail/trail_environment_section.dart`, `app/lib/components/trail/trailhead_street_preview_strip.dart`

- [ ] **Step 1: Add arb keys** (EN in `app_en.arb` with `@key` descriptions, RO in `app_ro.arb`):

| key | en | ro |
|---|---|---|
| `group_sheet_title` | Go with friends | Mergi cu prietenii |
| `group_sheet_subtitle` | See each other on the map | Vă vedeți unii pe alții pe hartă |
| `group_tab_now` | Create group | Creează grup |
| `group_tab_plan` | Schedule a hike | Programează o tură |
| `group_code_share` (placeholder `code` String) | Group code: {code} | Codul grupului: {code} |
| `trail_source_group_title` | Go with friends | Mergi cu prietenii |
| `trail_source_group_body` | Create a group or join with a code. Works over Bluetooth without signal. | Creează un grup sau intră cu un cod. Merge și prin Bluetooth, fără semnal. |
| `report_take_photo` | Take a photo | Fă o poză |
| `report_photo_privacy` | The photo's location is removed automatically. | Locația din poză se șterge automat. |
| `nav_battery_saver` | Battery saver | Economisire baterie |
| `nav_group_short` | Group | Grup |
| `trail_weather_title` | Weather on the trail | Vremea pe traseu |
| `trail_access_title` | Getting to the start | Cum ajungi la start |

- [ ] **Step 2: Change existing RO values:** `elevation_gain` → `Urcare`; `summit_book` → `Jurnal`.
- [ ] **Step 3: Replace hardcoded strings** with the keys:
  - `group_sheet.dart`: `'Grup live pe traseu'` (~427) → `group_sheet_title`; its subtitle containing `GPS cooperativ` → `group_sheet_subtitle`; `'Grup Live Acum'` (~888) → `group_tab_now`; `'Planifică Tură'` (~893) → `group_tab_plan`; `'Cod grup live (inclusiv offline Bluetooth): $code'` (~926) → `group_code_share(code)`.
  - `trail_source_select_screen.dart` (~290-293): title/body → `trail_source_group_title` / `trail_source_group_body`.
  - `waze_report_sheet.dart` (~236): `'Cameră (Zero-EXIF)'` → `report_take_photo`; add one line of small text under the photo buttons with `report_photo_privacy`.
  - `navigation_screen.dart`: chip `'🔋 Mod Expediție'` → `nav_battery_saver` (drop the emoji, keep the battery icon if one exists or add `Icons.battery_saver`); `'Grup live'` (~4959) → `nav_group_short`.
  - `trail_environment_section.dart:67` → `trail_weather_title` (sentence case, not uppercase).
  - `trailhead_street_preview_strip.dart:58` → `trail_access_title` (sentence case).
- [ ] **Step 4:** `flutter gen-l10n`; `flutter analyze`; run any test that greps these strings: `grep -rln "Grup live\|Planifică Tură\|Zero-EXIF\|Mod Expediție" test` and update expectations to the new text.
- [ ] **Step 5:** `grep -rn "Grup live pe traseu\|Grup Live Acum\|Planifică Tură\|Zero-EXIF\|Mod Expediție\|GPS cooperativ" lib` returns nothing outside generated l10n files.

---

### Task 5: Salvamont card and map icon

**Files:**
- Modify: `app/lib/components/trail/trail_salvamont_card.dart`, `app/lib/components/map/salvamont_map_layer.dart`, arb files

- [ ] **Step 1: arb keys**

| key | en | ro |
|---|---|---|
| `salvamont_card_title` | Help nearby | Ajutor în zonă |
| `salvamont_nearest_base` (placeholders `name`, `distance`) | Salvamont {name} · {distance} from the trail | Salvamont {name} · la {distance} de traseu |
| `salvamont_call_national` | Call Salvamont · 0725 826 668 | Sună Salvamont · 0725 826 668 |
| `salvamont_more_numbers` (placeholder `count` int) | Other Salvamont numbers ({count}) | Alte numere Salvamont ({count}) |

- [ ] **Step 2:** In `trail_salvamont_card.dart` replace `'Acoperire Salvamont pe traseu'` (~106), the nearest-base line (~140), the `'0-SALVAMONT'` button label (~191, keep dialing `+40725826668`) and the `Dispecerate locale` toggle (~204) with these keys. Do not repeat the word "Salvamont" twice in one line.
- [ ] **Step 3:** In `salvamont_map_layer.dart:85` replace `Icons.add_rounded` for bases with `Icons.local_hospital_rounded` drawn in red `Color(0xFFC8261B)` on a white rounded-square background with a thin red border (refuges keep `Icons.night_shelter_rounded`). Keep marker size and tap behaviour.
- [ ] **Step 4:** gen-l10n, analyze, run `flutter test test/components` (no new failures vs baseline).

---

### Task 6: Navigation — "Termini tura?" sheet and reachable SOS

**Files:**
- Create: `app/lib/components/navigation/nav_exit_sheet.dart`
- Test: `app/test/components/navigation/nav_exit_sheet_test.dart`
- Modify: `app/lib/routes/navigation_screen.dart` (`_confirmExit` ~5276; right-hand controls column ~4940-5110; stack order ~5250-5262), arb files

**Interfaces:**
- Produces:

```dart
enum NavExitChoice { cont, saveTrack, exit }

Future<NavExitChoice?> showNavExitSheet(
  BuildContext context, {
  required bool canSave,
  required String summary, // e.g. "8,4 km · 4 h 12 · ↑ 980 m", may be empty
});
```

Keys: `nav-exit-save`, `nav-exit-discard`, `nav-exit-continue`.

- [ ] **Step 1: arb keys**

| key | en | ro |
|---|---|---|
| `nav_exit_title` | End your hike? | Termini tura? |
| `nav_exit_save` | Save hike | Salvează tura |
| `nav_exit_discard` | Exit without saving | Ieși fără să salvezi |
| `nav_exit_leave` | Exit navigation | Ieși din navigare |
| `nav_exit_continue` | Keep going | Continuă tura |

- [ ] **Step 2: Write the failing widget test**:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/components/navigation/nav_exit_sheet.dart';
import 'package:wanderer/i18n/app_localizations.dart';

Widget _host(void Function(BuildContext) onPressed) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      home: Builder(
        builder: (ctx) => TextButton(
            onPressed: () => onPressed(ctx), child: const Text('open')),
      ),
    );

void main() {
  testWidgets('with a track: save, discard and continue are offered',
      (tester) async {
    NavExitChoice? choice;
    await tester.pumpWidget(_host((ctx) async {
      choice = await showNavExitSheet(ctx, canSave: true, summary: '8,4 km');
    }));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Termini tura?'), findsOneWidget);
    expect(find.text('8,4 km'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav-exit-save')));
    await tester.pumpAndSettle();
    expect(choice, NavExitChoice.saveTrack);
  });

  testWidgets('without a track: the primary action just exits',
      (tester) async {
    NavExitChoice? choice;
    await tester.pumpWidget(_host((ctx) async {
      choice = await showNavExitSheet(ctx, canSave: false, summary: '');
    }));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nav-exit-save')), findsNothing);
    expect(find.text('Ieși din navigare'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav-exit-discard')));
    await tester.pumpAndSettle();
    expect(choice, NavExitChoice.exit);
  });

  testWidgets('continue returns cont', (tester) async {
    NavExitChoice? choice;
    await tester.pumpWidget(_host((ctx) async {
      choice = await showNavExitSheet(ctx, canSave: true, summary: '');
    }));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-exit-continue')));
    await tester.pumpAndSettle();
    expect(choice, NavExitChoice.cont);
  });
}
```

(adjust the `AppLocalizations` import path to the one other tests use).

- [ ] **Step 3: Run, expect FAIL.**
- [ ] **Step 4: Implement `nav_exit_sheet.dart`** with `showModalBottomSheet` (rounded top 24, drag handle, `SafeArea`): title (22, bold), optional summary line, then full-width buttons: if `canSave` a `FilledButton` `nav-exit-save` + an `OutlinedButton` `nav-exit-discard` with red text (`nav_exit_discard`); if not, `nav-exit-discard` is the `FilledButton` with `nav_exit_leave`; finally a `TextButton` `nav-exit-continue`. Buttons 54 px tall.
- [ ] **Step 5: Run, expect PASS.**
- [ ] **Step 6:** Replace the `AlertDialog` in `_confirmExit` with `showNavExitSheet(canSave: _hasSavableTrack(), summary: …)` built from the existing live stats (distance, moving time, ascent; use the formatters already used in the stats sheet). Map `NavExitChoice` onto the existing `_NavExitChoice` switch (or replace that enum). Keep the recording-mode wording via the same sheet.
- [ ] **Step 7: Reachable SOS / report buttons.** In the simulator the report (`nav-waze-report-btn`) and SOS (`nav-sos-btn`) buttons in the right-hand column do not react to taps while the stats sheet is present. Fix by rendering that controls column *after* `_buildStatsSheet` in the `Stack` (so it paints and hit-tests on top) and positioning its bottom just above the sheet's current top using the sheet-size notifier the screen already has; keep at most these buttons visible: compass, recenter, group, report, SOS. SOS keeps `nav-sos-btn` and becomes red (`Color(0xFFC8261B)`) with white "SOS".
- [ ] **Step 8:** analyze; run the new test and `flutter test test/routes/navigation_screen_*`.
- [ ] **Step 9 (reviewer, simulator):** start navigation; tap SOS with the sheet collapsed and half-open — the SOS dialog opens both times; tap X — the new sheet appears.

---

### Task 7: Off-trail alert (vibration + notification)

**Files:**
- Create: `app/lib/util/navigation/off_trail_alert_gate.dart`
- Test: `app/test/util/navigation/off_trail_alert_gate_test.dart`
- Create: `app/lib/services/nav_alert_notification_service.dart`
- Modify: `app/lib/routes/navigation_screen.dart` (where `effectiveOffTrail` is computed, ~1190-1230; the off-trail chip ~5940-5990), arb files

**Interfaces:**
- Produces:

```dart
enum OffTrailAlert { none, leftTrail, backOnTrail }

class OffTrailAlertGate {
  OffTrailAlertGate({Duration dwell, Duration snoozeLength});
  bool get isAlerting;
  void snooze(DateTime now);
  OffTrailAlert update({required bool isOffTrail, required DateTime now});
}
```

- [ ] **Step 1: Write the failing test**:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:wanderer/util/navigation/off_trail_alert_gate.dart';

void main() {
  final t0 = DateTime(2026, 11, 19, 10);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  test('no alert before 30 s off trail', () {
    final g = OffTrailAlertGate();
    expect(g.update(isOffTrail: true, now: at(0)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(29)), OffTrailAlert.none);
  });

  test('alerts once after 30 s', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0));
    expect(g.update(isOffTrail: true, now: at(30)), OffTrailAlert.leftTrail);
    expect(g.update(isOffTrail: true, now: at(60)), OffTrailAlert.none);
    expect(g.isAlerting, isTrue);
  });

  test('a short excursion resets the timer', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0));
    expect(g.update(isOffTrail: false, now: at(20)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(25)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(50)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(55)), OffTrailAlert.leftTrail);
  });

  test('back on trail is reported only after an alert', () {
    final g = OffTrailAlertGate();
    g.update(isOffTrail: true, now: at(0));
    g.update(isOffTrail: true, now: at(30));
    expect(g.update(isOffTrail: false, now: at(40)), OffTrailAlert.backOnTrail);
    expect(g.isAlerting, isFalse);
  });

  test('snooze silences alerts for 15 min', () {
    final g = OffTrailAlertGate();
    g.snooze(at(0));
    g.update(isOffTrail: true, now: at(1));
    expect(g.update(isOffTrail: true, now: at(120)), OffTrailAlert.none);
    expect(g.update(isOffTrail: true, now: at(15 * 60 + 1)),
        OffTrailAlert.leftTrail);
  });
}
```

- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement**:

```dart
/// Decides when "you left the trail" should interrupt the hiker.
/// The matcher already flags off-trail fixes; this adds a dwell time so a
/// few metres of GPS drift never buzz the phone, and a snooze for
/// deliberate detours (spring, hut, photo).
enum OffTrailAlert { none, leftTrail, backOnTrail }

class OffTrailAlertGate {
  OffTrailAlertGate({
    this.dwell = const Duration(seconds: 30),
    this.snoozeLength = const Duration(minutes: 15),
  });

  final Duration dwell;
  final Duration snoozeLength;

  DateTime? _offSince;
  DateTime? _snoozedUntil;
  bool _alerting = false;

  bool get isAlerting => _alerting;

  void snooze(DateTime now) {
    _snoozedUntil = now.add(snoozeLength);
    _alerting = false;
  }

  OffTrailAlert update({required bool isOffTrail, required DateTime now}) {
    if (!isOffTrail) {
      _offSince = null;
      if (_alerting) {
        _alerting = false;
        return OffTrailAlert.backOnTrail;
      }
      return OffTrailAlert.none;
    }
    _offSince ??= now;
    if (_alerting) return OffTrailAlert.none;
    final snoozed = _snoozedUntil;
    if (snoozed != null && now.isBefore(snoozed)) return OffTrailAlert.none;
    if (now.difference(_offSince!) >= dwell) {
      _alerting = true;
      return OffTrailAlert.leftTrail;
    }
    return OffTrailAlert.none;
  }
}
```

- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: arb keys**

| key | en | ro |
|---|---|---|
| `off_trail_title` | You left the trail | Ai ieșit de pe traseu |
| `off_trail_body` (placeholder `meters` int) | The trail is {meters} m away | Traseul e la {meters} m de tine |
| `off_trail_back` | You're back on the trail | Ești din nou pe traseu |
| `off_trail_snooze` | I know, I'm going this way | Știu, merg pe aici |

- [ ] **Step 6: Notification service** `nav_alert_notification_service.dart`, following `lib/services/download_notification_service.dart` (same plugin init pattern, Android channel `nav_alerts`, name "Alerte de navigare", importance high, iOS `presentAlert/presentSound: true`). Methods: `Future<void> showOffTrail({required String title, required String body})`, `Future<void> clearOffTrail()`. Use one fixed notification id.
- [ ] **Step 7: Wire in `navigation_screen.dart`:** hold one `OffTrailAlertGate`. Right after `effectiveOffTrail` is computed call `gate.update(isOffTrail: effectiveOffTrail, now: DateTime.now())` (before the far-preview early return). On `leftTrail`: `HapticFeedback.heavyImpact()` twice 300 ms apart, `showOffTrail(title: off_trail_title, body: off_trail_body(crossTrackMeters.round()))`. On `backOnTrail`: `HapticFeedback.lightImpact()`, `clearOffTrail()`, short `SnackBar` with `off_trail_back`. Next to the existing `Abatere · +X m` chip add a `TextButton` `off_trail_snooze` (key `offtrail-snooze-btn`) visible while off-trail that calls `gate.snooze(DateTime.now())` and `clearOffTrail()`.
- [ ] **Step 8:** analyze; run gate test and `flutter test test/routes/navigation_screen_*`.

---

### Task 8: Trail detail — icon-only action row, no header overlap

**Files:**
- Modify: `app/lib/routes/trail_detail_screen.dart` (action row ~230-360; header with date/back button), arb files only if a tooltip key is missing

- [ ] **Step 1:** Replace the row of `Expanded` text buttons (edit / download / group / navigate) with a centered row of round icon buttons: download (56 px, outlined), navigate (76 px, filled with `colorScheme.primary`, `Icons.navigation`), group (56 px, outlined, `Icons.group_outlined`). Each has a `tooltip` and `Semantics` label from existing l10n keys (`download`, `navigate`/`start_navigation`, `nav_group_short`). Keep the existing `onPressed` logic, loading spinner for download and `_isLaunching` for navigate. Move "edit" into the existing ⋮ menu in the app bar for trails the user owns.
- [ ] **Step 2:** Fix the header so the date line no longer renders under the back button (in the screenshot "noiembrie 2026" is clipped by the arrow): put the date under the title or give the header row left padding equal to the back button width.
- [ ] **Step 3:** analyze; run `flutter test test/routes/trail_detail_screen_retired_redirect_test.dart` and any test that finds these buttons by text (`grep -rln "trail_detail" test`), updating finders to keys/tooltips.
- [ ] **Step 4 (reviewer, simulator):** open a trail; three round buttons, the big arrow in the middle; header text not clipped.

---

## Out of scope for Phase 1 (separate plans)

- Bottom navigation with 4 tabs + raised "+" and merging Liste/Bibliotecă into "Salvate".
- Community feed, profile achievements, summit leaderboard, finish screen with photos/rating/confetti.
- 3D map mode, "Cu trenul" filter on Explorează, trail auto-naming, single duration estimate.
- Lock-screen Live Activity ("Finalizat! 00:00 · 0 m" bug) and SOS redesign with GSM relay card.
