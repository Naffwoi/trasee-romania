# 12 — Surse de poze gratuite / cu licență deschisă

Pentru hiiko (aplicație comercială, gratuită pentru utilizatori, iOS/Android/web). Nevoia: poze reale pentru 1 416 locuri din Carpații românești.

Toate paginile au fost citite pe **2026-11-26**. Codurile dintre paranteze drepte (ex. [U1]) trimit la lista „Surse citite” de la final. „neverificat” = pagina a fost blocată (403, JS) sau nu spune lucrul respectiv. Ce vine doar din rezultate de căutare, fără să fi citit pagina, e marcat tot „neverificat”.

Nu este consultanță juridică. Verificați licența fiecărei poze înainte de publicare.

## Tabel

| # | Site + URL | Licență | Uz comercial în aplicație | Atribuire obligatorie | Copie pe serverul nostru sau hotlinking | API | MCP server | Căutare după coordonate / loc | Conținut AI | Restricții relevante | Potrivire Carpați |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | Unsplash — unsplash.com | Unsplash License [U1] | da [U1] | Licența: nu [U1]. API: da, la fiecare afișare: fotograf + Unsplash, cu link spre profil și UTM [U2][U3] | Descărcare manuală: licența nu interzice. Prin API: **hotlinking obligatoriu** (`photo.urls`) și trimiterea evenimentului de descărcare (`download_location`) [U2][U3] | da; cheie; 50 cereri/oră în demo, 1 000/oră în producție [U4][U5]; API-ul e gândit pentru utilizare „non-automată” [U2] | Endpoint `https://mcp.unsplash.com/mcp` există (răspunde 401, cere OAuth) [U6]. Listat cu autor Unsplash, nivel „partner” [U7]. Nu apare pe unsplash.com/developers [U5]. Statutul oficial e **neverificat** | Nu se poate căuta după coordonate. Poza are `location.position` lat/lon la GET photo [U4] | Regulile de încărcare interzic AI — neverificat (văzut doar în căutare [U8]). Filtru în API: nu [U4] | Nu se vând poze nemodificate; nu se compilează poze pentru un serviciu similar sau concurent [U1]; nu se refac funcțiile de bază Unsplash; „Unsplash” nu apare în numele aplicației [U2] | **medie** — are coordonate pe poză, dar căutarea e doar după text, iar hotlinkingul e obligatoriu |
| 2 | Pexels — pexels.com | Pexels License [P1] | da [P1] | Licența: nu [P1][P3]. API: link vizibil spre Pexels; fotograful „când se poate” [P2] | Licența permite copia. API: documentația nu spune nimic despre hotlinking [P2]. Termenii interzic copierea „bulk, large-scale or systematic” fără acord și scrapingul [P3] | da; cheie; 200/oră, 20 000/lună, se poate cere mai mult [P2] | Oficial: nu am găsit. Comunitate: mcpservers.org/servers/hanoak/pexels-mcp-server (din căutare) | nu [P2] | Încărcarea de conținut AI e interzisă (7B) [P3]. Filtru: nu [P2] | Fără sugestia că oamenii sau brandurile din poză recomandă produsul; fără redistribuire pe alte site-uri de stock; nu se folosesc ca marcă [P1]; nu se compilează pentru un serviciu concurent [P3] | **mică** — nu are geodate, doar poze generice |
| 3 | Pixabay — pixabay.com | Content License Pixabay [X2][X3] | da, cu excepții: conținutul cu mărci sau logo-uri nu se folosește comercial [X2] | Licența: nu [X2]. API: sursa trebuie arătată când se afișează rezultate [X1] | API: **hotlinkingul permanent e interzis**; pozele se descarcă pe serverul propriu; cache obligatoriu 24 h; URL-urile `webformatURL` expiră în 24 h [X1] | da; cheie; 100 cereri / 60 s; maximum 500 rezultate pe căutare; descărcările în masă sunt interzise [X1] | Oficial: nu am găsit. Comunitate: mcpservers.org/ja/servers/Unlock-MCP/pixabay-mcp-server (din căutare) | nu [X1] | Există; trebuie marcat la încărcare (7B) [X3]. API-ul nu are filtru AI [X1] | Nu se vinde „standalone”; nu se folosește înșelător; scrapingul și copierea sistematică sunt interzise; nu se folosește pentru un serviciu concurent [X3] | **mică** — nu are geodate; are conținut AI pe care nu îl putem filtra |
| 4 | Magnific (fost Freepik, redenumit 28.04.2026) — magnific.com | Licența Magnific (Terms of Use) [M1] | condiții: utilizatorii gratuiți pot folosi doar cu atribuire. Pagina de prețuri spune, după căutare, „doar uz personal” — neverificat [M2] | da, pentru utilizatorii gratuiți (8.1) [M1]. Textul exact al atribuirii: neverificat [M2] | neverificat. La încetarea licenței, toate copiile se distrug [M1] | există „API Services Terms” separat; conținutul nu a fost citit — neverificat [M1] | neverificat | neverificat | Există (Magnific Originals sunt marcate AI; eticheta nu se scoate) [M1]. Filtru: neverificat | Nu se folosește ca element principal într-o aplicație revândută; nu se folosește în mărci; nu se sugerează garanția firmei; nu se folosește pentru antrenare AI [M1] | **mică** — mult AI și stock generic, nu are geodate |
| 5 | Wikimedia Commons — commons.wikimedia.org | Licența fiecărui fișier (CC0, CC BY, CC BY-SA, PD etc.) [W1] | da, dacă licența fișierului o permite; pentru persoane poate fi nevoie de acordul lor [W1] | de obicei da: autor, licență, link spre licență, după cum cere fiecare licență [W1]. La BY-SA, opera derivată rămâne BY-SA [W1] | **Copia proprie e calea normală.** Hotlinkingul e posibil, dar nerecomandat [W1] | da (MediaWiki API, fără cheie). User-Agent descriptiv cu contact, altfel 403 [W2]. Limitele: neverificat [W5]. Pentru volum comercial mare: Wikimedia Enterprise [W5] | Oficial: nu am găsit. Comunitate: mcpservers.org/servers/yanexr/wikimedia-image-search-mcp (din căutare) | da — `list=geosearch` cu `gscoord`/`gsradius`; GeoData e instalat pe Commons [W4]. Scriptul nostru îl folosește deja | Este permis, cu `{{PD-algorithm}}` și categorii „AI-generated images…” [W3]. Filtru: doar prin categorii [W3] | Drepturi de imagine, mărci, drepturi morale [W1]. Fundația nu garantează statutul licenței [W1] | **mare** — poze geolocalizate în Carpați, licențe libere |
| 6 | Openverse — openverse.org | Agregator; licența e cea a sursei [O1] | condiții: Openverse **nu verifică** licențele; verificarea e obligația noastră; poate cere taxe pentru uz comercial sau intens [O1] | da, pentru operele CC [O1]. Produsul trebuie să spună că folosește Openverse și că nu e aprobat de ei [O1] | Depinde de sursă și de termenii ei [O1] | da; anonim sau cu OAuth (tier „standard” la autentificare) [O2]. Cifrele limitelor anonime: neverificat | nu am găsit (din căutare) | Căutare geo: neverificat; documentația nu o arată | neverificat | Fără scraping; fără ocolirea limitelor de rate [O1] | **medie** — acoperă Flickr și Commons, dar potrivirea e doar după text |
| 7 | Flickr (CC / Public Domain / The Commons) — flickr.com | Per poză: CC BY, BY-SA, BY-ND, BY-NC*, CC0, Public Domain Mark [F6]; The Commons: „No known copyright restrictions” [F3] | Licență: da doar pentru CC BY, BY-SA, CC0, PDM. API: **aplicația comercială cere cheie comercială aprobată**, eventual cu taxă [F1][F5] | da pentru CC BY/BY-SA. API: notă obligatorie „This product uses the Flickr API but is not endorsed or certified by SmugMug, Inc.” [F1] | Licența CC permite copia. API: cache doar pentru „perioade rezonabile” [F1], maximum 24 h [F4]; pozele devenite private și cererile autorului se scot în 24 h [F1]. **Conflict** cu stocarea permanentă — trebuie lămurit la cererea cheii comerciale | da; cheie; sub 3 600 cereri/oră [F4]; maximum 30 poze afișate pe pagină; aplicația nu are voie să copieze Flickr [F1] | nu am găsit (din căutare) | **da**: `lat`/`lon`/`radius` (max 32 km), `bbox`, `has_geo`, `accuracy` 1–16, `license`, `is_commons` [F2]. O căutare geo fără alt filtru întoarce doar ultimele 12 h [F2] | neverificat [F1] | The Commons: instituțiile nu garantează domeniul public [F3]. Nu se folosește „flickr” în hostname [F1] | **mare** — geotag precis și multe poze montane, dar cere aprobare comercială |
| 8 | Mapillary — mapillary.com | CC BY-SA 4.0 în general; unele seturi au altă licență [MP1] | condiții: uzul comercial e limitat la scopurile din secțiunea 12 și cere măsuri anti-reidentificare (fețe, numere) [MP1] | da. Dacă servim pozele de pe serverul nostru: logo Mapillary + link [MP1] | Dacă se descarcă poze individuale și le servim noi, se aplică regula de atribuire de mai sus [MP1]. Altă regulă de cache: neverificat | da; token; 10 000 căutări/min, 60 000 entity/min [MP2] | neverificat | **da**: `lat`/`lng`/`radius` (max 50 m) sau `bbox` < 0,01° [MP2] | neverificat | Aplicația trebuie să adauge ceva, nu doar să redistribuie; fără scraping [MP1] | **medie** — poze street-level, bune la cabane și puncte de start, slabe la vârfuri |
| 9 | Kaboompics — kaboompics.com | neverificat (pagina dă 403) | neverificat (căutarea spune da) | neverificat (căutarea spune nu) | neverificat | neverificat | neverificat | neverificat | Căutarea spune că licența interzice folosirea pozelor pentru AI — neverificat | neverificat | **mică** — lifestyle, nu peisaje din RO |
| 10 | Burst (Shopify) — shopify.com/stock-photos | „Shopify Some Rights Reserved” [B1] (+ CC0, din căutare) | da [B1] | nu [B1] | Licența nu interzice [B1] | nu am găsit | nu am găsit | nu | neverificat | Nu se vinde în nicio formă; nu se compilează pentru un serviciu concurent; nu se atribuie greșit autorul [B1] | **mică** — stock generic |
| 11 | StockSnap — stocksnap.io | CC0 (din căutare) — neverificat (403) | neverificat | neverificat | neverificat | neverificat | neverificat | nu | neverificat | neverificat | **mică** |
| 12 | Gratisography — gratisography.com | Gratisography Free Photo License [G1] | da [G1] | nu (cerută ca apreciere) [G1] | Licența permite folosirea; redistribuirea e interzisă, inclusiv în „apps” sau către alții [G1] | nu [G1] | nu | nu | da: există colecția „AI Generated” [G1] | Fără redistribuire; fără sugestii de endorsement; poate implica mărci sau drepturi de imagine [G1] | **mică** — umor, stock |
| 13 | Life of Pix — lifeofpix.com | neverificat (pagina cere JS) | neverificat | neverificat | neverificat | neverificat | neverificat | nu | neverificat | neverificat | **mică** |
| 14 | Picjumbo — picjumbo.com | Termeni proprii (FAQ & Terms) [PJ1] | da; dar o bibliotecă de imagini într-un SaaS sau plugin cere „Photo Redistribution plan” [PJ1] | nu [PJ1] | **Hotlinkingul e interzis**; copia e permisă, dar nu ca fișier redistribuit [PJ1] | nu [PJ1] | nu | nu | da: are categoria „AI Images” [PJ1] | Unele poze nu au model/property release; pot apărea mărci [PJ1] | **mică** |
| 15 | Negative Space — negativespace.co | CC0 [N1] | da [N1] | nu [N1] | Licența permite (CC0) [N1] | nu | nu | nu | neverificat | Utilizatorul verifică singur siguranța folosirii [N1] | **mică** |
| 16 | Reshot (Envato) — reshot.com | — | — | — | — | — | — | — | — | **Închis în ianuarie 2026**; descărcările vechi rămân sub licența veche [R1] | **nu se folosește** |
| 17 | Rawpixel (domeniu public) — rawpixel.com | neverificat (403) | neverificat | neverificat | neverificat | neverificat | neverificat | neverificat | neverificat | neverificat | **mică** — mai ales arhive, nu Carpații |
| 18 | Vecteezy (Free) — vecteezy.com | Free License [V1] | condiții: „personal and some commercial”; licența e pentru un singur utilizator [V1] | da, autorul [V1] | Fără redistribuire „in a tool or template”; utilizatorul final nu trebuie să poată extrage fișierul [V1] — riscant pentru o aplicație | există „Developer API”; termenii: neverificat [V1] | neverificat | neverificat | Antrenarea AI nu e permisă [V1]. Etichetă AI: neverificat | Fără NFT; regulile despre logo sunt contradictorii [V1] | **mică** — licența nu se potrivește unei aplicații |
| 19 | Canva (poze gratuite) — canva.com | neverificat (403) | neverificat | neverificat | neverificat | neverificat | neverificat | nu | neverificat | neverificat | **mică** |
| 20 | Adobe Stock — colecția gratuită — stock.adobe.com | Licență Standard Adobe Stock [A1]; regulile colecției gratuite: neverificat (403) | da, în general, pentru Standard [A1] | nu, cu excepția „Editorial Use Only” [A1] | Fișierul nu se distribuie standalone [A1] | API: neverificat | neverificat | neverificat | Pagina tratează și conținutul generat [A1]; filtru: neverificat | Merchandise numai cu Extended [A1] | **mică** |
| 21 | Europeana — europeana.eu | Per obiect (`edm:rights`); metadatele sunt CC0 [E1] | după rights statement [E1] | după rights statement; creditarea furnizorului e încurajată [E1] | după rights statement [E1] | da; cheie obligatorie; cheia personală nu e pentru producție, trebuie „project key” [E1] | neverificat | neverificat | neverificat | Cheia nu se dă terților; volumul poate fi limitat [E1] | **mică** — patrimoniu, câteva vederi vechi |
| 22 | Romsilva / parcuri naționale administrate — rosilva.ro | „Toate drepturile sunt rezervate” [RO1] | nu fără acord scris | — | — | nu | nu | nu | — | Avem nevoie de permisiune explicită | **mare ca acoperire, dar fără licență** — doar prin acord |
| 23 | Parcul Național Retezat — retezat.ro | Nicio licență pe pagină [RO3] → drept de autor implicit | nu fără acord (contact: office@retezat.ro) [RO3] | — | — | nu | nu | nu | — | Avem nevoie de permisiune | la fel ca 22 |
| 24 | Salvamont România — salvamontromania.ro | „Toate drepturile rezervate” [RO2] | nu fără acord | — | — | nu | nu | nu | — | Avem nevoie de permisiune | la fel ca 22 |

\* Licențele NC (NonCommercial) și ND (NoDerivatives) nu sunt bune pentru noi. NC interzice uzul comercial. ND interzice decupajele și redimensionarea agresivă, care sunt adaptări.

## Ce folosim pentru ce

1. **Poza unui traseu sau loc anume** (vârf, vale, lac, cascadă, chei, cabană) trebuie să arate locul real. O acceptăm doar dacă:
   - are coordonate (geotag, EXIF, `location.position`) în pragul de distanță de mai jos; **sau**
   - are numele locului în titlu sau descriere **și** coordonate care confirmă locul. Potrivirea doar după nume nu ajunge.
   - Surse bune pentru asta: Wikimedia Commons, Flickr (doar CC BY, BY-SA, CC0, PDM), Mapillary (cabane, puncte de start) și, ca a doua opțiune, Unsplash (doar dacă are `location.position`).
2. **Ecrane generale și site** (onboarding, fundaluri, „Despre”, blog): stock generic de pe Unsplash, Pexels, Pixabay sau Burst. Nu îl prezentăm ca fiind un loc anume. Fără poze în care oameni sau mărci par să recomande hiiko [P1][X3].
3. **Imaginile generate cu AI nu se folosesc niciodată pentru un loc real.** Pe Commons sărim fișierele cu `{{PD-algorithm}}` sau din categoriile „AI-generated” [W3]. Pe Pixabay, Gratisography, Picjumbo și Magnific nu putem exclude sigur conținutul AI prin API, deci nu le folosim pentru locuri.
4. **Nu folosim:** Reshot (închis), Vecteezy Free (licență pentru un singur utilizator, fără redistribuire în tool-uri), sursele românești fără licență, fără un acord scris.

## Ordinea de căutare recomandată pentru scriptul de poze

### Ce face acum `scripts/enrich_trail_photos_commons.py`
- Pasul 1: poză curată locală dacă un cuvânt-cheie apare ca **cuvânt întreg** în nume sau locație **și** traseul e la cel mult 25 km de centroid (`CURATED_MAX_DISTANCE_M`).
- Pasul 2: Commons `geosearch` în jurul punctului de start al traseului (`lat`/`lon`), cu rază implicită de 4 000 m (min 500, max 10 000) și doar în cutia României. Exclude titlurile cu svg, hartă, stemă, logo etc. Cere minimum 640×400 și o licență care conține cc0, cc-by, cc by, public domain sau pd. Ia **cel mai apropiat** candidat valid.
- Pasul 3: Openverse după numele traseului (`license_type=commercial,modification`). Acceptă dacă titlul are măcar un cuvânt de 4+ litere comun cu numele sau locația. **Nu verifică distanța.**
- Salvează în `trails.photo_credits`: `file`, `author`, `license`, `source_name`, `source_url` (pagina sursei) și, opțional, `image`.

### Probleme observate (doar raport, fără modificări)
- La Openverse, un cuvânt comun ca „valea”, „lacul” sau „cabana” poate potrivi un alt loc. Lipsește verificarea de coordonate.
- `is_free_license` (`scripts/enrich_trail_photos_commons.py:112-118`) respinge deja orice licență care conține `nc` sau `nd`, deci „CC BY-NC-SA” nu trece. Verificarea se face pe subșiruri, așa că o sursă nouă (ex. Flickr, care dă licențele ca ID-uri numerice) trebuie să-și traducă licența într-un nume clar înainte de verificare. (Corectat de Claude Code la verificare, 2026-11-26.)
- Nu salvăm URL-ul fișierului original, URL-ul licenței, data descărcării și nici distanța sau coordonatele pozei.

### Ordine propusă
1. **Wikimedia Commons geosearch** (rămâne primul pas). Rază: vârf, lac, cascadă ≤ 1,5 km față de punctul locului; vale sau chei ≤ 1 km față de linia traseului; cabană ≤ 300 m.
2. **Flickr** `flickr.photos.search` cu `lat`/`lon`/`radius`, `has_geo=1`, `accuracy ≥ 12`, `license` = doar CC BY, CC BY-SA, CC0, PDM, plus `min_taken_date` (obligatoriu, altfel primim doar ultimele 12 h) [F2]. **Înainte de pornire:** cheie comercială aprobată și acord scris pentru stocarea permanentă, pentru că termenii limitează cache-ul la 24 h [F1][F4][F5].
3. **Mapillary** doar pentru cabane, refugii și puncte de start: rază ≤ 50 m [MP2]. Pentru pozele servite de pe serverul nostru, afișăm logo + link Mapillary [MP1].
4. **Openverse**, dar numai dacă pagina sursă dă coordonate în prag; altfel candidatul merge la revizie manuală.
5. **Unsplash**, numai cu `location.position` în prag. Imaginea se încarcă de pe URL-ul Unsplash (hotlink), se trimite `download_location` și se afișează creditul cu UTM [U2][U3]. Nu e o sursă pentru import în masă: API-ul e gândit pentru utilizare non-automată [U2].
6. Nimic găsit → logo-ul aplicației (cum face deja commitul a522f128), nu stock generic.

### Regula de potrivire
- Distanța se calculează cu haversine față de **locul numit** (vârf, lac etc., din OSM sau din baza noastră), nu doar față de startul traseului. Pragurile sunt cele de mai sus.
- Numele: fără diacritice, cuvânt întreg, **termenul distinctiv** (ex. „Omu”, „Bâlea”). Nu se iau în calcul cuvintele generice: vârful, valea, lacul, cascada, cheile, cabana, refugiul, munții, șaua.
- Sursă cu geotag: distanța e suficientă, numele dă doar bonus. Sursă fără geotag: nu se acceptă automat.
- Respingem licențele care conțin `nc` sau `nd`, fișierele AI (`PD-algorithm` sau categoriile AI) și pozele cu persoane în prim-plan, dacă se pot detecta.

### Ce salvăm pentru fiecare poză (`photo_credits`)
| câmp | exemplu / motiv |
|---|---|
| `file` | numele fișierului salvat la noi |
| `author` + `author_url` | cerute de CC BY/BY-SA și de Unsplash/Flickr |
| `license` + `license_version` + `license_url` | CC cere link spre licență [W1] |
| `source_name` | Wikimedia Commons / Flickr / Mapillary / Unsplash |
| `source_url` | pagina pozei (landing page) |
| `original_url` | URL-ul exact al fișierului descărcat (thumb sau original) |
| `fetched_at` | data descărcării (ISO 8601) |
| `photo_lat`, `photo_lon`, `dist_m` | dovada că poza arată locul |
| `title` | titlul original, pentru verificarea numelui |
| `modified` | da/nu (decupaj, redimensionare; contează pentru BY-SA și ND) |
| `hotlink_required` | true pentru Unsplash; atunci nu salvăm fișierul |

## Neverificat

- Unsplash MCP `https://mcp.unsplash.com/mcp`: endpointul există (401, cere OAuth) și e listat cu autor Unsplash ca „partner” pe un site terț. Pagina Unsplash nu îl menționează, deci nu e confirmat ca oficial.
- Unsplash: interdicția de a încărca poze AI (văzută doar în rezultate de căutare).
- Magnific: textul exact al atribuirii, dacă utilizatorii gratuiți au voie la uz comercial (pagina de prețuri spune, după căutare, „personal use only”), termenii API, filtrul AI, MCP.
- Openverse: limitele exacte pentru acces anonim și înregistrat, căutarea geo, filtrul AI, MCP.
- Flickr: dacă pozele CC descărcate prin API pot fi păstrate permanent, dincolo de cache-ul de 24 h; regulile despre AI.
- Mapillary: pagina de licențe din help center (403); regulile de cache.
- Kaboompics, StockSnap, Life of Pix, Rawpixel, Canva, Adobe Stock (colecția gratuită), Vecteezy API: paginile de licență sunt blocate (403 sau JS) sau termenii nu au fost găsiți.
- Europeana: căutarea geo și MCP.
- data.gov.ro / OGL-ROU 1.0: văzut doar în căutare; nu am găsit seturi de poze montane acolo.
- Site-urile de turism ale județelor: nu au fost verificate.
- MCP comunitar pentru Pexels, Pixabay și Commons: linkuri doar din rezultate de căutare; codul lor nu a fost verificat.

## Surse citite (toate pe 2026-11-26)

| cod | URL |
|---|---|
| U1 | https://unsplash.com/license |
| U2 | https://help.unsplash.com/en/articles/2511245-unsplash-api-guidelines |
| U3 | https://unsplash.com/api-terms |
| U4 | https://unsplash.com/documentation |
| U5 | https://unsplash.com/developers |
| U6 | https://mcp.unsplash.com/mcp (răspuns HTTP 401) |
| U7 | https://manufact.com/leaderboard/unsplash (site terț) |
| U8 | căutare: https://help.unsplash.com/en/articles/2534415-unsplash-submission-guidelines (pagina nu a fost deschisă) |
| P1 | https://www.pexels.com/license/ |
| P2 | https://www.pexels.com/api/documentation/ |
| P3 | https://www.pexels.com/terms-of-service/ |
| X1 | https://pixabay.com/api/docs/ |
| X2 | https://pixabay.com/service/license-summary/ |
| X3 | https://pixabay.com/service/terms/ |
| M1 | https://www.magnific.com/legal/terms-of-use |
| M2 | https://www.magnific.com/ai/docs/licenses-attribution (403; doar căutare) |
| W1 | https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia |
| W2 | https://foundation.wikimedia.org/wiki/Policy:Wikimedia_Foundation_User-Agent_Policy |
| W3 | https://commons.wikimedia.org/wiki/Commons:AI-generated_media |
| W4 | https://www.mediawiki.org/wiki/API:Geosearch |
| W5 | https://www.mediawiki.org/wiki/Wikimedia_APIs |
| O1 | https://docs.openverse.org/terms_of_service.html |
| O2 | https://wordpress.github.io/openverse-api/reference/api/authentication_and_throttling.html |
| F1 | https://www.flickr.com/help/terms/api |
| F2 | https://www.flickr.com/services/api/flickr.photos.search.html |
| F3 | https://www.flickr.com/commons/usage/ |
| F4 | https://www.flickr.com/services/developer/api/ |
| F5 | https://www.flickr.com/services/api/ |
| F6 | https://www.flickr.com/creativecommons/ |
| MP1 | https://www.mapillary.com/terms |
| MP2 | https://www.mapillary.com/developer/api-documentation |
| B1 | https://www.shopify.com/stock-photos/licenses/shopify-some-rights-reserved |
| G1 | https://gratisography.com/license/ |
| PJ1 | https://picjumbo.com/faq-and-terms/ |
| N1 | https://negativespace.co/license/ |
| R1 | https://elements.envato.com/learn/reshot-retiring |
| V1 | https://www.vecteezy.com/licensing-agreement |
| A1 | https://stock.adobe.com/api/license-terms |
| E1 | https://www.europeana.eu/en/rights/terms-of-use |
| RO1 | https://www.rosilva.ro/ |
| RO2 | https://www.salvamontromania.ro/ |
| RO3 | https://www.retezat.ro/ |

Pagini încercate și blocate (403, 404 sau JS): kaboompics.com/license, stocksnap.io/license, stocksnap.io/faq, lifeofpix.com/license, rawpixel.com/services/licenses, canva.com/policies/content-license-agreement/, helpx.adobe.com (Free collection FAQ), magnific.com/ai/docs/*, help.mapillary.com (Licenses), pro.europeana.eu (API), docs.openverse.org/api/reference/, openverse.org/about, vecteezy.com/api.
