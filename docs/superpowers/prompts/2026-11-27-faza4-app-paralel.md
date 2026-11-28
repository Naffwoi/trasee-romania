# Faza 4 — ecranele lipsă din aplicație, în paralel (2026-11-27, noaptea)

Prompt pentru a treia sesiune Antigravity. Lucrezi **doar** în folderul separat
`/Volumes/SSD extern/Proiecte/Maps-vf4-app`, pe ramura `feat/vf4-app` (pornită din commit-ul `9fb04cc5`).
Altă sesiune Antigravity lucrează în același timp la aplicație în `/Volumes/SSD extern/Proiecte/Maps`, pe ramura `feat/accounts`: corecturi la navigare, la vremea din C01 și la Comunitate. **Nu atingi folderul acela și nu schimbi ramura.**

Lucrezi toate taskurile în ordine, **fără să te oprești pentru verificare** între ele. Claude verifică la final (sau când proprietarul scrie „verifica”).

## Citește întâi

- `docs/superpowers/plans/2026-11-26-wave-vf-visual-fidelity.md`: „Phase 4: missing and unwired screens”, regula de 700 de linii și regulile generale. Tabelul Progress și notele de review NU le editezi.
- Specificațiile: `docs/superpowers/research/2026-11-26-audit/vf/app-A.md`, `app-B.md`, `app-C.md`, `app-D.md` (listele ordonate) și `SUMMARY.md`.
- Modelele: `docs/superpowers/research/2026-11-26-audit/vf/shots/{A,B,C,D}/<Board>_canvas.png`.

## Reguli (obligatorii)

1. **Fișiere interzise** (le atinge cealaltă sesiune sau sunt de siguranță):
   - `app/lib/components/navigation/**`, `app/lib/routes/navigation*`, `app/lib/services/navigation/**`;
   - `trail_weather_light_card.dart`, `trail_environment_section.dart` și orice fișier de vreme din pagina traseului;
   - `app/lib/components/community/**`, `app/lib/routes/community*`;
   - `app/lib/services/sos/**`, `app/lib/services/ble/**`, `app/lib/components/sos/**`, `nav_sos_*`;
   - `db/`, `web/`, `deploy/`, `app/ios/Podfile`, `app/ios/Podfile.lock`.
   
   Dacă un task are nevoie de unul din ele, faci doar partea care nu-l atinge și notezi restul la „Rămase”.
2. Orice fișier atins are cel mult 700 de linii (`make check-file-length`). Un ecran **existent** care trece de 700 se împarte întâi fără schimbare vizibilă (capturi before/after identice), apoi se refacere. Ecranele **noi** se fac direct după canvas, în fișiere mici, o responsabilitate per fișier, fără `part`.
3. Fără culori hardcodate (`Color(0x…)`) în fișierele noi: folosești tokenurile hiiko existente. Fără `isRo` noi: toate textele trec prin `app_ro.arb` / `app_en.arb`. **Cheile noi le adaugi la finalul fișierelor arb, grupate**, ca unirea cu cealaltă ramură să fie simplă.
4. Texte în română, simple; numere în format RO (`9,5 km`, `1 420 m`, `2 h 38`); „hiiko” cu literă mică; fără auriu; stil AllTrails.
5. Date: nu inventezi. Dacă un ecran cere date pe care aplicația nu le are, ascunzi elementul sau arăți o stare goală cinstită și notezi la „Rămase”. Nu trimiți nimic la servere live: fără SOS, fără recenzii, fără postări, fără conturi create pe `maps.skillfy.ro` sau `trasee.skillfy.ro`. Pentru capturi cu date folosești fixture-uri locale sau mock-uri în teste.
6. iOS: **niciodată `pod install`**. `app/ios/Pods` e deja copiat; sha256 pentru `Podfile.lock` trebuie să înceapă cu `fae2397b`. **Un singur simulator**, altul decât cel al celeilalte sesiuni (folosește `iPhone 18`, nu `iPhone 18 Pro`), oprit la final. Cheile stau doar în `~/.config/hiiko/*.env`: nu le afișezi și nu le scrii în fișiere.
7. Permisiuni (locație, notificări, Bluetooth, mișcare) se cer **doar după ecranul care explică de ce**, niciodată la pornire.
8. Fără commit, fără push, fără deploy.
9. Capturi în `docs/superpowers/research/vf-shots/VF4-<n>/`: `<Board>_canvas.png` (copiat), `<Board>_after.png` pe simulator, `ro-RO`, ora 09:41; plus `split/` unde a fost cazul și o captură în mod întunecat per task.
10. Poarta după FIECARE task, înainte să treci mai departe:
    - `cd app && flutter analyze --no-fatal-infos`: 0 erori, 0 avertismente, cel mult 130 info (acum sunt 77);
    - `flutter test -j 4`: 0 eșecuri;
    - `make check-file-length` din rădăcină: OK;
    - `shasum -a 256 app/ios/Podfile.lock`: începe cu `fae2397b`;
    - `git diff --stat -- app/lib/services/sos app/lib/services/ble`: gol;
    - build iOS pe simulator OK.
    Dacă poarta pică, repari înainte să treci mai departe.

## Taskuri, în ordine

### VF4-1 — Pornirea: splash A01, onboarding A02–A11, login A12
Onboarding accesibil de la prima pornire (și din Setări, „Vezi din nou prezentarea”). A10 consimțământul explicit, A11 explicația dinaintea cererii de notificări; locația și Bluetooth se cer pe ecranele lor, după explicație. Login A12 folosește doar fluxul de autentificare existent (aceleași căi și aceleași apeluri), nu schimbi autentificarea. Onboarding-ul se vede o singură dată (flag local), cu „Sari peste” pe fiecare ecran.

### VF4-2 — Subpaginile traseului: C02/C03, C04, C05, C07, C08/C09
Recenzii (C02 lista, C03 scrie o recenzie; trimiterea doar prin API-ul existent, testată cu mock), galeria C04, „Cum ajungi” C05 (gară, parcare, din datele existente), foaia de descărcare C07 deschisă din butonul „Hărți fără net” din bara de jos (doar legătura din `trail_sticky_cta_bar.dart`, fără alt redesign acolo), C08 „Înainte să pleci” și C09 grupul. **C06 (vremea) NU intră.**

### VF4-3 — Eu: G02/G03 Salvate, G04 Turele mele, G05 hărți offline, G06 setări, G07 contacte
G06 setările regrupate (secțiuni simple, etichete clare). G07 mai multe contacte de urgență: **doar UI peste stocarea existentă de contacte**; dacă SOS-ul ar trebui schimbat ca să folosească mai multe contacte, nu-l schimbi: salvezi lista, primul contact rămâne cel folosit de SOS, și notezi la „Rămase”.

### VF4-4 — Cardurile de alertă H01–H05
Componente separate, cu teste de widget și o pagină de previzualizare internă (doar în debug). Le legi doar în locurile din afara navigării (harta, pagina traseului). Legarea în navigare rămâne pentru după teste: notezi exact unde ar intra.

### VF4-5 — Jurnalul: S01 pe hartă, S04, S08, S09, I04, I07
S01 pe hartă (strat sau intrare din harta principală, fără să atingi navigarea), plus ecranele lipsă S04, S08, S09, I04, I07 după canvas.

### Nu intră în rularea asta
C06 vremea; D08–D10 și D14 (după tură); legăturile D3 „înregistrează → I01”; câmpul `visibility` pentru publicare (cere schimbare în baza de date); redesign-ul SOS VF2-6b; Live Activity D05.

## Raportul

Doar în `docs/superpowers/plans/vf4-progress.md` (îl creezi), cu un rând per task:
- stare;
- fișiere cu numărul de linii (înainte → după, la cele existente);
- capturi;
- poarta;
- „Rămase vs canvas”.
La final: poarta completă și lista cheilor noi din arb. Simulatorul îl oprești.
