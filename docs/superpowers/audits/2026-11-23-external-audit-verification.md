# Verificarea auditului extern (2026-11-23)

Verificat de 7 agenți Sonnet care au citit codul la fiecare linie citată, plus verificări directe ale lui Claude (fișierul gol `app/analysis_options.yaml`, ObjectBox preview, SVG permis la poze, `ref.read` în `NavigationScreen.dispose()`, SOS-ul web care se închide fără eroare).

**Concluzie:** faptele din cod sunt aproape toate corecte (0 constatări greșite de tot, 19 corecte, 48 parțial corecte), dar gravitatea e umflată sistematic: 19 „critical”, iar realist niciuna nu e critică în sensul „blochează lansarea”. Multe ignoră protecții existente (middleware, rate-limit pe dispozitiv, rehidratare din DB, regula `listRule` din PocketBase).

## Problemele reale cele mai importante (de pus într-un plan)

1. **F-16** — `ref.read(tileProxyServerProvider)` în `navigation_screen.dart:3670` (în `dispose`). În Riverpod 3 folosirea `ref` după demontare aruncă excepție, iar tot ce urmează (închiderea arhivelor DEM, persistența sesiunii, abonamentele BLE, live sync) nu mai rulează. Fix: citește providerul în `initState`/`didChangeDependencies` și păstrează referința. De confirmat cu un test widget.
2. **F-27** — SOS pe web: dacă `POST /live/sos` eșuează, fereastra se închide fără niciun mesaj (`navigate/+page.svelte:1452-1466`, `sos_modal_and_banner.svelte:150-159`). Drumețul crede că a trimis.
3. **F-02** — fișierele servite „zero-copy” (`db/routes/public_files_and_regions.go:98-131`) nu pun CSP sandbox / `Content-Disposition`, iar pozele și avatarurile acceptă SVG → XSS stocat pe domeniul principal (cookie `pb_auth` nu e `httpOnly`).
4. **F-37** — pe Android, în afara navigării, nimic nu ține aplicația vie cât un SOS e activ; la blocarea ecranului mor reîncercările și BLE.
5. **F-46** — scripturile de catalog cu `--online` suprascriu datele reale (vârfuri, antene, Salvamont) cu un set mic de rezervă la orice eroare și ies cu cod 0.
6. **F-06 / F-07** — SOS prin Bluetooth: anularea primită prin BLE nu închide ecranul de SOS primit în afara navigării; confirmările BLE și releul trăiesc doar în `NavigationScreen`.
7. **F-29** — salvarea unei ture poate pierde pozele punctelor de pe traseu.
8. **F-54** — locația „aproximativă” nu e detectată la pornirea navigării; navigarea merge prost fără niciun avertisment.
9. **F-65 / F-56** — butonul SOS de pe hartă are 44 dp (mic pentru mănuși); textele SOS cad pe română pentru alte limbi.
10. **F-01** — SSRF prin endpoint-ul de push (și în auditul nostru, Wave G S1): real, dar „orb” → medium, nu critical.
11. **F-05** — cardul Salvamont de pe pagina traseului folosește un teren plat fals și poate arăta „semnal bun” la 112; pe web, lipsa datelor de teren dă tot „vizibilitate directă”.
12. **Tooling:** `app/analysis_options.yaml` e gol din commit-ul `1a04f6cb` (upgrade Flutter 3.47) → niciun lint Dart nu rulează. Testele Python (52) nu rulează în CI.

## Afirmații greșite sau exagerate (de nu luat ca atare)

- **F-11 (licență ObjectBox)**: faptele sunt corecte, dar „încalcă AGPL” e exagerat — e o chestiune de igienă juridică, nu critică.
- **F-04 („auth bypass” pe web)**: nu scurge date; `settings.listRule` blochează cererile neautentificate. E doar o eroare 500 în loc de redirecționare la login.
- **F-03**: aplicația nu ține niciodată JWT-ul, doar tokenul `wds_`; scenariul cu telefon furat nu merge cum e descris.
- **F-57, F-59, F-60, F-64**: câte o afirmație greșită fiecare (DoS pe leaderboard, `lastEventId`, un fișier `trail/view` care nu e cel citat, persistența la schimbarea traseului).
- **F-61**: abandonul SOS la `consent_required` nu se poate atinge cu serverul actual.
- **F-44, F-45, F-47, F-48, F-49**: miezul e adevărat, dar exploatarea sau impactul sunt greșite.

## Suprapunerea cu auditul nostru (Wave G)

Comune: SSRF push (F-01 = S1), locale/SOS în română (F-56 = S4), duplicarea geo (23 haversine = R1), fișierele uriașe, testele Python fără CI (C4), golden fixtures între limbaje (C1–C2).
Noi față de Wave G și importante: F-16, F-27, F-02, F-37, F-46, F-06/F-07, F-29, F-54, F-65, lint-ul Dart gol.
Ce avea Wave G și raportul extern nu: limita de 200 de pericole (S2), `unsyncedLocalIds` la pornire (P1), A* pe firul UI la SOS (P5, parțial în F-41), codul mort.

## Verdict pe fiecare constatare

| ID | Verdict | Severitate realistă |
|---|---|---|
| F-01 | PARTLY CORRECT | should be medium |
| F-02 | CORRECT | agree on critical for the web origin, high otherwise |
| F-03 | PARTLY CORRECT | should be medium |
| F-04 | PARTLY CORRECT | should be low |
| F-05 | PARTLY CORRECT | should be high |
| F-06 | PARTLY CORRECT | should be high |
| F-07 | CORRECT | should be high |
| F-08 | CORRECT | should be medium |
| F-09 | CORRECT | should be high |
| F-10 | PARTLY CORRECT | should be medium |
| F-11 | PARTLY CORRECT | should be low/medium (legal hygiene, not critical) |
| F-12 | CORRECT | should be high (arguably medium) |
| F-13 | CORRECT | should be high, not critical (only when the Off-Trail sheet is open and the user chose shortestSafe) |
| F-14 | CORRECT (mechanism), impact overstated | should be medium |
| F-15 | CORRECT | should be high (group pins can freeze, but SOS and BLE are separate paths) |
| F-16 | CORRECT | should be high (arguably critical, since it skips most cleanup including GPS and BLE teardown) |
| F-17 | PARTLY CORRECT | should be medium |
| F-18 | PARTLY CORRECT | should be medium/low until demonstrated |
| F-19 | PARTLY CORRECT | should be medium |
| F-20 | PARTLY CORRECT | should be low-medium (latent) |
| F-21 | CORRECT (impact somewhat overstated) | should be medium (SOS flood and report-hiding are real, but it needs a deliberate attacker) |
| F-22 | PARTLY CORRECT | should be medium (restart-resilience, not a hole) |
| F-23 | PARTLY CORRECT | should be medium (races are real but narrow; OOM is exaggerated) |
| F-24 | CORRECT | agree-ish (high is fair for privacy, medium on a hiking app) |
| F-25 | PARTLY CORRECT | should be medium (real design flaw, tiny race window) |
| F-26 | PARTLY CORRECT | should be low-medium |
| F-27 | CORRECT (mostly) | agree high for the SOS-silent-failure part, medium for the rest |
| F-28 | PARTLY CORRECT | should be medium (web nav is secondary; partly mitigated) |
| F-29 | CORRECT | should be medium-high (silent loss of user photos, not life-safety) |
| F-30 | PARTLY CORRECT | should be medium |
| F-31 | PARTLY CORRECT | should be medium |
| F-32 | CORRECT | should be medium |
| F-33 | PARTLY CORRECT | should be medium |
| F-34 | PARTLY CORRECT | should be medium-low |
| F-35 | PARTLY CORRECT | should be medium |
| F-36 | PARTLY CORRECT | should be medium |
| F-37 | PARTLY CORRECT | agree (high), with the iOS part lower |
| F-38 | PARTLY CORRECT | should be medium-low |
| F-39 | PARTLY CORRECT (mostly overstated) | should be medium-low |
| F-40 | PARTLY CORRECT | should be medium |
| F-41 | CORRECT (impact somewhat overstated) | should be medium |
| F-42 | PARTLY CORRECT | should be low-medium |
| F-43 | PARTLY CORRECT | should be medium-low |
| F-44 | PARTLY CORRECT | should be medium-low |
| F-45 | PARTLY CORRECT | should be low-medium |
| F-46 | PARTLY CORRECT | should be medium-low |
| F-47 | PARTLY CORRECT | should be medium |
| F-48 | PARTLY CORRECT (facts true, exploit claim wrong) | should be low (hygiene) |
| F-49 | PARTLY CORRECT | should be low-medium |
| F-50 | PARTLY CORRECT | should be medium |
| F-51 | PARTLY CORRECT (most sub-claims real, impact exaggerated) | should be medium |
| F-52 | CORRECT (mechanism) / PARTLY (impact) | should be medium |
| F-53 | PARTLY CORRECT | should be medium (low for sub-claim 3) |
| F-54 | PARTLY CORRECT | should be medium |
| F-55 | CORRECT | should be medium |
| F-56 | CORRECT | agree-ish (medium-high) |
| F-57 | PARTLY CORRECT | should be low |
| F-58 | PARTLY CORRECT | should be low (SOS items medium-low) |
| F-59 | PARTLY CORRECT | agree (medium) / mostly low |
| F-60 | PARTLY CORRECT | should be low-medium |
| F-61 | PARTLY CORRECT | should be low-medium |
| F-62 | PARTLY CORRECT | should be low |
| F-63 | PARTLY CORRECT | should be low-medium |
| F-64 | PARTLY CORRECT | should be low-medium |
| F-65 | PARTLY CORRECT | agree (medium) |
| F-66 | PARTLY CORRECT | should be low |
| F-67 | CORRECT | agree (low) |