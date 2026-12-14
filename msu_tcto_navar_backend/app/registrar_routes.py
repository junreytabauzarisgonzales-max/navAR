"""Registrar alternatives using the same links as the campus survey."""
from functools import lru_cache

from fastapi import HTTPException

from .campus_survey import load_survey
from .graph import CampusGraph
from .models import WalkwayEdge, WalkwayNode
from .route_plan import build_route_plan
from .schemas import Coordinate

BRANCHES = {
    'registrar_cas': 'Via the College of Arts and Sciences',
    'registrar_gym': 'Via the gymnasium',
}
MAX_APPROACH_METERS = 25


@lru_cache(maxsize=2)
def _branch_graph(branch):
    survey = load_survey()
    campus = survey.campus
    links = survey.registrar_links[branch]
    node_ids = {node for link in links for node in link}
    nodes = [WalkwayNode(id=key, name=node.name, latitude=node.position[1],
                        longitude=node.position[0], kind=node.kind)
             for key, node in campus.nodes.items() if key in node_ids]
    edges = [WalkwayEdge(source_id=a, target_id=b, distance_meters=0)
             for a, b in links]
    return CampusGraph.from_walkways(nodes, edges), campus.entrances['poi_01']


def registrar_options(lat, lng, destination, nearest_offset, route_key=None):
    if route_key is not None and route_key not in BRANCHES:
        raise HTTPException(404, 'Unknown Registrar route.')
    candidates = []
    for key, label in BRANCHES.items():
        graph, target = _branch_graph(key)
        snap, path = graph.shortest_path_from_point(lat, lng, target)
        if snap.offset_meters <= min(MAX_APPROACH_METERS, nearest_offset + 2):
            plan = build_route_plan(graph, snap, path, Coordinate(lat=lat, lng=lng),
                                    destination, route_key=key, route_label=label)
            candidates.append((snap.offset_meters, plan))
    if not candidates:
        if route_key is not None:
            raise HTTPException(404, 'Return to the selected walkway before recalculating.')
        return []

    # Only offer choices from the same start area. Don't jump between paths
    # after the visitor has already walked down one side of the fork.
    nearest = min(offset for offset, _ in candidates)
    plans = sorted((plan for offset, plan in candidates if offset <= nearest + 2),
                   key=lambda plan: plan.total_distance_meters)
    if route_key is not None:
        selected = [plan for plan in plans if plan.route_key == route_key]
        if not selected:
            raise HTTPException(404, 'Return to the selected walkway before recalculating.')
        return selected
    unique = {}
    for plan in plans:
        unique.setdefault(tuple((p.lat, p.lng) for p in plan.waypoints), plan)
    return list(unique.values())
