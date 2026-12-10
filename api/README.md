# Friendsgiving.Api

Minimal .NET API for the Friendsgiving potluck app. Deployed to Railway with a managed PostgreSQL database.

Every mutation returns the full gathering, and the same shape is broadcast over SignalR, so clients just replace their state.

## Guest endpoints

| Method | Path | Body |
|--------|------|------|
| `GET` | `/api/gatherings/{id}` | |
| `POST` | `/api/gatherings/{id}/items` | `{ name, category?, emoji?, claimedBy? }` |
| `POST` | `/api/gatherings/{id}/items/{itemId}/claim` | `{ guestName, note? }`. Returns 409 if the dish is already claimed |
| `DELETE` | `/api/gatherings/{id}/items/{itemId}/claim` | |
| `PUT` | `/api/gatherings/{id}/allergies` | `{ guestName, details? }`. Omit `details` for "no allergies"; one answer per guest |
| `GET` | `/health` | |
| `GET` | `/version` | Git commit this build was deployed from (`unknown` outside Railway) |

## Admin endpoints

Require the `X-Admin-Key` header to match `Admin:ApiKey`. When no key is configured, they're open in Development and disabled elsewhere.

| Method | Path | Body |
|--------|------|------|
| `GET` | `/api/admin/gatherings` | |
| `POST` | `/api/admin/gatherings` | `{ name, hostName, date, location? }` |
| `PUT` | `/api/admin/gatherings/{id}` | same as create |
| `DELETE` | `/api/admin/gatherings/{id}` | |
| `POST` | `/api/admin/gatherings/{id}/items` | `{ name, category?, emoji? }` |
| `DELETE` | `/api/admin/gatherings/{id}/items/{itemId}` | |

## SignalR hub

`/hubs/friendsgiving`. Call `JoinGathering(gatheringId)`, then receive `GatheringUpdated(gathering)` and `GatheringDeleted(gatheringId)`.

## Local development

The whole stack (Postgres, this API, and the Expo app) runs from the repo root:

```bash
cd .. && docker compose up --build   # API on http://localhost:5080, Postgres on localhost:5433
```

To run the API on the host instead (e.g. to debug it), start only the database and use `dotnet run`. It applies migrations on startup.

```bash
(cd .. && docker compose up -d db)
dotnet run --project Friendsgiving.Api      # http://localhost:5080
```

`Friendsgiving.Api.http` has sample requests.

## Railway deployment

See the root README. The `api` service builds from this folder's `Dockerfile`.
