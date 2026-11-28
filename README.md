<p align="center">
  <img src="web/static/svgs/logo_text_two_line_dark.svg" alt="hiiko" height="160">
</p>

# hiiko

Aplicație mobilă și platformă web de drumeție pentru munții României: trasee marcate, hărți offline, navigație GPS, planificare de rute și unelte de siguranță (SOS).

## Structura repository-ului

- `app/` — aplicația mobilă Flutter (iOS și Android); vezi [app/README.md](app/README.md)
- `web/` — interfața web SvelteKit și API proxy
- `db/` — backend-ul Go (PocketBase), serviciile live, sincronizarea și runtime-ul de plugin-uri
- `plugins/` — plugin-uri WASM (Hammerhead, Komoot, Strava) și SDK-ul Go; vezi [plugins/README.md](plugins/README.md)
- `scripts/` — scripturi de întreținere și verificări automate
- `fixtures/` — date de test partajate (inclusiv corpusul GPX)

## Pornire rapidă

Copiază [`.env.example`](.env.example) în `.env`, completează variabilele necesare și pornește serviciile cu Docker Compose:

```bash
cp .env.example .env
docker compose up -d
```

Pentru rularea aplicației mobile, vezi instrucțiunile din [app/README.md](app/README.md).

## Verificări locale

```bash
make check
make plugins-test
```

## Licență și atribuire

hiiko este bazat pe [wanderer](https://github.com/open-wanderer/wanderer) (Flomp), AGPL-3.0. Vezi [LICENSE](LICENSE) pentru textul complet al licenței.
