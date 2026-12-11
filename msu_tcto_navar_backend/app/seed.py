from typing import List
from .database import Base, engine, SessionLocal
from .models import POI, WalkwayNode, WalkwayEdge
from .graph import BUILDING_ENTRANCE_KIND, WAYPOINT_KIND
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


NODE_COORDS = {
    "N_REG": (5.040085, 119.744344),          # Campus Registrar Entrance
    "N_CASS": (5.039257, 119.743835),          # CASS/CMS Complex Entrance
    "N_CBAM": (5.039186, 119.744118),          # CBAM Entrance
    "N_COED": (5.038493, 119.744031),          # COED Entrance
    "N_ICTO": (5.038224, 119.743597),          # ICTO / Chancellor Entrance
    "N_ACAD": (5.038700, 119.744820),          # Academic Complex Entrance (CIAS/CCS)
    "N_LAW": (5.037716, 119.742935),            # Law Building Entrance
    "N_COFEST": (5.036725, 119.743718),        # COFEST Entrance
    # Intermediate walkway intersection nodes connecting Main Campus road to COFEST bridge path
    "N_INT1": (5.0390, 119.7441),
    "N_INT2": (5.0383, 119.7439),
    "N_INT3": (5.0375, 119.7438),
}

# Edges representing walkable pathways (undirected)
EDGES = [
    ("N_REG", "N_CASS"),
    ("N_CASS", "N_CBAM"),
    ("N_CBAM", "N_COED"),
    ("N_COED", "N_ICTO"),
    ("N_ICTO", "N_ACAD"),
    ("N_ACAD", "N_LAW"),
    ("N_LAW", "N_COFEST"),
    # Additional cross connections and bridge path
    ("N_REG", "N_INT1"),
    ("N_INT1", "N_INT2"),
    ("N_INT2", "N_INT3"),
    ("N_INT3", "N_COFEST"),
    # Direct connection from ICTO to intermediate node
    ("N_ICTO", "N_INT2"),
]

NODE_NAMES: dict[str, str] = {
    "N_REG": "Campus Registrar Entrance",
    "N_CASS": "CASS / CMS Complex Entrance",
    "N_CBAM": "CBAM Entrance",
    "N_COED": "COED Entrance",
    "N_ICTO": "ICTO / Chancellor Entrance",
    "N_ACAD": "Academic Complex Entrance",
    "N_LAW": "Law Building Entrance",
    "N_COFEST": "COFEST Entrance",
    "N_INT1": "Walkway Intersection 1",
    "N_INT2": "Walkway Intersection 2",
    "N_INT3": "Walkway Intersection 3",
}


# Typed building-entrance metadata; existing coordinates are never modified.
BUILDING_ENTRANCE_NODES = {
    "N_REG": ("Administrative Building", None, "REG", "Campus Registrar"),
    "N_CASS": ("CASS Building", "CASS", None, "College of Arts and Sciences / College of Mathematical Sciences"),
    "N_CBAM": ("CBAM Building", "CBAM", None, "College of Business, Accountancy and Management"),
    "N_COED": ("COED Building", "COED", None, "College of Education"),
    "N_ICTO": ("Administration Building", None, "ICTO", "ICTO & Chancellor"),
    "N_ACAD": ("Academic Complex", "ACAD", None, "Academic Complex entrance for CIAS and CCS"),
    "N_LAW": ("Law Building", "COL", None, "College of Law"),
    "N_COFEST": ("COFEST Complex", "COFEST", None, "College of Oceanography, Fisheries, Environmental Science, and Technology"),
}


def seed_database():
    Base.metadata.create_all(bind=engine)
    from .catalog import migrate_gallery_columns, migrate_walkway_columns, seed_gallery
    migrate_gallery_columns(engine)
    migrate_walkway_columns(engine)
    with SessionLocal() as db:
        if db.query(POI).count() == 0:
            for p in SEED_POIS:
                coords = p['coordinates']
                db.add(POI(**{k: v for k, v in p.items() if k != 'coordinates'}, latitude=coords['lat'], longitude=coords['lng']))
        nodes = {}
        for node_id, (lat, lng) in NODE_COORDS.items():
            node = db.get(WalkwayNode, node_id)
            meta = BUILDING_ENTRANCE_NODES.get(node_id)
            if node is None:
                node = WalkwayNode(id=node_id, name=NODE_NAMES[node_id], latitude=lat, longitude=lng,
                                   kind=BUILDING_ENTRANCE_KIND if meta else WAYPOINT_KIND)
                db.add(node)
            nodes[node_id] = node
            # Typed classification + metadata, additive only; never overwrite
            # existing coordinates, names, or user-set values.
            if not node.kind:
                node.kind = BUILDING_ENTRANCE_KIND if meta else WAYPOINT_KIND
            if meta is not None:
                building_name, college_code, office_code, description = meta
                if node.building_name is None:
                    node.building_name = building_name
                if node.college_code is None:
                    node.college_code = college_code
                if node.office_code is None:
                    node.office_code = office_code
                if node.description is None:
                    node.description = description
        db.flush()
        for source, target in EDGES:
            if db.get(WalkwayEdge, (source, target)) is None and db.get(WalkwayEdge, (target, source)) is None:
                a, b = nodes[source], nodes[target]
                db.add(WalkwayEdge(source_id=source, target_id=target,
                                   distance_meters=compute_haversine(a.latitude, a.longitude, b.latitude, b.longitude)))
        db.flush()
        seed_gallery(db, POI)
        db.commit()
