from .campus_survey import load_survey
from .catalog import migrate_gallery_columns, migrate_walkway_columns, seed_gallery
from .database import Base, engine, SessionLocal
from .models import POI, WalkwayEdge, WalkwayNode
from .spatial import compute_haversine


def seed_database():
    survey = load_survey()
    campus = survey.campus
    Base.metadata.create_all(bind=engine)
    migrate_gallery_columns(engine)
    migrate_walkway_columns(engine)
    with SessionLocal() as db:
        expected_edges = set(campus.links)
        for edge in db.query(WalkwayEdge):
            if (edge.source_id, edge.target_id) not in expected_edges:
                db.delete(edge)
        existing_pois = {poi.id: poi for poi in db.query(POI)}
        for poi in existing_pois.values():
            if poi.entrance_node_id != campus.entrances.get(poi.id):
                poi.entrance_node_id = None
                if poi.id in survey.catalog:
                    poi.floor = ''
        db.flush()
        for node in db.query(WalkwayNode):
            if node.id not in campus.nodes:
                db.delete(node)
        db.flush()

        nodes = {}
        for node_id, point in campus.nodes.items():
            node = db.get(WalkwayNode, node_id)
            if node is None:
                node = WalkwayNode(id=node_id)
                db.add(node)
            node.longitude, node.latitude = point.position
            node.name, node.kind = point.name, point.kind
            nodes[node_id] = node
        db.flush()
        for source, target in campus.links:
            edge = db.get(WalkwayEdge, (source, target))
            if edge is None:
                edge = WalkwayEdge(source_id=source, target_id=target)
                db.add(edge)
            a, b = nodes[source], nodes[target]
            edge.distance_meters = compute_haversine(a.latitude, a.longitude, b.latitude, b.longitude)

        for poi_id, fields in survey.catalog.items():
            poi = existing_pois.get(poi_id)
            if poi is None:
                poi = POI(id=poi_id, **fields)
                db.add(poi)
            for key, value in fields.items():
                if key != 'floor' or 'indoor_directions' in fields:
                    setattr(poi, key, value)
            poi.entrance_node_id = campus.entrances[poi_id]
        db.flush()
        seed_gallery(db, POI)
        db.commit()


if __name__ == '__main__':
    seed_database()
