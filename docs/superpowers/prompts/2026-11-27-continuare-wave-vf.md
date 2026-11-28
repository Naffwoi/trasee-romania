# Prompt de continuare: Wave VF (hiiko), 2026-11-27

Copiază tot ce e sub linie într-un chat nou.

---

Continui un proiect în desfășurare. Citește acest mesaj în întregime înainte să faci ceva.

## Proiectul

- **hiiko**: aplicație de drumeție pentru munții României. Repo: `/Volumes/SSD extern/Proiecte/Maps`, branch `feat/accounts`.
  - `app/`: Flutter (iOS și Android), pachetul Dart se numește `hiiko`, id-ul `ro.hiiko.app`;
  - `web/`: SvelteKit, live pe https://maps.skillfy.ro;
  - `db/`: Go/PocketBase.
- Proiectul pornește din wanderer (AGPL-3.0). Codul intern a fost redenumit complet. Atribuirea AGPL rămâne în README, `about.md` și în ecranul Despre.

## Regulile proprietarului (obligatorii)

- Răspunzi mereu **în română**. „hiiko” se scrie mereu cu literă mică. Fără auriu; aspect în stilul AllTrails; etichete simple, în română.
- **Antigravity implementează. Tu (Claude) planifici, verifici vizual și accepți sau trimiți înapoi taskurile.** Nu scrii tu codul de produs. Când proprietarul scrie „verifica”, verifici ultimul task raportat de Antigravity.
- Faci commit doar când ți se cere. Momentan **nimic nu e salvat în git**: tot lucrul e necomis pe `feat/accounts`.
- Deploy doar cu „da” explicit de la proprietar.
- Nu rulezi niciodată `pod install` și nu atingi `app/ios/Podfile.lock`; sha-ul lui trebuie să înceapă cu `fae2397b`.
- Nu trimiți niciodată un SOS la `trasee.skillfy.ro` sau la vreun server live. Nu scrii date în producție fără `--dry-run` și fără acordul proprietarului.
- Cheile stau doar în `~/.config/hiiko/*.env`. Nu le afișezi și nu le pui în commit.
- Folosești cel mult 2 simulatoare deodată și le oprești după verificare: `xcrun simctl shutdown <id>`, apoi închizi aplicația Simulator.
- **Regula de 700 de linii:**
  - orice fișier atins de un task ajunge la cel mult 700 de linii;
  - verificarea se face cu `make check-file-length`, iar lista fișierelor vechi e în `scripts/file_length_baseline.txt`;
  - în Fazele 2–4, fiecare ecran se face în doi pași: (1) împărțire fără schimbare vizibilă, cu capturi before/after identice; (2) redesign după canvas;
  - codul SOS și BLE doar se mută, nu se editează.

## Sursa de adevăr

- **Planul:** `docs/superpowers/plans/2026-11-26-wave-vf-visual-fidelity.md`. Conține fazele, taskurile, regulile, tabelul „Progress (live)” și notele de review. Citește-l întâi.
- **Auditul față de canvas:**
  - rezumatul: `docs/superpowers/research/2026-11-26-audit/vf/SUMMARY.md`;
  - detaliile: `app-A.md`, `app-B.md`, `app-C.md`, `app-D.md` și `web.md`, în același folder;
  - perechile de capturi: `vf/shots/{A,B,C,D,W}/<Board>_canvas.png` lângă `_app.png` sau `_site.png`.
- **Capturile taskurilor:** `docs/superpowers/research/vf-shots/<task>/`.
- **Graful graphify:** în `graphify-out/` (pentru întrebări despre cod: `graphify query "..."`).

## Unde am rămas

| Etapă | Stare |
|---|---|
| Faza 0 (VF0-1…7) | ✅, publicată pe site |
| Faza 1 (VF1-1…6, VF1-1c) | ✅; partea de web e publicată pe maps.skillfy.ro |
| RC-0 (verificarea de 700 de linii) | ✅ |
| VF-R1, R2, R3, R3b (scos „wanderer”, id `ro.hiiko.app`, docs șterse, CI reparat) | ✅ |
| VF2-1 pasul 1 (`map_screen.dart` 2358 → 666 de linii) | ✅ |
| **VF2-1 pasul 2 (redesign-ul hărții principale)** | **promptul i-a fost dat lui Antigravity; urmează verificarea** |
| VF2-2…VF2-6 (pagina traseului, navigare, Eu, Comunitate, SOS la nivel critic) | ⏳ |
| Faza 3 (site), Faza 4 (ecranele lipsă), Faza 5 (curățenie) | ⏳ |

Ritmul real: Antigravity lucrează de vreo 6× mai repede decât estimările pentru un om. Mai sunt cam 45–50 de ore de lucru al agentului.

## Cum verifici un task („verifica”)

1. Citește rândul taskului din tabelul Progress și nota lui de review.
2. Verifică în cod ce s-a cerut: grep și diff, inclusiv regulile (Podfile.lock, SOS doar mutat, limita de 700 de linii).
3. Rulează testele în fundal:
   - `cd app && flutter analyze && flutter test`. Normal: 0 erori și 0 avertismente; cele ~130 de „info” sunt vechi.
   - `cd web && npx svelte-check --threshold error && npx vitest run`.
     - `request_body.node.test.ts` mai pică la rulare în paralel (ECONNRESET); rulat singur, trece.
     - `slope_aspect.test.ts` e un test de viteză care mai pică sub încărcare; rulat singur, trece.
   - Pentru `db`/Go: `go vet ./... && go test ./...`, plus `make plugins-test` și `make check-file-length`.
4. Uită-te la capturi: micșorează-le cu `sips -Z 900` și citește-le. La un pas de împărțire, compară imaginile:
   - convertește cu `sips -s format bmp`, apoi `cmp -l | wc -l`;
   - verifică și că fișierele noi au fost create după capturile „before”.
5. Pentru lucruri native, rulează `flutter build ios --simulator --debug` și pornește aplicația pe simulator; după aceea, oprește simulatorul.
6. Verdict: ✅ sau trimis înapoi, cu o listă exactă (fișier:linie). Actualizează rândul și adaugă o notă „review” în plan. Apoi dai, în română, promptul pentru următorul pas al lui Antigravity.

## Deploy pe site (doar cu „da”)

1. Build:
   ```bash
   cd web && source ~/.config/hiiko/mapillary.env && PUBLIC_MAPILLARY_TOKEN="$MAPILLARY_TOKEN" npm run build
   ```
2. Copie de rezervă pe server:
   ```bash
   ssh laptop-ts 'B=/var/www/maps.skillfy.ro/web; sudo rm -rf $B/build.prev && sudo cp -a $B/build $B/build.prev && sudo chown -R $(whoami) $B/build'
   ```
3. Urcă build-ul:
   ```bash
   rsync -a --delete build/ laptop-ts:/var/www/maps.skillfy.ro/web/build/
   ```
4. Repornește containerul web:
   ```bash
   ssh laptop-ts 'cd /var/www/maps.skillfy.ro/deploy && sudo docker compose --env-file ../.env -f docker-compose.prod.yml build web && sudo docker compose --env-file ../.env -f docker-compose.prod.yml up -d --no-deps --force-recreate web'
   ```
5. Verifică: `curl -H "Accept-Language: ja-JP" https://maps.skillfy.ro/` trebuie să conțină `lang="ro"` și să nu conțină `[CONTACT_EMAIL]`.

**Atenție la următorul deploy:**
- După VF-R2, aplicația, site-ul și serverul trebuie publicate **împreună**: OAuth folosește `hiiko://`/`hiiko-app`, iar tokenurile sunt `hiiko_key_`. Tokenurile API vechi trebuie create din nou.
- Pe server containerele se numesc încă `wanderer-*`. Trecerea pe fișierul compose nou (`hiiko-*`, rețeaua `hiiko`) se face toate trei deodată, doar cu acordul proprietarului.
- Pe telefoanele de test, aplicația cu id-ul nou se instalează separat; cea veche se șterge de mână.

## Rămase pentru lansare (în afara codului)

1. Test SOS pe telefoane reale, pe teren.
2. Server adevărat (acum rulează pe un laptop).
3. Publicarea codului sursă (AGPL).
4. Pregătirea pentru App Store și Google Play, plus review-ul lor.

## Primul pas acum

Spune-i proprietarului, pe scurt și în română, că ai preluat contextul și aștepți „verifica” pentru **VF2-1 pasul 2**. Nu verifica înainte să ți se ceară.
