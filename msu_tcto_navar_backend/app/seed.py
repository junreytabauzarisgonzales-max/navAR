import argparse
from typing import List
from .campus_map import NODE_METADATA, load_campus_map
from .catalog import migrate_gallery_columns, migrate_walkway_columns, seed_gallery
from .database import Base, engine, SessionLocal
from .models import POI, WalkwayNode, WalkwayEdge
from .spatial import compute_haversine

SEED_POIS: List[dict] = [
    {
        "id": "poi_01",
        "name": "Campus Registrar",
        "building": "Administrative Building",
        "category": "Administrative Offices",
        "floor": "Ground Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.04008493081661, "lng": 119.74434396022465},
    },
    {
        "id": "poi_02",
        "name": "Office of the Vice Chancellor",
        "building": "Executive Hall",
        "category": "Administrative Offices",
        "floor": "Ground Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.039256790313287, "lng": 119.74383504055386},
    },
    {
        "id": "poi_03",
        "name": "ICTO & Chancellor's Office",
        "building": "Administration Building",
        "category": "Administrative Offices",
        "floor": "2nd Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.038223611352138, "lng": 119.74359740525951},
    },
    {
        "id": "poi_04",
        "name": "College of Arts and Sciences (CASS)",
        "building": "CASS Building",
        "category": "Academic Offices",
        "floor": "Ground Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.039256790313287, "lng": 119.74383504055386},
    },
    {
        "id": "poi_05",
        "name": "College of Mathematical Sciences (CMS)",
        "building": "CASS Building",
        "category": "Academic Offices",
        "floor": "2nd Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.039256790313287, "lng": 119.74383504055386},
    },
    {
        "id": "poi_06",
        "name": "College of Business, Accountancy and Management (CBAM)",
        "building": "CBAM Building",
        "category": "Academic Offices",
        "floor": "Ground Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.039185579679958, "lng": 119.74411833255748},
    },
    {
        "id": "poi_07",
        "name": "College of Education (COED)",
        "building": "COED Building",
        "category": "Academic Offices",
        "floor": "Ground Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.038492643163481, "lng": 119.74403084182454},
    },
    {
        "id": "poi_08",
        "name": "College of Islamic and Arabic Studies (CIAS)",
        "building": "Academic Complex",
        "category": "Academic Offices",
        "floor": "2nd Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.038670320814676, "lng": 119.74483818673595},
    },
    {
        "id": "poi_09",
        "name": "College of Computer Studies (CCS)",
        "building": "Academic Complex",
        "category": "Academic Offices",
        "floor": "3rd Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.038731633089587, "lng": 119.74481063260396},
    },
    {
        "id": "poi_10",
        "name": "College of Law (COL)",
        "building": "Law Building",
        "category": "Academic Offices",
        "floor": "Ground Floor",
        "zone": "Main Campus Zone",
        "coordinates": {"lat": 5.037715741045644, "lng": 119.74293483024262},
    },
    {
        "id": "poi_11",
        "name": "College of Oceanography, Fisheries, Environmental Science, and Technology (COFEST)",
        "building": "COFEST Complex",
        "category": "Academic Offices",
        "floor": "Ground Floor",
        "zone": "Fisheries Zone",
        "coordinates": {"lat": 5.036724796934808, "lng": 119.74371785732889},
    },
]


def seed_database(*, replace_walkways=False):
    campus = load_campus_map()
    Base.metadata.create_all(bind=engine)
    migrate_gallery_columns(engine)
    migrate_walkway_columns(engine)
    with SessionLocal() as db:
        if replace_walkways:
            db.query(POI).update({POI.entrance_node_id: None})
            db.query(WalkwayEdge).delete()
            db.query(WalkwayNode).delete()
        if db.query(POI).count() == 0:
            for p in SEED_POIS:
                coords = p['coordinates']
                db.add(POI(**{k: v for k, v in p.items() if k != 'coordinates'}, latitude=coords['lat'], longitude=coords['lng']))
        nodes = {}
        for node_id, point in campus.nodes.items():
            node = db.get(WalkwayNode, node_id)
            if node is None:
                lng, lat = point.position
                node = WalkwayNode(id=node_id, name=point.name, latitude=lat,
                                   longitude=lng, kind=point.kind)
                db.add(node)
            nodes[node_id] = node
            # Typed classification + metadata, additive only; never overwrite
            # existing coordinates, names, or user-set values.
            if not node.kind:
                node.kind = point.kind
            for key in NODE_METADATA:
                if getattr(node, key) is None:
                    setattr(node, key, (point.metadata or {}).get(key))
        db.flush()
        for source, target in campus.links:
            if db.get(WalkwayEdge, (source, target)) is None and db.get(WalkwayEdge, (target, source)) is None:
                a, b = nodes[source], nodes[target]
                db.add(WalkwayEdge(source_id=source, target_id=target,
                                   distance_meters=compute_haversine(a.latitude, a.longitude, b.latitude, b.longitude)))
        db.flush()
        for poi in db.query(POI):
            poi.entrance_node_id = campus.entrances.get(poi.id)
        seed_gallery(db, POI)
        db.commit()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Seed the catalog and campus walkway graph')
    parser.add_argument('--replace-walkways', action='store_true',
                        help='replace only the persisted walkway graph with the bundled GeoJSON')
    seed_database(replace_walkways=parser.parse_args().replace_walkways)
