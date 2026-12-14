# MSU-TCTO NavAR Backend Service

Geospatial FastAPI backend for MSU-TCTO wayfinding. The bundled outdoor map covers 30 campus destinations and gates. The API supports zone, category, and search filters, and returns distance and compass bearing when a user location is provided.

POI responses also include `description`, `image_url`, `image_caption`, and
`image_source` for the photo gallery. These fields are accepted by admin POI
create/update endpoints. Startup adds missing columns to the existing SQLite
table without replacing records, and fills missing seeded gallery metadata.
Bundled image paths resolve in the Flutter app; HTTPS URLs are also supported.

## Project Structure

```
msu_tcto_navar_backend/
├── main.py             # FastAPI application and lifespan
├── app/                # Configuration, ORM, schemas, spatial helpers, graph, seed, routers
├── requirements.txt    # Python dependencies
├── .env.example        # Template for local environment settings
├── Dockerfile          # Container image
├── run.sh              # Local virtualenv setup and start script
└── README.md
```

Copy `.env.example` to `.env` if you want to override the defaults below. The backend creates and seeds its local SQLite database on startup.

| Variable      | Default                              | Purpose                          |
| ------------- | ------------------------------------ | -------------------------------- |
| `APP_NAME`    | `MSU-TCTO NavAR Backend API`         | FastAPI title                    |
| `ENV`         | `development`                        | Runtime environment label        |
| `HOST`        | `0.0.0.0`                            | Bind address                     |
| `PORT`        | `8000`                               | Bind port                        |
| `CORS_ORIGINS`| `*`                                  | Allowed CORS origins (comma list)|

## Endpoints

| Method | Path                   | Description |
| ------ | ---------------------- | ----------- |
| `GET`  | `/`                    | Health check with POI, walkway node, and edge counts |
| `GET`  | `/api/v1/pois`         | List POIs |
| `GET`  | `/api/v1/pois/{poi_id}`| Single POI (`404` if missing) |
| `GET`  | `/api/v1/zones`        | Zone names with POI counts |
| `GET`  | `/api/v1/route`        | GPS-to-POI route over persisted walkway edges |
| `GET`  | `/route`, `/api/v1/route/plan` | Aliases for the same route response |
| `GET`  | `/api/v1/reroute`      | Recalculate from `current_lat` and `current_lng` |
| `GET`  | `/api/v1/route/options` | Route choices ordered from shortest to longest; takes the same parameters as `/api/v1/route` |
| `GET`  | `/api/v1/path`         | Shortest walkway path between node IDs |
| `GET`  | `/api/v1/graph/nodes` and `/api/v1/graph/edges` | Typed campus nodes and bidirectional links |

Routes accept `start_lat`, `start_lng`, and `destination_id`. GPS snaps to the
nearest node or interior point on a walkway edge before Dijkstra runs. The
existing `waypoints`, `turn_instructions`, and `total_distance_meters` fields
remain available. The response also includes:

- `start_snap`: snap kind, coordinates, node or edge IDs, and GPS approach
  distance and bearing.
- `segments`: ordered from the snapped point to the route's arrival point, with node IDs, node
  kinds, coordinates, incoming `distance_m` and `bearing_deg`, and
  `remaining_distance_m` after reaching each point. The first segment has zero
  distance and a null bearing; co-located graph and destination points retain
  their IDs but also have no bearing between them.
- `total_remaining_distance_m`: GPS approach distance plus the walk to the
  destination. Walking time uses 80 m/min.

An explicitly mapped entrance is the outdoor arrival point for that POI. The
route's `destination` and last waypoint land at the entrance; the catalog pin
and any recorded floor or indoor directions remain available in the POI response. No route is
returned for an unmapped destination or a start more than 25 m from the network.
Routes use the greater of a
persisted edge weight and its Haversine distance; partial weights are prorated.

`GET /api/v1/pois` query parameters:

- `zone` (optional) — case-insensitive substring match
- `category` (optional) — case-insensitive substring match
- `search` (optional) — matches `name`, `building`, or `floor`
- `user_lat` / `user_lng` (optional) — when both are set, each POI includes `distance_meters` and `bearing_degrees`

`GET /api/v1/pois/{poi_id}` also accepts optional `user_lat` and `user_lng`.

Interactive Swagger UI: [http://localhost:8000/docs](http://localhost:8000/docs)

## Edit the campus walkway network

[`app/data/campus_survey.json`](app/data/campus_survey.json) is the active
outdoor map, extracted from `MSU TCTO campus routes_destinations (1).kml`.
The coordinates are WGS 84 `[longitude, latitude]`. The file preserves all 36
drawn lines and their bends. Each listed junction links a line endpoint to a
specific other line; crossings do not connect unless marked. Destination pins
remain at their original coordinates, with short approach links to their
assigned path. Main Gate and Second Gate both connect to the walking network.

Offices in the survey's `offices` list inherit their building's outdoor
entrance; floor and corner details are shown separately after arrival and on
the destination details page. The College of Fisheries (`cof`) pin is kept
separate from COFEST, whose entrance is not mapped in this survey.

The two Registrar choices are calculated from the same network. Pass the
chosen `route_key` to `/api/v1/reroute` to keep the selected branch. Office and
floor details without a confirmed match are not used as route endpoints.

Validate the network from the backend directory with `python -m app.campus_map`.
Backend startup synchronizes the SQLite walkway tables with the bundled survey
and removes obsolete links. To apply it to the local SQLite database with the
server stopped, run `python -m app.seed`. The catalog's existing photos and
descriptions are retained. The Vercel deployment loads the same survey into a
fresh database.

## Native Run Script

Requires Python 3 and bash (`run.sh` creates `venv` if missing, installs dependencies, then starts the API).

```bash
chmod +x run.sh
./run.sh
```

On Windows PowerShell:

```powershell
python -m venv venv
.\venv\Scripts\python.exe -m pip install -r requirements.txt
.\venv\Scripts\python.exe main.py
```

The API listens on `http://0.0.0.0:8000`.

Example route from the Main Gate to the Field:

```powershell
Invoke-RestMethod 'http://localhost:8000/route?start_lat=5.03940293&start_lng=119.74332619&destination_id=field' | ConvertTo-Json -Depth 6
```

## Docker

```bash
docker build -t msu-navar-backend .
docker run -p 8000:8000 msu-navar-backend
```

Then open [http://localhost:8000/docs](http://localhost:8000/docs).

## Vercel

Production: [msu-tcto-navar-backend.vercel.app](https://msu-tcto-navar-backend.vercel.app).

Deploy from `msu_tcto_navar_backend/`, or set it as the **Root Directory** when
importing the repository into Vercel. The FastAPI entry point is `main.py`.
Leave Vercel's system environment variables enabled so the app detects `VERCEL=1`.

```powershell
npx.cmd --yes vercel@latest deploy --prod --yes --project msu-tcto-navar-backend
```

The public API is read-only: each function instance seeds its own temporary
SQLite database from `app/seed.py` and the bundled campus survey. Update those
files and redeploy to publish catalog or walkway changes.
Check `/` for health, `/docs` for the API, and `/api/v1/pois` for the catalog.
