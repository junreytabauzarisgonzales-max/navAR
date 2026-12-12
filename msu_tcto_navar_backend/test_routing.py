import unittest
from unittest.mock import patch
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool
from app.database import Base, get_db
from app.models import POI, WalkwayNode, WalkwayEdge
from app.routers.routing import router
from app.campus_map import load_campus_map
from app.seed import SEED_POIS, seed_database
from app.spatial import compute_haversine, get_cardinal_direction


class RoutingTests(unittest.TestCase):
    def setUp(self):
        self.engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
        Base.metadata.create_all(self.engine)
        self.sessions = sessionmaker(bind=self.engine)
        with self.sessions() as db:
            db.add_all([
                WalkwayNode(id='a', name='Start', latitude=5, longitude=119),
                WalkwayNode(id='b', name='Corner', latitude=5.001, longitude=119),
                WalkwayNode(id='c', name='CBAM', latitude=5.001, longitude=119.001),
                WalkwayEdge(source_id='a', target_id='b', distance_meters=120),
                WalkwayEdge(source_id='b', target_id='c', distance_meters=130),
                POI(id='dest', name='CBAM', building='CBAM', category='Academic', floor='Ground', zone='Main', latitude=5.001, longitude=119.001),
            ])
            db.commit()
        app = FastAPI()
        app.include_router(router)
        def database():
            with self.sessions() as db:
                yield db
        app.dependency_overrides[get_db] = database
        self.client = TestClient(app)

    def tearDown(self):
        self.client.close()
        self.engine.dispose()

    def test_route_follows_walkways_and_contract(self):
        response = self.client.get('/api/v1/route', params=dict(start_lat=5, start_lng=119, destination_id='dest'))
        self.assertEqual(response.status_code, 200)
        route = response.json()
        self.assertEqual(len(route['waypoints']), 3)
        self.assertEqual(route['total_distance_meters'], 250)
        self.assertEqual(route['estimated_walk_time_minutes'], 3.12)
        self.assertIn('North', route['turn_instructions'][0])
        self.assertIn('CBAM', route['turn_instructions'][1])
        self.assertNotIn('turn_by_turn_instructions', route)

    def test_reroute_uses_current_nearest_node(self):
        response = self.client.get('/api/v1/reroute', params=dict(current_lat=5.001, current_lng=119, destination_id='dest'))
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['total_distance_meters'], 130)
        self.assertEqual(len(response.json()['waypoints']), 2)
        self.assertEqual(self.client.get('/api/v1/reroute', params=dict(current_lat=91, current_lng=119, destination_id='dest')).status_code, 422)
        self.assertEqual(self.client.get('/api/v1/reroute', params=dict(current_lat=5, current_lng=119, destination_id='missing')).status_code, 404)

    def test_disconnected_graph_has_no_direct_fallback(self):
        with self.sessions() as db:
            db.query(WalkwayEdge).delete()
            db.commit()
        response = self.client.get('/api/v1/route', params=dict(start_lat=5, start_lng=119, destination_id='dest'))
        self.assertEqual(response.status_code, 404)

    def test_reverse_path_and_validation(self):
        response = self.client.get('/api/v1/path', params=dict(start_node_id='c', target_node_id='a'))
        self.assertEqual(response.json()['path'], ['c', 'b', 'a'])
        self.assertEqual(self.client.get('/api/v1/route', params=dict(start_lat=100, start_lng=119, destination_id='dest')).status_code, 422)
        self.assertEqual(get_cardinal_direction(359), 'North')

    def test_edge_snap_uses_partial_weight_and_preserves_coincident_destination(self):
        params = dict(start_lat=5.0005, start_lng=119.0001, destination_id='dest')
        response = self.client.get('/route', params=params)
        self.assertEqual(response.status_code, 200)
        route = response.json()
        self.assertEqual(self.client.get('/api/v1/route/plan', params=params).json(), route)
        snap = route['start_snap']
        self.assertEqual((snap['kind'], snap['edge_source_id'], snap['edge_target_id']), ('edge', 'a', 'b'))
        self.assertAlmostEqual(snap['offset_meters'], 11.08, places=2)
        self.assertAlmostEqual(snap['bearing_deg'], 270, places=1)
        self.assertEqual([s['node_id'] for s in route['segments']], ['__snap__', 'b', 'c', 'dest'])
        self.assertEqual([s['distance_m'] for s in route['segments']], [0, 60, 130, 0])
        self.assertEqual(route['segments'][1]['bearing_deg'], 0)
        self.assertEqual(route['segments'][-1]['remaining_distance_m'], 0)
        self.assertAlmostEqual(route['total_remaining_distance_m'], 201.08, places=2)
        self.assertEqual(len(route['waypoints']), 4)

    def test_seeded_campus_route_and_graph(self):
        with patch('app.seed.engine', self.engine), patch('app.seed.SessionLocal', self.sessions):
            with self.sessions() as db:
                db.query(POI).delete()
                db.query(WalkwayEdge).delete()
                db.query(WalkwayNode).delete()
                db.commit()
            seed_database()
            seed_database()
        nodes = self.client.get('/api/v1/graph/nodes').json()
        points = {n['id']: (n['latitude'], n['longitude']) for n in nodes}
        campus = load_campus_map()
        self.assertEqual(points, {key: node.position[::-1] for key, node in campus.nodes.items()})
        self.assertEqual(len(nodes), 11)
        self.assertEqual(sum(n['kind'] == 'building_entrance' for n in nodes), 8)
        self.assertEqual(next(n for n in nodes if n['id'] == 'N_ICTO')['office_code'], 'ICTO')
        edges = self.client.get('/api/v1/graph/edges').json()
        self.assertEqual(len(edges), 12)
        for edge in edges:
            self.assertTrue(edge['bidirectional'])
            self.assertEqual(edge['distance_m'], compute_haversine(*points[edge['source_id']], *points[edge['target_id']]))
        for poi in SEED_POIS:
            result = self.client.get('/api/v1/route', params=dict(start_lat=5.040085, start_lng=119.744344, destination_id=poi['id']))
            self.assertEqual(result.status_code, 200)
            route = result.json()
            if entrance := campus.entrances.get(poi['id']):
                lat, lng = points[entrance]
                self.assertEqual(route['target_node_id'], entrance)
                self.assertEqual(route['waypoints'][-1], {'lat': lat, 'lng': lng})
            else:
                self.assertEqual(route['waypoints'][-1], poi['coordinates'])
            self.assertEqual(route['segments'][0]['node_id'], 'N_REG')
            self.assertEqual(route['segments'][-1]['node_id'], poi['id'])

    def test_mapped_entrance_overrides_closest_node_without_cutting_to_pin(self):
        with self.sessions() as db:
            db.get(POI, 'dest').entrance_node_id = 'b'
            db.commit()
        response = self.client.get('/api/v1/route', params=dict(start_lat=5, start_lng=119, destination_id='dest'))
        self.assertEqual(response.status_code, 200)
        route = response.json()
        self.assertEqual(route['target_node_id'], 'b')
        self.assertEqual(route['waypoints'][-1], {'lat': 5.001, 'lng': 119})
        self.assertEqual(route['destination'], route['waypoints'][-1])
        self.assertEqual(route['total_distance_meters'], 120)

    def test_explicit_replacement_removes_old_walkways_but_keeps_catalog_edits(self):
        with patch('app.seed.engine', self.engine), patch('app.seed.SessionLocal', self.sessions):
            seed_database(replace_walkways=True)
        with self.sessions() as db:
            self.assertIsNone(db.get(WalkwayNode, 'a'))
            self.assertEqual(db.query(WalkwayEdge).count(), 12)
            self.assertEqual(db.get(POI, 'dest').name, 'CBAM')

    def test_legacy_walkway_migration_preserves_edited_nodes_and_weights(self):
        with self.engine.begin() as connection:
            connection.execute(text('DELETE FROM walkway_edges'))
            connection.execute(text('DROP TABLE walkway_nodes'))
            connection.execute(text('CREATE TABLE walkway_nodes (id VARCHAR PRIMARY KEY, '
                                    'name VARCHAR NOT NULL, latitude FLOAT NOT NULL, longitude FLOAT NOT NULL)'))
            connection.execute(text("INSERT INTO walkway_nodes VALUES ('N_REG', 'Surveyed entrance', 5.04, 119.744)"))
            connection.execute(text("INSERT INTO walkway_edges VALUES ('N_CASS', 'N_REG', 175)"))
        with patch('app.seed.engine', self.engine), patch('app.seed.SessionLocal', self.sessions):
            seed_database()
        with self.sessions() as db:
            node = db.get(WalkwayNode, 'N_REG')
            self.assertEqual((node.name, node.latitude, node.longitude), ('Surveyed entrance', 5.04, 119.744))
            self.assertEqual((node.kind, node.office_code), ('building_entrance', 'REG'))
            self.assertEqual(db.get(WalkwayEdge, ('N_CASS', 'N_REG')).distance_meters, 175)
            self.assertIsNone(db.get(WalkwayEdge, ('N_REG', 'N_CASS')))

if __name__ == '__main__':
    unittest.main()
