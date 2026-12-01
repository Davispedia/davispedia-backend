# Davispedia backend

This repository builds Davispedia's MediaWiki 1.46 image. 

## General setup for local development

Local development uses Docker Compose, SQLite, and a local checkout of the
frontend. Clone the repositories next to each other:

```text
parent-directory/
    davispedia-backend/
    davispedia-frontend/
```

The folder names matter because `compose.yml` mounts the frontend from
`../davispedia-frontend`.

Copy the example settings file and start MediaWiki:

```sh
cp LocalSettings.php.example LocalSettings.php
docker compose up -d
```

Apply MediaWiki and Cowlender database updates:

```sh
docker compose exec mediawiki php maintenance/run.php update --quick
```

The local site is available at <http://localhost:8080> (fronted by Anubis using
[anubis/botPolicies.yaml](anubis/botPolicies.yaml)). Useful checks are:

- Cowlender page: <http://localhost:8080/index.php/Special:Cowlender>
- Cowlender metadata API: <http://localhost:8080/rest.php/cowlender/v1/meta>

You can also check the API directly from inside the MediaWiki container (bypassing Anubis):

```sh
docker compose exec mediawiki curl -s http://localhost/rest.php/cowlender/v1/meta
```

## Anti-scraping (Anubis)

Both local (`compose.yml`) and production (`compose.prod.yml`) place
[Anubis](https://github.com/TecharoHQ/anubis) in front of MediaWiki using
[anubis/botPolicies.yaml](anubis/botPolicies.yaml).

- In production (`compose.prod.yml`), the MediaWiki container is named `mediawiki-origin`,
  and `anubis` holds the `mediawiki` network alias on port `80` so `cloudflare-tunnel`
  routes all traffic through Anubis with no Cloudflare dashboard changes.
  For maintenance commands in production, target `mediawiki-origin` (e.g.
  `docker compose -f compose.prod.yml exec mediawiki-origin php maintenance/run.php update --quick`).
- Set `ANUBIS_ED25519_PRIVATE_KEY_HEX` (`openssl rand -hex 32`) in production `.env`
  so Anubis verification cookies persist across container restarts.

The Compose file bind-mounts both extensions, so backend PHP changes are
available after a browser refresh. After changing the frontend, rebuild its
bundle from the frontend repository with `npm run build`.

To view logs or stop the local environment:

```sh
docker compose logs -f mediawiki
docker compose down
```

The SQLite database remains in `sqlite/` after the containers stop.

## Cowlender

The Cowlender extension provides the special page, REST API, permissions,
validation, event storage, and revision history. Its React interface lives in
`davispedia-frontend`.

See [extensions/Cowlender/README.md](extensions/Cowlender/README.md) for the
API and configuration contract.

## Picture of the day

Uses a Mediawiki queue file to work, at http://localhost:8080/index.php/MediaWiki:PictureOfTheDay/Queue. 

This has the rough format:

```
<davispedia-picture-of-the-day-queue start="2026-09-29">

<davispedia-picture-of-the-day-entry
	file="2023-03-09751.png"
	alt="cat 1"
	link="Davis Arboretum">
A view of the [[Davis Arboretum]].
</davispedia-picture-of-the-day-entry>

<davispedia-picture-of-the-day-entry
	file="2023-03-09721.png"
	alt="cat 2"
	link="Animal Sciences Teaching Facility">
Cows near the [[Animal Sciences Teaching Facility]].
</davispedia-picture-of-the-day-entry>

</davispedia-picture-of-the-day-queue>
```

## Production build help

The frontend revision is an explicit build argument:

```sh
docker build --build-arg FRONTEND_REF=<commit-sha> -t davispedia-backend .
```

The deployment workflow uses the frontend commit included in the frontend
repository dispatch event. A direct backend push falls back to frontend
`main`.