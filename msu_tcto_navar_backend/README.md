# MSU-TCTO NavAR Backend Service

Geospatial FastAPI backend for Mindanao State University - Tawi-Tawi College of Technology and Oceanography (MSU-TCTO) wayfinding. It serves 11 campus ground-truth POIs, optional zone/category/search filters, and Haversine distance plus compass bearing when a user location is provided.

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
and floor remain available in the POI response. POIs without an entrance
assignment retain the nearest-node behavior. Routes use the greater of a
persisted edge weight and its Haversine distance; partial weights are prorated.

`GET /api/v1/pois` query parameters:

- `zone` (optional) — case-insensitive substring match
- `category` (optional) — case-insensitive substring match
- `search` (optional) — matches `name`, `building`, or `floor`
- `user_lat` / `user_lng` (optional) — when both are set, each POI includes `distance_meters` and `bearing_degrees`

`GET /api/v1/pois/{poi_id}` also accepts optional `user_lat` and `user_lng`.

Interactive Swagger UI: [http://localhost:8000/docs](http://localhost:8000/docs)

## Edit the campus walkway network

[`app/data/campus_walkways.geojson`](app/data/campus_walkways.geojson) contains
the original 11 nodes and 12 walkways. Edit walkway geometry once; the backend
uses it to calculate all routes. The bundled lines come from the existing
campus graph. Verify paths and entrances on site before using them as surveyed
guidance. The Vice Chancellor's record (`poi_02`) shares CASS coordinates in
the current catalog and has no explicit entrance until its location is checked.

1. Open the GeoJSON in QGIS as point and line layers, or edit it directly.
   Use verified footpaths and entrances. Trace bends as line vertices.
2. Put a named Point at each line endpoint and each connecting junction. Snap
   the line endpoints or junction vertices to that Point. Crossings without a
   shared Point do not connect. The importer turns other line vertices into
   bend waypoints automatically.
3. Use unique `node_id` and `name` fields for points and a unique `walkway_id`
   for each LineString. Set entrance points to `kind=building_entrance` and
   set `destination_ids` to comma-separated IDs from `/api/v1/pois`. Other
   points default to `waypoint`. Export as two-dimensional WGS 84 GeoJSON
   (`EPSG:4326`, `[longitude, latitude]`) with coordinate precision of at least
   eight decimal places.
4. Validate the bundled map, or validate and combine separate QGIS exports:

   ```powershell
   python -m app.campus_map
   python -m app.campus_map points.geojson walkways.geojson --output app/data/campus_walkways.geojson
   ```

   The validator reports unsnapped endpoints, duplicate links, duplicate
   destination assignments, and disconnected parts of the network.
5. For an existing local database, stop the backend, back up the database, and
   run `python -m app.seed --replace-walkways` from the backend directory. This
   replaces stored walkway nodes and edges and updates entrance assignments
   while preserving the POI catalog. Regular startup adds missing nodes and
   links without overwriting existing coordinates or weights. On Vercel, each
   new deployment loads the bundled GeoJSON into a fresh database.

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

Example route from the Campus Registrar to COFEST:

```powershell
Invoke-RestMethod 'http://localhost:8000/route?start_lat=5.040085&start_lng=119.744344&destination_id=poi_11' | ConvertTo-Json -Depth 6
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
SQLite database from `app/seed.py` and the bundled walkway GeoJSON. Update those
files and redeploy to publish catalog or walkway changes.
Check `/` for health, `/docs` for the API, and `/api/v1/pois` for the catalog.
