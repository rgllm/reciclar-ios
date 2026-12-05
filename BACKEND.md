# Reciclar API contract

The iOS app talks only to the Reciclar API. Developer notes are English. User-facing copy stays `pt-PT`.

Production base URL:

```text
https://ecopontos-api.rgllm.workers.dev
```

OpenAPI 3.1 is `GET /` (alias `GET /openapi.json`) on that host. This document matches API `0.5.0`.

Do not treat `MockReciclarClient` or the fixtures as production coverage.

## Configuration

- `AppDependencies.live` uses the production base URL. Previews and `ReciclarCoreChecks` use the mock client.
- A debug build may set `ECOPONTOS_API_BASE` to another base URL. Release uses production.
- Prefer HTTPS. Map reads and community reports do not send an API key.
- Every request sends `X-Reciclar-Version` from `CFBundleShortVersionString` and `CFBundleVersion`, for example `1.1.0 (6)`. The client does not set `User-Agent`.
- GET requests use the URLSession protocol cache so `Cache-Control` and `ETag` / `304` can be reused. The map checks available versions every 15 minutes and reuses matching tiles from disk.
- The sorting guide stays on the device. Do not send catalogue queries to the API.

## Endpoints the app uses

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/v1/health` | Optional reachability probe |
| `GET` | `/v1/stats` | Coverage aggregates for Estatísticas |
| `GET` | `/v1/sync` | Current `map.catalog_version` and `map.fill_version` when versioned tiles are available. |
| `GET` | `/v2/tiles/{version}/11/{x}/{y}` | Complete catalog tile at `catalog_version`. `max-age=31536000, immutable`, ETag. |
| `GET` | `/v2/fill/{version}/11/{x}/{y}` | Fill readings at `fill_version`. `max-age=60`, ETag. |
| `GET` | `/v1/tiles/11/{x}/{y}` | Paginated fallback before versioned tiles are available. |
| `GET` | `/v1/community-events?bbox=` | Reports and resolutions inside the viewport. `max-age=60`. |
| `GET` | `/v1/locations?bbox=` | Viewport fallback when a tile returns `404`. Follow `cursor` until `has_more` is false. The page includes community events. |
| `GET` | `/v1/locations?ids=` | Up to 50 favourite ids. Body is `{ locations, missing, replaced_by? }`. |
| `GET` | `/v1/locations/{id}` | Single location |
| `POST` | `/v1/locations/{id}/reports` | Community issue report |
| `POST` | `/v1/locations/{id}/reports/{category}/resolve` | Resolve one issue category |

The app uses viewport endpoints and the sync manifest. Full snapshot pages and `updated_since` deltas remain available for other clients.

### Area cache

1. Read `/v1/sync` and fetch the visible z=11 tiles concurrently. Catalog and fill tiles have independent versions. Reuse an unchanged catalog tile when only the fill version changes. Fetch community reports from `GET /v1/community-events?bbox=`.
2. Each catalog group contains compact locations and a material dictionary keyed by waste type id. When a name or color is missing on a container, read it from that group's dictionary. For each point, join readings by the point and container ids. A new fill response replaces the previous readings for that tile.
3. For an expired version, refresh the manifest and retry the viewport once. If versioned tiles are unavailable, load v1 tiles. For a v1 tile `404`, fall back to the bbox feed and use its included events.
4. Follow v1 cursors until `has_more` is false. A bbox page can be empty before the end. Require `scope.kind = area`, the requested bbox, and `is_complete_replacement = false`. An expired cursor restarts its tile or bbox once.
5. The app persists tile versions with the disk cache and uses a separate 15-minute interval for community events. Manual refresh is Filtros → `Atualizar dados`. Display the fixture banner for non-production fixture data.

### Refresh

- On launch: show the disk cache immediately, then refresh if the cache is empty or the last successful sync was at least 15 minutes ago.
- On return to the foreground: the same 15-minute rule.
- While active: refresh every 15 minutes, and expose manual refresh.
- Deduplicate concurrent refreshes. Retry with backoff.
- A failed refresh keeps the last good cache and surfaces a `pt-PT` error. Do not blank the map.
- A fetch does not make an old fill reading fresh. Fill age uses the reading timestamp.

### Coverage

`GET /v1/stats` includes `coverage_note`. Do not claim full Portugal coverage. Geography constants (`area_km2`, `road_km`) are Portugal-wide and exist for the density rows. Show the coverage note with them.

Fill-derived stats (`with_space_available`, usable readings) follow `fill_evaluated_at`. The API reevaluates the age of published readings to the minute. They are omitted when that field is absent. Community issue counts expire after one week.

## JSON → domain mapping

Wire format is snake_case JSON. Map it into `ReciclarCore` models. Omit absent optional fields.

### Location (`Ecoponto`)

| JSON | Swift |
| --- | --- |
| `id` | `id` (string) |
| `concessionaire_id` | `concessionaireID` |
| `latitude` / `longitude` | `coordinate` |
| `district` | `district` |
| `municipality` | `municipality` |
| `parish` | `parish` |
| `locality` | `locality` |
| `address` | `address` |
| `location_description` | `locationDescription` |
| `containers[]` | `containers` |
| `active_issues[]` | Prefer `CommunityIssuePolicy` from `community_events`. `active_issues` is already filtered server-side |
| `updated_at` | Catalog update time, not fill freshness |

The v1 location schema keeps an empty `provenance.label` for iOS 1.0. Versioned catalog tiles omit it, along with `updated_at`, `active_issues`, `concessionaire_id` and inline fill readings.

Validate coordinates before accepting a row. Do not invent a replacement for an invalid point.

### Container

| JSON | Swift |
| --- | --- |
| `id` | `id` (string) |
| `waste_type_id` | `category.id` |
| `waste_name` | `category.name` |
| `color_token` | `colorToken` (presentation only) |
| `volume_litres` | `volumeLitres` |
| `type_description` | `typeDescription` |
| `code` | `code` |
| `fill.percent_full` | `fillReading.percentFull` |
| `fill.recorded_at` | `fillReading.recordedAt` |
| `fill.space_available` | Recompute on device with `FillReadingPolicy` |
| `last_collection_at` | `lastCollectionAt` (do not infer emptiness) |
| `last_washing_at` | `lastWashingAt` |

If `fill` is omitted, leave `fillReading` nil. Missing evidence is not empty or available.

### Community events

| JSON | Swift |
| --- | --- |
| `id` | `id` |
| `ecoponto_id` | `ecopontoID` |
| `issue` | `issue` |
| `kind` | `kind` (`report` or `resolution`) |
| `server_timestamp` | `serverTimestamp` |

Order and expiry use server timestamps. Local expiry is one week (`CommunityIssuePolicy.expiry`).

### Issue category wire values

| API / path (`issue`) | Swift `CommunityIssueKind` | UI (`pt-PT`) |
| --- | --- | --- |
| `litter_outside_containers` | `.rubbishOutsideContainers` | Lixo fora dos contentores |
| `vandalized` | `.vandalised` | Vandalizado |

Accepted aliases on write: `rubbishOutsideContainers`, `vandalised`. Prefer the canonical snake forms for new requests.

### Page envelope

| JSON | App handling |
| --- | --- |
| `as_of` / `sync_token` | Persist for the next refresh |
| `is_complete_replacement` | Reject on an area page |
| `is_fixture_data` | Non-production banner |
| `has_more` / `next_cursor` | Pagination |
| `locations` | Upserts |
| `community_events` | Merge by event `id`. A resolution wins over an older cached report of that category |
| `scope.kind` | Area pages must be `area` |

## Community reports

The proximity check stays on the device. The request does not include the fix.

- Radius 100 m from the ecoponto coordinate
- Fix age at most 60 s
- Horizontal accuracy greater than 0 and at most 50 m

Wait for HTTP `201` before claiming the report was shared.

`POST /v1/locations/{id}/reports`

`POST /v1/locations/{id}/reports/{category}/resolve`

The path carries the collection-point id. Resolve also carries the category. The JSON body is the collection point, the category, and the type. `kind` is `report` or `resolution`.

```json
{
  "ecoponto_id": "<collection point id>",
  "issue": "litter_outside_containers",
  "kind": "report"
}
```

There is no `installation_id`, no install-id header, and no `evidence` (`latitude`, `longitude`, `horizontal_accuracy_meters`, `recorded_at`). The user's GPS fix is not a query parameter. The map and community feeds use the visible tile or viewport.

Launch deletes a legacy Keychain item (`service` `pt.ecopontos.app`, `account` `installation-id`) and the UserDefaults keys `installation-id`, `installationId`, and `installation_id`. The app does not create a replacement.

HTTP `429` on a report or resolution shows `Fizeste muitos reportes. Tenta mais tarde.` The server message is not shown for that status. Preserve the draft for retry. Other `429` responses still show the server `message`.

Persist a report only after `201` with the returned event. Offline, read cached reports. Do not queue report posts.

## Fill levels

Re-evaluate whenever the UI renders:

- Usable reading: `recorded_at` is not in the future and the age is at most 24 hours
- Space available: usable and `percent_full` strictly below 90 (exactly 90 does not qualify)
- No usable reading: no fill indicator and no "available" claim in filters
- Community issues never overwrite fill

## Favourites

- Store favourite ids separately from the location cache (`FavouritesStore`).
- Refreshing the API cache must not erase favourites.
- Resolve favourite details from the location snapshot when present.
- When the batch returns an id in `missing`, keep the favourite and show the data as unavailable.

## Error mapping

| HTTP | `error` (typical) | App behaviour |
| --- | --- | --- |
| 400 | `invalid_sync_token`, `invalid_issue`, `invalid_json` | Show `message` when it is user-facing |
| 401 | `unauthorized` | Should not happen for these routes |
| 403 | `proximity` | Explain the proximity requirement in `pt-PT` and offer retry |
| 404 | `not_found` | Location unavailable |
| 409 | `area_version_expired` | Reload the manifest for versioned tiles, or restart the v1 cursor, once |
| 410 | `gone` | Favourite or detail: removed from the catalog. `removed_at` is ignored |
| 429 | `rate_limited` | Reports and resolutions show `Fizeste muitos reportes. Tenta mais tarde.` Other routes show the server `message`. Back off from 30 s up to 5 min, and at least `Retry-After`. Keep the draft and the last cache. |
| 503 | `area_unavailable`, `catalog_unavailable`, `stats_unavailable` | Same backoff, honouring `Retry-After`. Retry that viewport. Do not replace it with a global snapshot. |
| 5xx / transport | — | Keep the cache. Retry with the same backoff |

Prefer the server `message` for user-visible failures. It is already `pt-PT`.

## Opaque location ids

The API identifies an ecoponto with an opaque string. The app stores and compares that string. It does not read an operator or a source id out of it.

Saved legacy ids can be sent in the same batch as public ids. The API returns a canonical id in `replaced_by` when it can resolve a legacy id. The app updates the favourite, its cached detail and community events, and keeps the rename until favourites adopt it. Unresolved ids in `missing` stay saved.
