# Faza 2 — rulare continuă (2026-11-27, seara)

Prompt pentru Antigravity. Lucrezi tot ce urmează **fără să te oprești pentru verificare** între taskuri. Claude verifică totul la final (sau când proprietarul scrie „verifica”). Ordinea contează: primele taskuri sunt cele de care proprietarul are nevoie mâine seară, la testele pe teren. Dacă timpul nu ajunge, ce e mai jos în listă rămâne pe mai târziu.

## Citește întâi

- `docs/superpowers/plans/2026-11-26-wave-vf-visual-fidelity.md`: rândurile VF2-2 … VF2-6, tabelul Progress și notele de review.
- `docs/superpowers/research/2026-11-26-audit/vf/app-B.md` (secțiunile AppTraseu C0, C01, D01, AppNavigare D2, D02, D04, D06, D11, plus „Bugs and oddities”) și `app-C.md` (E1–E4, AppEu G0, AppReels E7, E06).
- Capturile canvas: `docs/superpowers/research/2026-11-26-audit/vf/shots/{B,C}/<Board>_canvas.png`.

## Reguli (obligatorii, pe tot parcursul)

1. Orice fișier atins are cel mult 700 de linii. Rulează `make check-file-length` după fiecare task.
2. Fiecare ecran se face în doi pași: (1) împărțire fără schimbare vizibilă, cu capturi before/after identice (`sips -s format bmp`, apoi `cmp -l | wc -l` = 0 sau doar antialiasing de hartă); capturile „before” se fac ÎNAINTE de orice modificare de cod; (2) redesign după canvas.
3. Codul SOS și BLE doar se mută, nu se editează. **Singura excepție este taskul 2 de mai jos**, cu testele scrise întâi.
4. Nu rulezi `pod install` și nu atingi `app/ios/Podfile.lock`; sha-ul lui trebuie să înceapă cu `fae2397b`.
5. Nu trimiți niciodată un SOS la un server live (`trasee.skillfy.ro`, `maps.skillfy.ro`). Testele SOS folosesc doar mock-uri sau fake-uri.
6. Fără commit, fără deploy.
7. Cel mult 2 simulatoare deodată; le oprești la final (`xcrun simctl shutdown all`, apoi închizi Simulator).
8. Textele noi sunt în română, simple, cu formatarea din `util/format.dart` (`9,5 km`, `1 420 m`, `2 h 38`). „hiiko” se scrie mereu cu literă mică. Fără auriu.
9. Poarta după FIECARE task, înainte să treci la următorul:
   - `cd app && flutter analyze --no-fatal-infos`: 0 erori, 0 avertismente;
   - `flutter test -j 4`: 0 eșecuri;
   - `make check-file-length`: OK;
   - sha-ul lui `Podfile.lock` începe cu `fae2397b`.
   Dacă poarta pică, repari înainte să treci mai departe. Nu sări peste un task roșu.
10. După fiecare task: actualizezi rândul lui în tabelul Progress (stare „🔍 pentru review”, fișiere cu numărul de linii înainte → după, capturi, rezultatul cmp, poarta) și treci imediat la următorul.
11. Capturi: `iPhone 18 Pro`, RO, ora `09:41`, locația `45.4180,25.5310`, traseul `Bușteni – Cabana Piatra Arsă`. Salvezi în `docs/superpowers/research/vf-shots/<task>/` ca `<Board>_canvas.png` (copiat din audit) și `<Board>_after.png`, iar capturile de împărțire în `<task>/split/`.
12. Dacă ceva din canvas cere date pe care aplicația nu le are, nu inventezi: ascunzi elementul și îl notezi în raport la „Rămase vs canvas”.

## Taskuri, în ordine

### 1. VF2-2 pas 2 — pagina traseului (C0 + C01), redesign

Împărțirea e deja acceptată. Urmează canvas-ul `VF2-2/AppTraseu_canvas.png` și `VF2-2/C01TraseuDetalii_canvas.png`, după tabelele C0 și C01 din `app-B.md`:
- Hero: contorul „1 / N poze” jos-dreapta (fundal `rgba(0,0,0,.5)`, text alb 12 px bold); creditul foto merge în galerie, nu pe hero; scoți cipul „1 poză de la drumeți”.
- Sub hero: cipul de dificultate, apoi pe același rând „Bucegi · ★ 4,8 (312)” (masivul; ratingul se ascunde la 0 recenzii). Scoți cipul „Efort F · Tehnic T” din header și îl muți în „Detalii tehnice”.
- Titlul folosește toată lățimea: butonul de grup iese de lângă titlu și se mută în meniul barei de jos.
- Statistici: eticheta deasupra valorii, aliniate la stânga („Distanță / 12,4 km”, „Urcare / 1 420 m”, „Timp / 6 h 10”), fără săgeata din fața urcării.
- Trei rânduri de fapte, fiecare cu iconiță rotundă mint: tren („Gara Bușteni e la 900 m de start”), marcaj, apă. Fiecare rând apare doar dacă există date. Selectorul de ritm se mută în foaia care se deschide la apăsarea pe celula „Timp”.
- Profilul de altitudine vine înaintea hărții mici. Harta mică stă într-un singur card, nu card în card.
- „Despre traseu” (titlu 17 px bold + `trail.description`) înlocuiește blocul generat „Lungime / Altitudine / Diferență”.
- Cardul „Ce zic drumeții” apare la ≥ 3 recenzii. La 0 recenzii, în locul stelelor goale apare un rând: „Fii primul care scrie o recenzie”.
- Vremea: zile de 48 px, ziua selectată ca pastilă mint, maxima bold, minima `inkSecondary`.
- SOS nu stă peste conținut: păstrezi `_buildSosButton` neatins, doar îl poziționezi astfel încât să nu acopere carduri (de exemplu deasupra barei de jos, în dreapta, cu spațiu liber la capătul listei).
- Bara de jos: C0 are „Hărți fără net” (contur, fără iconiță) și „Pornește” (forest, 48 px, colțuri de 24). C01, la derulare: buton de descărcare doar cu iconiță, „Salvează” tonal și „Pornește”.
- Ascunzi „Jurnalul urcărilor” și „Pante peste 30°” când sunt goale. Salvamont rămâne, restilizat: `surfaceCard`, buton forest „Sună”. Barele de sezonalitate folosesc doar `mint`/`forest`.

Capturi: `VF2-2/AppTraseu_after.png`, `VF2-2/C01TraseuDetalii_after.png` și una fără poză (`AppTraseu_nophoto_after.png`).

### 2. VF2-6a — reparațiile de siguranță SOS (nivel critic, ÎNAINTE de navigare)

Doar logică, nimic vizual. **Testele se scriu întâi și trebuie să pice înainte de reparație.**
- `locationAgeSec`: când se trimite SOS-ul, se salvează vârsta ultimei poziții, iar ecranele SOS o afișează („acum 20 s”, „acum 3 min”). Peste 2 min, textul apare ca avertisment.
- `hasLocation = false` se afișează și se trimite ca „fără locație”. Nu se trimite **niciodată** `0,0` și nu apar coordonate `0.00000, 0.00000`. Verifică toate căile: SMS-ul către contacte, payload-ul către server, mesajul BLE, ecranul E1 și alerta primită E4.
- SOS-ul pornit din navigare trece prin `SosSendScreen`, cu aceeași numărătoare și aceleași căi ca SOS-ul de pe hartă (`startSosFromScreen` din `services/sos/sos_flow.dart`), nu printr-o cale separată.
- Teste: unitare pentru payload și SMS fără locație; un widget test pentru SOS din navigare care trece prin `SosSendScreen`; un test pentru afișarea vârstei locației. Totul cu fake-uri; nicio rețea reală.
- Dacă vreun fișier SOS atins are peste 700 de linii (`sos_send_screen.dart` 941, `sos_banner_and_dialog.dart` 1794), întâi îl împarți doar prin mutare (pasul 1, cu testele existente verzi), apoi faci reparația.

În raport, listează exact fiecare fișier SOS atins și ce s-a schimbat în el, linie cu linie.

### 3. VF2-3 pas 1 — împărțirea navigării (cel mai mare pas)

`app/lib/routes/navigation_screen.dart` are **7 543 de linii**, iar `components/navigation/nav_stats_sheet.dart` are 1 045. Împarte-le după responsabilitate, în widget-uri, controllere și helper-e reale (fără `part`), fiecare sub 700 de linii, și scoate-le din `scripts/file_length_baseline.txt`.
- Capturile „before” se fac ÎNAINTE de orice modificare, pentru D01 (gata de plecare), D2 (în mers), D04 (pauză), D11 (înregistrare liberă) și meniul D02. Pentru D2 folosește simularea de mers pe care o are deja aplicația sau testele; dacă nu există, captura D01 + D11 + D02 ajunge.
- Codul SOS din navigare (inclusiv ce ai schimbat la taskul 2) doar se mută.
- Comparația before/after trebuie să dea 0 octeți diferiți sau doar antialiasing de hartă.
- Rulează și `flutter build ios --simulator --debug` și pornește o navigare pe simulator, ca să verifici că nu apare `MissingPluginException` sau vreo eroare în log.

### 4. VF2-3 pas 2 — redesign-ul navigării (D01, D2, D04, D06, D11)

După „Ranked fix list” punctul 1 și tabelele D01, AppNavigare D2, D02, D04, D06 și D11 din `app-B.md`:
- D01, înainte de start: doar pastila „GPS bun” / „GPS slab”; fără banner de instrucțiuni și fără alerte de apus până la Start. Foaia are două numere mari („0:00 timp”, „0,0 km distanță”), cardul traseului (poză de 56 px, nume, statistici, chevron), pastila mint „Baterie 82 % · ajunge pentru ~9 h” și butonul „Start” (iconiță play, 56 px, forest, pe toată lățimea). Permisiunile pentru notificări și pentru locație „mereu” se cer aici, cu o explicație de un rând, nu în mijlocul pornirii.
- D2, în mers: banner închis la culoare (`HiikoTokens.ink`) cu săgeata de viraj („În 350 m, la dreapta” / „Spre … · cruce roșie”). Un singur cip de stare odată, cu prioritatea SOS / GPS pierdut > apus > calibrare; cipul stă în header-ul foii, nu pe hartă. Foaia are trei numere mari (rămas, până sus, altitudine), cu eticheta dedesubt. Scoți rândurile duplicate, rândul de 4 tab-uri și butonul lat „Marchează reper”. Jos, două butoane de 52 px: „Pauză” (tonal) și „Termină” (`ink`). În dreapta, o singură coloană: SOS și Grup (doar iconiță). 3D, straturile și punctul nou se mută în meniul „…”. Fără scală.
- Ieșirea nu mai pierde niciodată tura fără întrebare: „Termină” și X duc la confirmare, iar o înregistrare de 0 m se pierde doar după confirmare explicită (bug din „Bugs and oddities”).
- D04, pauza: harta rămâne vizibilă; sus, pastila închisă „‖ Pauză · 0:12”; statisticile din foaie apar estompate; rândul de info „Timpul e oprit. Locația live merge mai departe.”; butoanele „Termină” (tonal, nu roșu) și „Continuă” (forest, play).
- D06, apusul: o singură alertă, ca un card jos (fundal în nuanță `warning`, nu roșu plin): „Apune în 1 h 10.” / „Până jos ai nevoie de 2 h 20.”, cu sfatul într-o casetă mint și butoanele „Arată coborârea” și „Am lanternă, continui” (amână 30 min). Scoți cele două cipuri de apus. Ora apusului vine dintr-o singură sursă.
- D11, înregistrarea liberă: pastila de sus „● Se înregistrează · 1:24:10” (calibrarea GPS apare ca a doua linie în ea). Trei statistici (distanță, urcare, viteză). Butoanele „Pauză” și „Termină”. În dreapta rămân doar straturile, localizarea și SOS.
- D02, meniul: listă simplă cu separatoare, valoarea în dreapta (forest bold) și chevron. Rândul „Activitate” dispare; adaugi rândul „Grupul”.

Capturi `_after` pentru fiecare board, plus build și o navigare pe simulator, fără erori în log.

### 5. VF2-4 — ecranul Eu (G0)

După AppEu G0 din `app-C.md`: dalele „Hărți fără net”, „Salvate” și „Turele mele”, apoi „Grupul meu” și „Contact de urgență”. Pasul 1 (împărțirea) se face doar dacă vreun fișier atins are peste 700 de linii.

### 6. VF2-5 — Comunitate (E7) și comentariile (E06)

După AppReels E7 și E06 din `app-C.md`: tab-ul „Recente”, butonul alb „Vezi traseul”, rail-ul lateral. E06 arată comentariile postării, nu recenziile traseului. Nu se postează, nu se dă like și nu se comentează nimic pe un server live.

### Nu intră în rularea asta

- Redesign-ul vizual SOS E1–E4 (VF2-6b): rămâne după testul pe teren, ca SOS-ul să nu se schimbe vizual în noaptea dinaintea ieșirii pe munte.
- Fazele 3, 4 și 5.

## Raportul final

Când termini (sau te oprești), lași:
- toate rândurile din Progress actualizate (taskurile 1–6);
- o secțiune „Rămase vs canvas” per task;
- lista exactă a fișierelor SOS/BLE atinse (trebuie să fie doar cele de la taskul 2 și mutările de la taskul 3);
- poarta finală completă: analyze, test, check-file-length, sha-ul Podfile.lock, build iOS simulator;
- simulatoarele oprite.
