# Sub-Val I2 — Design Outdoor, Fix Error Color, HUD & Profile Interactive

> **Precondiții:** Sub-Val `I1` trecut + [`00-contracts-and-decisions.md`](./00-contracts-and-decisions.md) (`DI-8..DI-10`, `CI-8`). Rulează **Step 0 (I2)** mai întâi pe un singur fir, apoi execută `I2-1` (temă/tokens) înainte de `I2-2 .. I2-5` (care pot rula în paralel pe fișiere disjuncte).

---

## Step 0 (I2) — ARB Lot I2 (Secvențial, Primul)

**Fișiere deținute:**
- `app/lib/i18n/app_en.arb`
- `app/lib/i18n/app_ro.arb`

**Specificație:** Adaugă toate cele 20 de chei din **Lot Step 0 — Sub-Val I2** (`sunModeToggleLabel` .. `exploreShowResultsCount`) și rulează:
```bash
cd app && flutter gen-l10n
```

---

## Task `I2-1`: `OutdoorTokens`, Sun Mode & Fix `app/lib/theme/theme.dart:23`

**Scop:** În lumina directă a muntelui (altitudine > 1500m, zăpadă/stâncă), griurile pastel și erorile palide devin imposibil de citit. Rezolvăm bug-ul real din `app/lib/theme/theme.dart:23` (`colorScheme.error = Color(0xFFFEF2F2)`), definim `OutdoorTokens` (`ThemeExtension`) cu trei variante calibrate (`light`, `dark`, `sunMode`) și forțăm `tabularFigures` pe toate cifrele de telemetrie.

**Fișiere deținute:**
- `app/lib/theme/outdoor_tokens.dart` *(nou)*
- `app/lib/theme/colors.dart` (verificat `1-19`)
- `app/lib/theme/theme.dart` (verificat `1-98`, **BUG la `:23`**)
- `app/lib/routes/settings_appearance_screen.dart`
- `app/test/theme/outdoor_tokens_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/theme/outdoor_tokens_test.dart`:
1. **Verificare contrast `colorScheme.error` (WCAG >= 4.5:1):** pe `lightTheme` (fix `:23`), raportul de contrast relativ între `colorScheme.error` (`#B91C1C`) și `colorScheme.surface` (`#FFFFFF`) este `>= 4.5` (real `~6.47:1`), iar între `colorScheme.error` și `colorScheme.onError` (`#FFFFFF`) este `>= 4.5`. Pe `darkTheme`, `error` (`#F87171`) vs `backgroundDark` (`#12141C`) este `>= 4.5`.
2. **Verificare `OutdoorTokens.sunMode`:** pe `sunMode`, contrastul dintre `inkPrimary` (`#000000`) și `canvas` (`#FFFFFF`) e `21:1`, `hairlineBorder` este opac (`#1F2937` în loc de gri translucid), iar `statusSafe`, `statusWarning`, `statusDanger` au contrast `>= 4.5:1` pe `surfaceCard`.
3. **ThemeExtension present:** `Theme.of(context).extension<OutdoorTokens>()` este non-null în `lightTheme`, `darkTheme` și `sunTheme`.

### Pași exacți de implementare
1. **Repară `app/lib/theme/theme.dart:23`:**
   - În `lightTheme` (`colorScheme`): schimbă `error: const Color(0xFFFEF2F2)` -> `error: const Color(0xFFB91C1C)`, `onError: Colors.white`, `errorContainer: const Color(0xFFFEF2F2)`, `onErrorContainer: const Color(0xFF7F1D1D)`.
   - În `darkTheme` (`colorScheme`): verifică `error: const Color(0xFFF87171)`, `onError: const Color(0xFF450A0A)`, `errorContainer: const Color(0xFF7F1D1D)`, `onErrorContainer: const Color(0xFFFEE2E2)`.
2. **Creează `OutdoorTokens`** (`app/lib/theme/outdoor_tokens.dart`) cu 3 factory-uri statice:
   - `OutdoorTokens.light()`: `actionPrimary = Color(0xFF155E34)` (verde brad contrast > 7:1 pe alb), `statusSafe = Color(0xFF15803D)`, `statusWarning = Color(0xFFB45309)`, `statusDanger = Color(0xFFB91C1C)`, `statusInfo = Color(0xFF0369A1)`, `canvas = Colors.white`, `surfaceCard = Color(0xFFF8FAFC)`, `inkPrimary = Color(0xFF0F172A)`, `inkSecondary = Color(0xFF475569)`, `hairlineBorder = Color(0xFFCBD5E1)`.
   - `OutdoorTokens.dark()`: `canvas = Color(0xFF12141C)` (identic `AppColors.backgroundDark`), `surfaceCard = Color(0xFF1A1D28)`, `surfaceElevated = Color(0xFF232838)`, `actionPrimary = Color(0xFF4ADE80)` cu `onActionPrimary = Color(0xFF052E16)`, `statusSafe = Color(0xFF4ADE80)`, `statusWarning = Color(0xFFFBBF24)`, `statusDanger = Color(0xFFF87171)`, `statusInfo = Color(0xFF38BDF8)`, `inkPrimary = Color(0xFFF8FAFC)`, `inkSecondary = Color(0xFFCBD5E1)`, `hairlineBorder = Color(0xFF334155)`.
   - `OutdoorTokens.sun()`: alb pur `#FFFFFF` pe carduri, borduri groase `1.5 px` `#0F172A`, text exclusiv `#000000` (zero gri deschis), `actionPrimary = Color(0xFF0F4C28)`, `statusDanger = Color(0xFF991B1B)`, `isSunMode = true`.
   - Exportă helper global `TextStyle tabularMetricStyle(TextStyle base) => base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);`.
3. **Adaugă toggle „Mod Soare (contrast maxim)”** în `app/lib/routes/settings_appearance_screen.dart` persistat în `SmartOutdoorPrefsStore` (provider simplu `Notifier<bool>` `sunModeProvider`) și atașează `OutdoorTokens.sun()` peste theme atunci când `sunModeEnabled == true`.
4. Rulează testele:
   ```bash
   cd app && flutter test test/theme/outdoor_tokens_test.dart
   ```

---

## Task `I2-2`: Trail Detail Sticky Bottom CTA & Card „Astăzi pe Traseu”

**Scop:** Pe pagina de detalii traseu (`trail_panel.dart:410-555` + `trail_detail_screen.dart:200-250`), hiker-ul trebuie să deruleze mult ca să găsească butonul „Start / Descarcă” și să vadă dacă azi e noroi sau gheață. Adăugăm o **bară fixă (Sticky Bottom CTA)** la baza ecranului și un card compact **„Astăzi pe traseu”** chiar sus după statisticile rapide.

**Fișiere deținute:**
- `app/lib/components/trail/page/trail_sticky_cta_bar.dart` *(nou)*
- `app/lib/components/trail/page/trail_today_strip.dart` *(nou)*
- `app/lib/components/trail/trail_panel.dart`
- `app/lib/routes/trail_detail_screen.dart`
- `app/test/components/trail/trail_sticky_cta_bar_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/components/trail/trail_sticky_cta_bar_test.dart`:
1. **Stări descărcare offline în CTA:**
   - Când `availableOffline == false && !isDownloading`: butonul secundar afișează icon descărcare + tooltip/text `trailStickyDownload`.
   - Când `isDownloading`: afișează `CircularProgressIndicator` / procent progress, buton dezactivat contra double-tap.
   - Când `availableOffline == true`: butonul secundar arată icon verde `Icons.offline_pin` (`OutdoorTokens.statusSafe`).
   - Butonul principal `trailStickyStartNav` (min `52 dp` înălțime, `ValueKey('trail-sticky-start-btn')`) apelează exact callback-ul `onStartNavigation`.
2. **Card `TrailTodayStrip`:**
   - Primește lista de `comments` recente (ultimele `<= 14 zile`). Extrage top 3 condiții raportate cel mai recent (ex. `noroi`, `gheata`, `izvorul_curge` din schema `db/migrations/1793120000_reviews_ascents.go:9-76`) + vârsta ultimei raportări (`acum 2 zile`) + numărul de raportări.
   - Dacă nu există raportări în ultimele 14 zile -> afișează textul calm `trailTodayNoReports`.

### Pași exacți de implementare
1. **Creează `TrailStickyCtaBar`** (`app/lib/components/trail/page/trail_sticky_cta_bar.dart`):
   - `SafeArea(top: false)` + `Container` cu `OutdoorTokens.surfaceElevated`, bordură superioară `1 px` (`hairlineBorder`), padding `16 horizontal, 10 vertical`.
   - Rând cu:
     - Buton icon+label compact (`OutlinedButton`, `48 dp` minim, key `trail-sticky-download-btn`) pentru Offline (`Download` / `Progress` / `Saved`).
     - Buton principal extins (`Expanded`, `FilledButton`, înălțime `52 dp`, key `trail-sticky-start-btn`, `actionPrimary`) pentru `trailStickyStartNav` (sau `"Continuă navigarea"` dacă `navHostState` e activ pe acest traseu!).
2. **Creează `TrailTodayStrip`** (`app/lib/components/trail/page/trail_today_strip.dart`):
   - Pur funcțional pe lista de comentarii ale traseului (`DateTime Function()? clock` pentru testare deterministă).
   - Grupează `conditions` din comentariile cu `created <= 14 zile`, le ordonează descrescător după frecvență + recență, randează maxim 3 `Chip`-uri colorate semantic cu `OutdoorTokens` (ex. `gheata`/`zapada` -> `statusDanger`/`statusWarning`; `marcaj_bun`/`izvorul_curge` -> `statusSafe`) + link scroll către `TrailReviewsSection`.
3. **Integrează în `trail_panel.dart` & `trail_detail_screen.dart`:**
   - În `trail_panel.dart:410-555`: inserează `TrailTodayStrip` imediat după `TrailStatsRow` + `SyncStatusSection` și adaugă un `SizedBox(height: 88)` la finalul `ListView`-ului ca ultimele recenzii să nu fie acoperite de bara fixă!
   - În `trail_detail_screen.dart:200-250`: pasează `TrailStickyCtaBar` în `Scaffold.bottomNavigationBar` (sau jos în `Stack` pentru layout-ul split map/panel), legat direct la `availableOffline`, `isDownloading` și metoda existentă de start navigare / descărcare offline.
4. Rulează testele:
   ```bash
   cd app && flutter test test/components/trail/trail_sticky_cta_bar_test.dart
   ```

---

## Task `I2-3`: HUD Hold-to-Finish (1.5s), `GpsDiagnosticsSheet` & Max 3 Layere Hartă

**Scop:**
1. Prevenirea opririi accidentale a înregistrării GPX (`nav_button_row.dart:133-161` unde `rec-stop-btn` oprește la 1 tap).
2. Un singur tap pe chip-ul de stare GPS din `nav_status_strip.dart` deschide `GpsDiagnosticsSheet` cu acuratețe O/V, barometru, starea Doze/PowerSaver și numărul de auto-reporniri watchdog (`I1-4`) + toggle rapid `Sun Mode`.
3. Limită strictă de **maxim 3 overlay-uri** pe hartă (`DI-8`, inspirat de `map_layer_menu_checkbox_group_toast`) + legendă clară de marcaje și curbe de nivel în `MapLayersSheet`.

**Fișiere deținute:**
- `app/lib/components/navigation/hold_to_finish_button.dart` *(nou)*
- `app/lib/components/navigation/nav_button_row.dart`
- `app/lib/components/navigation/gps_diagnostics_sheet.dart` *(nou)*
- `app/lib/components/navigation/nav_status_strip.dart`
- `app/lib/components/map/map_layers_sheet.dart`
- `app/lib/util/map/raster_layer_composer.dart`
- `app/test/components/navigation/hold_to_finish_button_test.dart` *(nou)*
- `app/test/components/map/map_layers_sheet_max_overlays_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
1. În `app/test/components/navigation/hold_to_finish_button_test.dart`:
   - Tap scurt (`100 ms`) pe `ValueKey('rec-stop-btn')`: **NU** apelează `onCompleted` și afișează hint-ul `"Ține apăsat 1.5s pentru a opri"`.
   - Apăsare continuă `>= 1500 ms` (prin `pump` / `LongPress`): `CircularProgressIndicator` ajunge la `1.0`, trimite `HapticFeedback` și apelează `onCompleted` exact o singură dată.
   - Eliberare la `800 ms`: anulează animația și resetează progresul la `0.0` fără a opri tura.
   - Buton mic de accesibilitate / semantic `onLongPress` sau opțiune `accessibilityTapMode` (pentru Switch Access / screen readers): declanșează confirmarea clasică dacă `MediaQuery.accessibleNavigation` e `true`.
2. În `app/test/components/map/map_layers_sheet_max_overlays_test.dart`:
   - Activarea a 3 overlay-uri suplimentare reușește.
   - Încercarea de activare a celui de-al 4-lea overlay NU îl activează, păstrează lista la 3 elemente și afișează `SnackBar` cu `mapLayersMaxOverlaysToast(3)`.
   - Debifarea unuia permite activarea altuia.

### Pași exacți de implementare
1. **Implementează `HoldToFinishButton`** (`app/lib/components/navigation/hold_to_finish_button.dart`):
   - Păstrează `Key('rec-stop-btn')` (pentru compatibilitatea cu testele de integrare existente, dar atenție la orice test vechi care făcea `.tap()` pe `rec-stop-btn` — verificăm cu `rg rec-stop-btn app/test/` și actualizăm testul respectiv să folosească `press + 1600ms`!).
   - Folosește `GestureDetector(onTapDown, onTapUp, onTapCancel)` cu `AnimationController(vsync: this, duration: Duration(milliseconds: 1500))`.
   - Randare: buton cu inel `CircularProgressIndicator(value: controller.value)` în jurul iconului STOP (`56x56 dp` tintă ergonomică pentru mănuși). La `AnimationStatus.completed` apelează `HapticFeedback.heavyImpact()` și `onCompleted()`. La tap scurt (<300ms) arată un tooltip/badge efemer cu `hudHoldToFinishHint`.
2. **Înlocuiește `FilledButton(key: ValueKey('rec-stop-btn'))`** din `app/lib/components/navigation/nav_button_row.dart:133-161` cu `HoldToFinishButton`.
3. **Creează `GpsDiagnosticsSheet`** (`app/lib/components/navigation/gps_diagnostics_sheet.dart`):
   - Afișează:
     - `GpsHealthSnapshot` (din `I1-4`): stare curentă (`OK`, `oldLocation`, `accuracyExcursion`, `batterySaverBlocking`), acuratețe orizontală ±m + verticală ±m, status barometru (activ / fallback EWMA), număr reporniri watchdog (`x / 3`).
     - Buton direct `"Permite rulare fără limite"` dacă `!isIgnoringBatteryOptimizations` (apelează `MountainMotionChannel.requestIgnoreBatteryOptimizations()`).
     - Switch rapid `"Mod Soare (contrast maxim)"` (`I2-1`).
4. **Conectează `NavStatusStrip`** (`app/lib/components/navigation/nav_status_strip.dart:50-180`): adaugă chip-ul compact GPS (`±{hAcc}m` colorat `statusSafe/statusWarning/statusDanger`) care pe `onTap` deschide `GpsDiagnosticsSheet`.
5. **Actualizează `MapLayersSheet` & `RasterLayerComposer`** (`app/lib/components/map/map_layers_sheet.dart`, `app/lib/util/map/raster_layer_composer.dart`):
   - Impune limita `static const int maxActiveOverlays = 3;` (`DI-8`) pe layerele toggle-abile deasupra stratului de bază; arată `mapLayersMaxOverlaysToast(3)` când limita e atinsă.
   - Adaugă secțiunea colapsabilă `mapLayersLegendTitle` cu swatch-uri clare pentru marcaje montane (`bandă`, `triunghi`, `cruce`, `punct`), surse de apă și cabane Salvamont.
6. Verifică:
   ```bash
   cd app && rg -n "rec-stop-btn" test/ ; flutter test test/components/navigation/hold_to_finish_button_test.dart test/components/map/map_layers_sheet_max_overlays_test.dart
   ```

---

## Task `I2-4`: `ElevationProfile` Bidirecțional <-> Hartă & `SurfaceBreakdownBar`

**Scop:** Pe pagina de detalii și pe harta traseului, utilizatorul vrea să tragă degetul pe panta cea mai abruptă din graficul de altitudine și să vadă exact **unde pe hartă** se află acea bucată, plus ce procent e potecă vs asfalt vs drum forestier. Rezolvăm blocajul din `trail_route_preview_card.dart:59-70, 100-108` (`enableLineTouch: false`, `disabled: true`).

**Fișiere deținute:**
- `app/lib/components/trail/elevation_profile.dart`
- `app/lib/components/trail/surface_breakdown_bar.dart` *(nou)*
- `app/lib/components/trail/page/trail_route_preview_card.dart`
- `app/lib/routes/trail_detail_map_screen.dart`
- `app/lib/components/navigation/nav_elevation_panel.dart`
- `app/test/components/trail/elevation_profile_scrub_sync_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/components/trail/elevation_profile_scrub_sync_test.dart`:
1. **Sincronizare scrub -> coordonată (`onHoverDistanceChanged`):** pe un `ElevationProfile` cu `enableLineTouch: true` și `trackPoints` (`3` puncte la `0m, 500m, 1000m`), atingerea/tragerea pe X = 50% apelează `onScrubPosition(distanceM: ~500, elevationM: ..., lat: ..., lon: ...)`, cu `lat/lon` interpolat liniar exact între punctele traseului! Eliberarea apelează `onScrubPosition(null)`.
2. **Sincronizare hartă -> grafic (`highlightedDistanceM`):** când `highlightedDistanceM = 750.0` este pasat din exterior (tap pe hartă), `ElevationProfile` afișează marker vertical clar pe distanța `750 m`.
3. **`SurfaceBreakdownBar` proporții:** pentru input `[potecă 6km, forestier 3km, asfalt 1km]`, segmentele barei au lățimi proporționale `60% / 30% / 10%` și etichete text tabelare corecte; dacă datele de suprafață lipsesc, nu randează bară falsă (returnează `SizedBox.shrink()`).

### Pași exacți de implementare
1. **Extinde `ElevationProfile`** (`app/lib/components/trail/elevation_profile.dart`):
   - Adaugă callback opțional `void Function(ElevationScrubSample? sample)? onScrubChanged;` și parametru opțional `double? externalHighlightedDistanceM;`.
   - Din `LineTouchData.touchCallback` (`fl_chart`), când utilizatorul atinge sau trage pe grafic, calculează interpolarea exactă `(lat, lon, ele, gradePct)` din lista punctelor și notifică părintele fără `setState` excesiv (throttled la pixel change).
2. **Creează `SurfaceBreakdownBar`** (`app/lib/components/trail/surface_breakdown_bar.dart`):
   - Calculează din atributele/segmentele traseului (OSM surface tags din GeoJSON / GPX metadata dacă există, altfel `SizedBox.shrink()` fără date inventate!) proporțiile `trail / forestRoad / rock / asphalt`.
   - Randează bară segmentată rotunjită `8 dp` cu legenda dedesubt și culori din `OutdoorTokens`.
3. **Activează preview interactiv în `TrailRoutePreviewCard`** (`app/lib/components/trail/page/trail_route_preview_card.dart:59-70, 100-108`) și `TrailDetailMapScreen`:
   - Păstrează `TrailMap` pan/zoom blocat pe cardul mic dacă e în `ListView` (ca să nu fure scroll-ul vertical!), dar activează `enableLineTouch: true` pe `ElevationProfile` astfel încât drag-ul **orizontal** pe profil să miște instantaneu un marker `GeoJsonSource` (`scrub-cursor-point`) pe mini-hartă și pe harta full-screen `TrailDetailMapScreen`!
   - Include `SurfaceBreakdownBar` sub profil în `TrailRoutePreviewCard` și în `NavElevationPanel`.
4. Rulează testele:
   ```bash
   cd app && flutter test test/components/trail/elevation_profile_test.dart test/components/trail/elevation_profile_duration_test.dart test/components/trail/elevation_profile_scrub_sync_test.dart
   ```

---

## Task `I2-5`: Explore Dismissible Active Filter Chips & Live Hit Count

**Scop:** Când filtrezi în `ExploreQuickChips` sau `TrailFilterScreen`, trebuie să vezi imediat câte trasee rămân și să poți scoate un filtru cu 1 tap pe `X` (nu să intri iar în ecranul de filtre).

**Fișiere deținute:**
- `app/lib/components/map/explore_quick_chips.dart`
- `app/lib/components/trail/trail_quick_filter_bar.dart`
- `app/lib/routes/trail_filter_screen.dart`
- `app/lib/routes/map_screen.dart`
- `app/test/components/map/explore_quick_chips_dismiss_test.dart` *(nou)*

### TDD First — Teste de scris înainte de implementare
În `app/test/components/map/explore_quick_chips_dismiss_test.dart`:
1. Cu 2 filtre active (`Dificultate: Medie`, `Apă pe traseu`), bara afișează chip-ul de reset `"Șterge filtrele"` + cele 2 chip-uri cu buton `Icons.close` (`deleteIcon`).
2. Tap pe `Icons.close` al chip-ului `Apă pe traseu` scoate strict acel filtru și menține `Dificultate: Medie` activ.
3. În `TrailFilterScreen`, schimbarea slider-ului de distanță actualizează live textul butonului principal `"Arată {count} trasee"` (inclusiv `"Arată 0 trasee"` cu aspect neutru când nu există potriviri, fără a bloca ajustarea înapoi).

### Pași exacți de implementare
1. **Extinde `ExploreQuickChips` & `TrailQuickFilterBar`:**
   - Adaugă lista de filtre active cu `InputChip(onDeleted: ...)` + un chip inițial `"Șterge filtrele"` vizibil doar când `activeFiltersCount >= 2`.
2. **Conectează live hit count în `TrailFilterScreen`** (`app/lib/routes/trail_filter_screen.dart`):
   - Evaluează sincron în memorie filtrul curent peste lista de trasee deja încărcată în repository/provider local și afișează `exploreShowResultsCount(matchingCount)` pe butonul principal „Aplică”.
3. Rulează testele:
   ```bash
   cd app && flutter test test/components/map/explore_quick_chips_dismiss_test.dart
   ```

---

## Verificare Finală Sub-Val I2 (Obligatorie înainte de I3)

```bash
cd app
flutter analyze lib/theme lib/components/trail lib/components/navigation lib/components/map lib/routes/trail_detail_screen.dart lib/routes/trail_filter_screen.dart lib/routes/settings_appearance_screen.dart
flutter test test/theme/outdoor_tokens_test.dart test/components/trail/ test/components/navigation/hold_to_finish_button_test.dart test/components/map/
```
