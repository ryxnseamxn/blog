# blog

One repo for the site and everything behind it, all deployed to Railway.

| Folder | What it is | Railway service |
|---|---|---|
| `app/` | Expo app (web + native). The web export is served by Caddy. | `web` |
| `api/` | Friendsgiving .NET API | `api` |
| `.railway/` | Railway IaC: Postgres, `api`, `web`, and `consults` (built from a separate private repo) | |

## Local development

```bash
cp .env.example .env          # optional; every value has a local default
docker compose up --build
```

| Service | URL |
|---------|-----|
| App (Expo dev server, web) | http://localhost:8081 |
| API | http://localhost:5080 |
| Postgres | `localhost:5433`, user/password/db all `friendsgiving` |

`app/` is bind-mounted, so edits hot-reload. After changing `app/package.json`, rebuild and drop the old `node_modules` volume with `docker compose up --build -V`.

To use a physical phone with Expo Go, set `LAN_IP` and `EXPO_PUBLIC_API_BASE_URL=http://<LAN_IP>:5080` in `.env`.

## Deploying

```bash
./deploy.zsh        # Railway project, services, domains, first deploys. Safe to re-run.
./link-domain.zsh   # optional: point your own domain (DNS on Cloudflare) at the web app
```

After the first run, pushes to `master` redeploy only the service whose folder changed (`api/**` or `app/**` watch patterns).

Infrastructure lives in `.railway/railway.ts`. To change it, edit the file and run `railway config plan`, then `railway config apply`, from the repo root.

Production variables:

| Service | Variable | Source |
|---|---|---|
| `api` | `ConnectionStrings__DefaultConnection` | From the Postgres `DATABASE_URL` (the `postgres://` URL is converted automatically) |
| `api` | `Admin__ApiKey` | Set once by `deploy.zsh`, kept out of git via `preserve()` |
| `web` | `EXPO_PUBLIC_API_BASE_URL` | The `api` service's Railway domain |
| `web` | `EXPO_PUBLIC_APP_URL` | The `web` service's own domain, used in invite links |

`EXPO_PUBLIC_*` values are baked into the bundle at build time, so changing one needs a rebuild of `web`. Native builds still go through EAS (`app/eas.json`).
