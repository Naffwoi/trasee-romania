# Faza 5: ecranele rămase, în 3 sesiuni paralele (2026-11-28)

Tot ce n-a intrat în Fazele 2–4. Trei sesiuni Antigravity lucrează în același timp, fiecare **în folderul și pe ramura ei**, pe fișiere diferite. Toate trei pornesc din `feat/accounts` după unirea Fazelor 3 și 4.

| Sesiune | Folder | Ramură | Zonă |
|---|---|---|---|
| **N** (navigare și după tură) | `/Volumes/SSD extern/Proiecte/Maps-vf5-nav` | `feat/vf5-nav` | `components/navigation`, `services/navigation`, `routes/navigation*`, `routes/record*`, după tură, `db/` (doar migrarea `visibility`) |
| **H** (hartă și traseu) | `/Volumes/SSD extern/Proiecte/Maps-vf5-map` | `feat/vf5-map` | `components/map`, `routes/map*`, `components/trail`, `routes/trail*`, `routes/massif*`, Jurnal (S, I) |
| **E** (Eu și comunitate) | `/Volumes/SSD extern/Proiecte/Maps-vf5-eu` | `feat/vf5-eu` | `routes/profile*`, `routes/settings*`, `routes/list*`, `components/community`, `routes/community*`, notificări, Creează / Mai mult |

**Folderul `/Volumes/SSD extern/Proiecte/Maps` (ramura `feat/accounts`) e build-ul pentru testul pe teren și e ÎNGHEȚAT. Nu-l atinge nicio sesiune.**

Lucrezi toate taskurile tale în ordine, fără să te oprești pentru verificare. Claude verifică la final sau când proprietarul scrie „verifica”.

## Citește întâi
- `docs/superpowers/plans/2026-11-26-wave-vf-visual-fidelity.md`: regulile generale, regula de 700 de linii și „Hard limits”. Tabelul Progress NU îl editezi.
- Specificațiile: `docs/superpowers/research/2026-11-26-audit/vf/app-A.md`, `app-B.md`, `app-C.md`, `app-D.md` (secțiunea fiecărui board) și `simplify-app.md`.
- Modelele: `docs/superpowers/research/2026-11-26-audit/vf/shots/<Board>_canvas.png` (și `_app.png`, unde există).
- Ce s-a făcut deja: Fazele 2–4 (C0/C01, navigarea D01/D2/D02/D04/D06/D11, Eu G0, Comunitate E7/E06, onboarding A01–A12, C02–C09, G02/G04/G06/G07, H01–H05 ca componente, S01/S04/S08/S09/I04/I07). Nu le refaci.

## Reguli (obligatorii, la toate trei)
1. **Atingi doar fișierele din zona ta** (tabelul de sus). Dacă un board are nevoie de un fișier din altă zonă, faci partea ta și notezi exact ce lipsește la „Rămase”, cu fișierul și linia.
   - **Interzise tuturor:** `app/lib/services/sos/**`, `app/lib/services/ble/**`, `app/lib/components/sos/**`, `nav_sos_*`, `nav_group_ble_coordinator.dart`, `web/`, `deploy/`, `app/ios/Podfile`, `app/ios/Podfile.lock`.
   - `db/` îl atinge doar sesiunea N, doar pentru migrarea `visibility`.
2. **700 de linii:** un ecran existent peste 700 se împarte întâi fără schimbare vizibilă (capturi before/after identice în `split/`), apoi se refacere. Ecranele noi se fac în fișiere mici, fără `part`.
3. Fără `Color(0x…)` noi și fără `isRo` noi. Textele trec prin arb; **cheile noi le pui la finalul `app_ro.arb` / `app_en.arb`, într-un bloc cu prefixul sesiunii** (`vf5n_`, `vf5h_`, `vf5e_`), ca unirea să fie simplă. Rulezi `flutter gen-l10n`.
4. Texte în română simplă, numere RO (`9,5 km`, `1 420 m`, `2 h 38`), „hiiko” cu literă mică, fără auriu, stil AllTrails. Butoanele principale sunt pastile (`HiikoButton(pill: true)`), iar paginile au `HiikoPageHeader` cu buton înapoi.
5. **Date:** nu inventezi. Ce aplicația nu are, ascunzi sau arăți ca stare goală cinstită, și notezi. Nu trimiți nimic la servere live: fără SOS, postări, recenzii, conturi sau like-uri pe `maps.skillfy.ro` / `trasee.skillfy.ro`. Datele pentru capturi vin din fixture-uri locale.
6. **Capturi:** folosești un montaj temporar doar pentru debug (ruta `/debug/vf5/:board` plus `--dart-define=VF_SHOT=<board>`; în release nu există), apoi îl ștergi. Detaliile sunt în `docs/superpowers/plans/vf4-progress.md`, la „Review Claude #4”. Capturile merg în `docs/superpowers/research/vf-shots/VF5<N|H|E>-<n>/`:
   - `<Board>_canvas.png` (copiat) și `<Board>_after.png`, pe `ro-RO`, ora 09:41;
   - plus o captură în mod întunecat per task.
   
   **Simulatoarele:** pe Mac pot rula cel mult 2 simulatoare (16 GB RAM).
   - N folosește `iPhone 17`, iar H folosește `iPhone Air`.
   - **E lucrează întâi fără simulator:** cod, teste de widget și poarta fără build iOS.
     - Pornește `iPhone 17e` doar când `xcrun simctl list devices booted | grep -c Booted` arată mai puțin de 2. Dacă sunt deja 2, continuă cu următorul task și revine la capturi mai târziu.
     - La final, E face toate capturile odată.
   - Fiecare sesiune oprește la final doar simulatorul ei (`xcrun simctl shutdown <udid>`, nu `all`).
7. iOS: **niciodată `pod install`**; sha256 pentru `Podfile.lock` începe cu `fae2397b`. Cheile stau doar în `~/.config/hiiko/*.env`.
8. Fără commit, push sau deploy.
9. **Fișiere comune:** rutele noi le înregistrezi în fișierul tău (`app/lib/provider/vf5n_routes.dart`, `vf5h_routes.dart` sau `vf5e_routes.dart`, ca `vf4_5_routes.dart`). În `router_provider.dart` adaugi o singură linie, care include lista ta. Din `scripts/file_length_baseline.txt` doar ștergi rânduri. Așa, la unire, conflictele rămân de câteva linii.
10. **Poarta după fiecare task:**
   - `flutter analyze --no-fatal-infos`: 0 erori, 0 avertismente, ≤130 info;
   - `flutter test -j 2`: 0 eșecuri (`-j 2`, pentru că rulează trei sesiuni pe același Mac);
   - `make check-file-length` OK;
   - `fae2397b`;
   - `git diff --stat -- app/lib/services/sos app/lib/services/ble`: gol;
   - build iOS simulator OK.
   
   Sesiunea N rulează în plus `cd db && go test ./...`.
11. **Raport** doar în `docs/superpowers/plans/vf5<n|h|e>-progress.md` (îl creezi). Un rând per task: stare, fișiere (linii înainte → după), capturi, poarta, „Rămase vs canvas”. La final: poarta completă, lista cheilor noi și simulatorul oprit.

---

## Sesiunea N: navigare și după tură (`Maps-vf5-nav`, `feat/vf5-nav`)

### VF5N-1: Start înregistrare → alege activitatea (I01, I02, I03)
- Butonul roșu de înregistrare de pe hartă (`map_screen.dart:~1893`, `context.push('/record')`) deschide `showActivityTypeSheet` (I01), după canvas. Activitatea aleasă pornește înregistrarea.
- I02 schi de tură și I03 „Cum se parcurge” se fac după canvas, în zona de înregistrare.
- `map_screen.dart` e în zona H: atingi **doar** linia de apel.

### VF5N-2: Pe traseu: D4 schimbă traseul, D03 ieșit de pe potecă, D07 ai ajuns sus
După canvas (`app-B.md`, secțiunile D4, D03, D07). D03 și D07 se testează cu poziții simulate (`xcrun simctl location`) sau cu teste de widget.

### VF5N-3: Alertele H01–H05 legate în navigare
Exact unde e scris în `docs/superpowers/plans/vf4-progress.md` („Rămase” la VF4-4). Folosești componentele din `app/lib/components/alerts/`, nu le duplici. Cardurile vechi se șterg doar dacă nu mai au niciun apel.

### VF5N-4: După tură: D08 ai terminat, D09 rezumat, D10 publică, D14 după tură
- **D08:** „Ai terminat tura?” cu „Da, am terminat”.
- **D09:** rezumatul după canvas.
- **D10:** compozitor nou de publicare:
  - fâșie de poze cu bife;
  - text cu contor „92 / 500”;
  - cardul mint „Traseul se atașează”;
  - alegerea publicului.
  
  **Startul traseului rămâne ascuns implicit.**
- **D14:** fluxul de după tură.
- **Migrarea `visibility`:** un fișier nou în `db/migrations/` adaugă câmpul pe colecția postărilor, cu valorile `public` / `friends` / `private` și implicit `friends` (sau ce cere canvas-ul). Plus regulile de acces în PocketBase și teste Go.
  - Fără deploy și fără rulare pe server: doar local, cu `go test`.
  - Scrii în raport comanda exactă pentru proprietar, cu `--dry-run` întâi.
- Publicarea din aplicație se testează doar cu mock; nimic nu ajunge pe serverul live.

### VF5N-5: M05 „Fă o poză la start”
După canvas, la pornirea navigării pe un traseu fără poză de start. Încărcarea se face doar prin API-ul existent și se testează cu mock.

---

## Sesiunea H: hartă și traseu (`Maps-vf5-map`, `feat/vf5-map`)

### VF5H-1: Harta: B04 straturi, B05 3D, B06 busolă, B07 traseu pe hartă, B12 punct pe hartă, B13 cu trenul, B14 punct Salvamont
După `app-A.md`. `map_screen.dart` și foile lui: dacă trec de 700 de linii, le împarți întâi.

### VF5H-2: B08 masiv, B09 cabană, B10/B11 fără semnal
- B08: chip-urile de masiv duc la `/massif/:id`, după canvas.
- B09: cabana, după canvas.
- B10/B11: starea „fără semnal” și harta offline, după canvas. Se testează cu un provider de conectivitate falsificat.

### VF5H-3: Traseul: C06 vremea ca ecran, C10 salvează în listă, M01 locul de plecare, M03 strat poze, M04 traseu nemarcat, M06 poze drumeți
- **C06:** ecran propriu cu fâșia pe ore și cardul luminos din canvas.
  - Folosește aceeași sursă și altitudine ca în C01 (deja reparate).
  - `trail_weather_light_card.dart` și `trail_environment_section.dart` sunt acum permise doar acestei sesiuni.
  - În C01 rămâne cardul scurt, cu „Pe ore ›” spre C06.

### VF5H-4: Jurnal și planificare: S02 plan de tură, S03 ce zic drumeții, S05 porțiune, S06 statistici azi, S07 masiv comunitate, I05 reluare 3D, I06 sezonul, I08 actualizare hărți
- `/trips` duce la „Plan de tură” (S02).
- Foaia de porțiune (S05) se deschide din profilul de altitudine al traseului.
- Ecranele care există deja doar se refac după canvas, fără logică nouă.

---

## Sesiunea E: Eu și comunitate (`Maps-vf5-eu`, `feat/vf5-eu`)

### VF5E-1: G01 profilul meu, G03 o listă, G05 hărți fără net
- `list_detail_screen.dart` (740) și `settings_offline_regions_screen.dart` (2058) se **împart întâi** (pasul 1, capturi identice), apoi se refac după canvas.
- G05: catalogul pe masive și descărcările, după canvas.

### VF5E-2: G08 baterie mică, G09 descărcare în fundal, G10 Creează, G11 Mai mult
După `app-C.md`.

### VF5E-3: Comunitatea: E9 vezi traseul, E05 profil drumeț, E07 notificări, E12 raportează postarea, E14 grup cu cod QR
După `app-C.md`. Raportarea se testează doar cu mock.

### VF5E-4: E13 „Unde prinzi semnal” (lipsă)
Ecran nou după canvas.
- **Datele:** folosești ce există deja în aplicație despre acoperire (antene din `extract_romania_cell_towers.py`, dacă sunt în aplicație). Dacă nu, ascunzi ecranul și notezi.
- **Nu inventezi zone cu semnal.** Pe munte, o informație falsă despre semnal e periculoasă.

### VF5E-5: A13 mesaje de sistem (actualizare obligatorie etc.)
După `app-A.md`.

---

## Nu intră (după testul pe teren)
- **VF2-6b:** redesign-ul vizual SOS (E1–E4, E01, E02). E cod de siguranță; se face doar după teste, cu teste scrise întâi.
- **D05 / H06:** Live Activity, adică ecranul blocat (decizia D4: după lansare, target Xcode nou).
- **A04:** login cu cod pe email (cere backend OTP).
- **Faza 5 de simplificare** și ștergerea codului mort (D5: doar cu „da”-ul proprietarului).
