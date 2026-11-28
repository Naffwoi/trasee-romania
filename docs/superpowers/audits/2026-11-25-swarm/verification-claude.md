# Verificarea raportului swarm (Wave L) — 2026-11-25

Verificat de Claude Code direct în cod, plus 3 agenți independenți care nu au văzut raționamentul auditorilor. Eșantion: toate cele 21 de constatări `high`, 10 intrări de cod mort, asset-urile `carpathians` și cifra „~4771 linii”.

## Concluzie

- **Disciplina auditului a fost bună:**
  - nu s-a modificat niciun fișier sursă (`git status` are tot 460 de intrări);
  - fiecare constatare are citat și dovadă;
  - 5 din 8 respingeri au venit din regula „citatul nu există”.
- **Faptele sunt aproape toate corecte:**
  - din 24 de constatări verificate, **0 sunt greșite de tot**;
  - **15 sunt reale**;
  - **9 sunt parțial corecte**, iar două dintre ele descriu greșit consecința (TRAIL-06, WEB-09).
- **Gravitatea e iar umflată**, ca la auditul din 23 noiembrie. Din 21 de constatări marcate `high`, doar **2** rămân `high`: CORE-01 și PLAN-02. Restul sunt `medium` sau `low`.
- **Rata de respingere de 2,6% e prea mică:**
  - verificatorii au controlat doar dacă citatele există, nu și cât de grave sunt efectele;
  - cele 118 constatări `medium` trebuie tratate ca „probabil reale, gravitate neverificată”.
- **Cifra „~4.771 linii de cod mort” e greșită:**
  - codul mort real înseamnă ~**2.765 linii**, dintre care o parte e folosită doar de teste și cere întâi rescrierea testelor;
  - restul de până la 4.771 vine din duplicări, care țin de Val 3, nu de ștergere.
- **Raportul are 9.886 de linii.** Secțiunea 3.1 (~8.900 de linii de dovezi) e de nefolosit pentru owner. Tabelul din §3 și secțiunile 4–11 sunt partea utilă.

## Constatările `high`, recalibrate

| ID | Verdict | Severitate reală | Esența |
|---|---|---|---|
| **CORE-01** | REAL | **high** | La un token expirat (nu la delogare), `_expireSession` golește `UserEntity`, iar `_flushOnce` șterge definitiv toate elementele din outbox ale utilizatorului (summit log-uri, editări, poze). Nu există test pentru trecerea „userA → null”. |
| **PLAN-02** | REAL | **high** | Comutatoarele SAC / pante abrupte apelează `switchProfile`: se șterge istoricul undo/redo și se rerutează segmentele off-grid și GPX. |
| NAV-02 | REAL | medium | Modul `minClimb` anulează rafinarea Valhalla a modului `shortestSafe` (aceeași generație). Rezultatul local DEM rămâne valabil. |
| PLAN-01 | REAL | medium | Ritmul se aplică de două ori (ex. 1,28² ≈ 1,64×) doar după ce utilizatorul schimbă setările; tab-urile arată durate diferite. |
| PLAN-03 | REAL | medium | Planificatorul pe mai multe zile nu primește niciodată cabane, apă sau DEM; comutatorul „lipește de cabane” nu face nimic. |
| MAP-03 | REAL | medium | Descărcarea pe masiv nu poate fi anulată în timpul unei arhive, progresul sare, iar lista de regiuni nu se reîmprospătează. |
| TRAIL-01 | REAL | medium | Sincronizarea Highlights suprascrie outbox-ul și pierde acțiunile adăugate în timpul sincronizării (fereastră de câteva secunde). |
| TRAIL-06 | PARTIAL | medium | Câmpul de titlu nu e legat la interfață. La turele libere se trimite `localId`; serverul acceptă, dar highlight-ul nu apare pe nicio pagină. Pierderea e silențioasă, nu o eroare 4xx cum spune raportul. |
| XDUP-07 | REAL | medium | `NavigationScreen` salvează o copie veche a preferințelor și anulează Sun Mode / offset-ul Peak Finder schimbate între timp. Concurența între 6 scriitori e exagerată. |
| XDUP-13 | REAL | medium (doar web) | Web: o fereastră de 12 s în loc de 30 s, iar marcajul „stale” de 99 m e acceptat ca sursă de tether. |
| XDUP-14 | REAL | medium (doar web) | Web: alertă off-trail declanșată de un singur fix greșit de peste 90 m; aplicația cere 3 fix-uri la rând. |
| XDUP-15 | PARTIAL | medium | Dart continuă „coasting”-ul de-a lungul traseului chiar când ești în afara lui și fără GPS; TS se oprește. Restul diferențelor sunt cosmetice. |
| XDUP-20 | PARTIAL | medium | În Dart, verificarea de stâncă la mutările cal/diagonale e mai slabă: stânca e detectată, dar la ~½ din panta reală, nu ignorată. `pathCostFactor` 0,35 vs 0,65 e **deliberat** (G3); nu le aliniați. |
| TRAIL-08 | REAL | low–medium | GPX-ul doar cu `<rte>` se exportă gol pe ceas, fără mesaj de eroare. Argumentele cu locale și firul UI sunt exagerate. |
| WEB-05 | REAL | low | `r.json()` e apelat de două ori doar pe calea de eroare: rezultă alt mesaj de eroare, nu un crash. |
| WEB-06 | REAL | low–medium | Extragerea obstacolelor rulează înainte de pragul de 15 m. Fix-ul înseamnă mutarea unei linii. |
| WEB-07 | REAL | low | ~1 ms/s la 1–3k puncte: consum de baterie pe web, nu blocaj. |
| WEB-08 | REAL | low | ~6k puncte după 30 km; actualizare la ~4 s. Cost minor. |
| WEB-09 | PARTIAL | low | Pe server se scurg doar preferințele de vizibilitate a categoriilor, corectate la încărcarea în browser. `list_store` nu se scurge. |
| PLAN-16 | PARTIAL | low | Bucla sare segmentele în afara ferestrei cu 2 comparații: ~10–50 µs. Doar curățenie. |
| XDUP-06 | PARTIAL | low | În Dart, fiecare fix folosește deja grila spațială. Scanările liniare apar doar la backtrack, cu limită de 1000 m, ocazional. |

## Cod mort (eșantion de 10)

- **Real, se poate șterge:**
  - `iconsMap` (doar liniile 4–992; fișierul rămâne);
  - 49 de chei ARB;
  - 6 componente Svelte (plus SVG-urile `empty_state_waypoint_*`);
  - 9 exporturi din store-uri web;
  - `deploy/nginx.trasee.conf`;
  - `listSearchProvider`;
  - `estimateFromGpx`;
  - callback-urile `BleMeshEngine`;
  - `SosRadioRouter.register` / `unregister`.
- **Folosit doar de teste, nu mort** (ștergerea cere rescrierea testelor):
  - `LibraryScreen`: `library_screen_remove_guard_test.dart` citește fișierul de pe disc;
  - PLAN-23, CORE-20, PLAN-26.
- **Asset-urile `assets/images/carpathians/` (8 JPEG, 2,1 MB) sunt reale de șters.** Singurele referințe sunt în `pubspec.yaml` și un test care verifică tocmai că nu sunt afișate.

## Ce trebuie corectat în planul din §9 al raportului

1. Val 1 înseamnă ~2,8k linii, nu 4,8k. Elementele folosite doar de teste trec într-un sub-stream separat, cu testele rescrise înainte.
2. Ordinea valurilor: **CORE-01 și PLAN-02 merg înaintea ștergerii de cod mort**. Sunt pierderi reale de date sau de muncă a utilizatorului.
3. XDUP-20: nu se aliniază `pathCostFactor`; se repară doar verificarea `sMid2` și cea pe diagonală în Dart.
4. XDUP-13 și XDUP-14 se repară **în web**: aplicația e varianta corectă.
5. Constatările `medium` neverificate (~100) se tratează ca bănuieli: fiecare stream le reverifică înainte să scrie testul.
