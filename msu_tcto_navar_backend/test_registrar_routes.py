import unittest
from unittest.mock import patch

from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.database import get_db
from app.routers.routing import router
from app.seed import seed_database


class RegistrarRoutesTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(router)
        engine = create_engine('sqlite://', connect_args={'check_same_thread': False}, poolclass=StaticPool)
        sessions = sessionmaker(bind=engine)
        self.addCleanup(engine.dispose)
        with patch('app.seed.engine', engine), patch('app.seed.SessionLocal', sessions):
            seed_database()

        def database():
            with sessions() as db:
                yield db

        app.dependency_overrides[get_db] = database
        self.client = TestClient(app)
        self.addCleanup(self.client.close)

    def test_gate_choices_are_sorted_and_preserve_bends_and_entrance(self):
        params = dict(start_lat=5.03940293, start_lng=119.74332619, destination_id='poi_01')
        response = self.client.get('/api/v1/route/options', params=params)
        self.assertEqual(response.status_code, 200)
        short, long = response.json()
        self.assertEqual([short['route_key'], long['route_key']], ['registrar_cas', 'registrar_gym'])
        self.assertAlmostEqual(short['total_distance_meters'], 194.6, delta=.3)
        self.assertAlmostEqual(long['total_distance_meters'], 276.7, delta=.3)
        self.assertIn({'lat': 5.03943450, 'lng': 119.74396926}, short['waypoints'])
        self.assertIn({'lat': 5.04060447, 'lng': 119.74411925}, long['waypoints'])
        for plan in (short, long):
            self.assertEqual(plan['waypoints'][-1], {'lat': 5.04003810, 'lng': 119.74437245})
        self.assertEqual(self.client.get('/api/v1/route', params=params).json(), short)

    def test_reroute_respects_selected_branch(self):
        result = self.client.get('/api/v1/reroute', params=dict(
            current_lat=5.03940293, current_lng=119.74332619,
            destination_id='poi_01', route_key='registrar_gym'))
        self.assertEqual(result.status_code, 200)
        self.assertEqual(result.json()['route_key'], 'registrar_gym')

    def test_outside_mapped_area_does_not_create_a_shortcut(self):
        response = self.client.get('/api/v1/route/options', params=dict(
            start_lat=5.06, start_lng=119.744, destination_id='poi_01'))
        self.assertEqual(response.status_code, 404)
