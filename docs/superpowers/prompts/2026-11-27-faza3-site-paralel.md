# Faza 3 — site-ul, în paralel (2026-11-27, seara)

Prompt pentru a doua sesiune Antigravity. Lucrezi **doar** în folderul separat
`/Volumes/SSD extern/Proiecte/Maps-vf3-web`, pe ramura `feat/vf3-web` (pornită din commit-ul `a0b8557f`).
Altă sesiune Antigravity lucrează în același timp la aplicație (`app/`) în `/Volumes/SSD extern/Proiecte/Maps`, pe ramura `feat/accounts`. **Nu atingi folderul acela și nu schimbi ramura.**

Lucrezi toate taskurile în ordine, **fără să te oprești pentru verificare** între ele. Claude verifică totul la final (sau când proprietarul scrie „verifica”).

## Citește întâi

- `docs/superpowers/plans/2026-11-26-wave-vf-visual-fidelity.md`: secțiunea „Phase 3: site pages”, regula de 700 de linii și regulile generale (doar pentru context: tabelul Progress NU îl editezi, vezi mai jos).
- `docs/superpowers/research/2026-11-26-audit/vf/web.md`: toate secțiunile W0–W9, plus „Console and content bugs” și „Ranked fix list” (P0 1–4 sunt deja făcute în Fazele 0–1: header, RO implicit, footer fără `[CONTACT_EMAIL]`, culorile forest).
- Capturile: `docs/superpowers/research/2026-11-26-audit/vf/shots/W/<Board>_canvas.png` lângă `_site.png`.

## Reguli (obligatorii)

1. Atingi doar `web/`, plus `scripts/file_length_baseline.txt` (doar ștergi rânduri de fișiere `web/` care ajung sub 700) și fișierul de progres de mai jos. Nu atingi `app/`, `db/`, `deploy/` sau planul VF.
2. Orice fișier atins are cel mult 700 de linii (`make check-file-length`). Fiecare pagină se face în doi pași: (1) împărțire fără schimbare vizibilă, cu capturi before/after identice, făcute ÎNAINTE de orice modificare; (2) redesign după canvas.
3. Raportul îl scrii **doar** în `docs/superpowers/plans/vf3-progress.md` (îl creezi), cu un rând per task: stare, fișiere cu numărul de linii înainte → după, capturi, poarta, „Rămase vs canvas”.
4. Capturile le salvezi în `docs/superpowers/research/vf-shots/VF3-<n>/`: `<Board>_canvas.png` (copiat din audit), `<Board>_after.png` la 1440 px și `<Board>_mobile_after.png` la 390 px, plus `split/` pentru pasul 1. Faci și o captură în mod întunecat pe fiecare pagină refăcută.
5. Serverul de dezvoltare pornește pe portul **5180**, ca să nu se lovească de nimic din cealaltă sesiune. Față de orice server live (`maps.skillfy.ro`, `trasee.skillfy.ro`) doar citești: nu trimiți formulare de login sau înregistrare, nu postezi, nu dai like, nu trimiți SOS și nu scrii nimic. Cheile stau doar în `~/.config/hiiko/*.env`: nu le afișezi și nu le scrii în fișiere.
6. Fără commit, fără push, fără deploy. Fără simulatoare iOS (nu ai nevoie de ele).
7. Textele noi sunt în română, simple; numerele în format RO (`9,5 km`, `1 420 m`, `2 h 38`); „hiiko” se scrie cu literă mică; fără auriu; aspect în stilul AllTrails. Folosești tokenurile existente (forest, ink, mint, sage), nu culorile implicite din Tailwind.
8. Poarta după FIECARE task, înainte să treci la următorul:
   - `cd web && npx svelte-check --threshold error`: 0 erori;
   - `npx vitest run`: fără eșecuri (`request_body.node.test.ts` și `slope_aspect.test.ts` pot pica la rulare în paralel; rulate singure, trebuie să treacă);
   - `make check-file-length` (din rădăcina folderului): OK;
   - `cd web && npm run build`: reușește (fără token Mapillary e în regulă pentru build-ul local).
   Dacă poarta pică, repari înainte să treci mai departe.
9. Dacă ceva din canvas cere date pe care site-ul nu le are, nu inventezi: ascunzi elementul și îl notezi la „Rămase vs canvas”. Pozele de prezentare din `prelaunch_photos.ts` rămân până la lansare.

## Taskuri, în ordine

### VF3-1 — Acasă (W0) și mobil (W6)
„Ranked fix list” punctul 5: card hero cu căutare și buton „Caută”, rândul de statistici, 8 carduri „De ce hiiko” cu chip-uri, blocul mint „Toată harta”, carduri cu poze, blocul închis la culoare pentru aplicație, întrebări frecvente, footer subțire. Extrage componentele `app_cta.svelte`, `feature_card.svelte` și `stat_row.svelte`. La 390 px, după W06WebMobil.

### VF3-2 — Harta (W2) și viteza ei
„Ranked fix list” punctele 6–7 și secțiunea W01WebHarta:
- pe desktop, panoul cu lista de trasee în stânga;
- pastilele „Straturi” și „3D” cu text;
- clustere și traseu forest; etichete RO.
Viteză:
- controalele pentru altitudine, 3D și graticulă se încarcă doar când sunt folosite (lazy);
- TileJSON inline;
- sprite-ul și fonturile (glyphs) găzduite de noi;
- `Cache-Control` pe `/styles/*`;
- clusterele se cer la montarea hărții;
- reparat eroarea `direction-caret`.
Măsoară înainte și după (capturile `t1s…t12s` din audit sunt referința). Scrie în raport, pentru proprietar, regula de cache Cloudflare necesară, fără s-o aplici tu.

### VF3-3 — Pagina traseului (W3)
„Ranked fix list” punctul 8 și secțiunea W02WebTraseu:
- breadcrumb și grila de poze;
- blocul de header cu „Salvează” / „Trimite”;
- statistici în 4 celule;
- „Despre traseu”: doar textul descriptiv, fără liniile de metadate importate („Marcaj turistic:”, „Traseu:”, „Diferență de nivel:”, „Rețea:”, „Acces cu trenul:”), iar secțiunea se ascunde dacă nu rămâne text;
- „Ce zic drumeții” (la ≥ 3 recenzii);
- vremea și graficul de aglomerație;
- traseul forest.
Controalele hărții nu trebuie să stea sub header. Sub titlu se afișează masivul (de exemplu „Bucegi”), nu orașul de start.

### VF3-4 — Siguranță (W5), Aplicația (W4), Comunitate (W1)
Punctele 9–11. Pe pagina Siguranță textul despre SOS trebuie să fie corect față de aplicație:
- SOS fără locație trimite „fără locație”, nu coordonate 0,0;
- SMS-ul îl trimite utilizatorul, dintr-o apăsare;
- 112 e primul pas.
Nu promite nimic ce aplicația nu face.

### VF3-5 — Login și înregistrare (W6/W05), 404, pagina pentru familie (W8), navigarea pe web (W9)
Punctele 12–16. Login și înregistrare: aspect separat, fără header, câmpuri tip pastilă, linkuri forest. Butoanele OAuth folosesc doar căile existente (`hiiko://` / `hiiko-app`); nu schimbi fluxul de autentificare. Pagina pentru familie (W8) folosește tokenurile hiiko, markere cu inițiala, blocul „Sună 112” și nota de expirare.

## Raportul final

În `docs/superpowers/plans/vf3-progress.md`:
- toate rândurile VF3-1 … VF3-5;
- „Rămase vs canvas” per task;
- nota pentru proprietar despre regula de cache Cloudflare;
- poarta finală completă: svelte-check, vitest, check-file-length, build.
Serverul de dezvoltare de pe portul 5180 îl oprești la final.
