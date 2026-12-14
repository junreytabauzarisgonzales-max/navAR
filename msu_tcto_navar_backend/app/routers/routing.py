from typing import List
from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.orm import Session
from ..database import get_db
from ..graph import CampusGraph, WALK_SPEED_M_PER_MIN
from ..models import WalkwayNode
from ..route_plan import build_route_plan, node_schema
from ..registrar_routes import registrar_options
from ..schemas import (Coordinate, PathResponse, RoutePlan,
                       WalkwayNodeSchema, WalkwayEdgeSchema)
from .pois import _get_poi_or_404

router = APIRouter()

@router.get('/route', response_model=RoutePlan, tags=['Navigation'])
@router.get('/api/v1/route/plan', response_model=RoutePlan, tags=['Navigation'])
@router.get('/api/v1/route', response_model=RoutePlan, tags=['Navigation'])
def get_walkable_route(start_lat: float = Query(..., ge=-90, le=90), start_lng: float = Query(..., ge=-180, le=180), destination_id: str = Query(...), db: Session = Depends(get_db)):
    """Snap to a node or edge and return the typed Dijkstra route plus legacy waypoints."""
    return _route_options(start_lat, start_lng, destination_id, db)[0]


@router.get('/api/v1/route/options', response_model=List[RoutePlan], tags=['Navigation'])
def list_route_options(start_lat: float = Query(..., ge=-90, le=90), start_lng: float = Query(..., ge=-180, le=180), destination_id: str = Query(...), db: Session = Depends(get_db)):
    return _route_options(start_lat, start_lng, destination_id, db)


def _route_options(start_lat, start_lng, destination_id, db, route_key=None):
    destination = _get_poi_or_404(db, destination_id)
    if not destination.entrance_node_id:
        raise HTTPException(404, 'This destination does not have a mapped outdoor entrance yet.')
    graph = CampusGraph(db)
    snap, path = graph.shortest_path_from_point(start_lat, start_lng, destination.entrance_node_id)
    if snap.offset_meters > 25:
        raise HTTPException(404, 'Move closer to a mapped campus walkway or start at either campus gate.')
    primary = build_route_plan(graph, snap, path, Coordinate(lat=start_lat, lng=start_lng), destination)
    if destination.id == 'poi_01':
        options = registrar_options(start_lat, start_lng, destination, snap.offset_meters, route_key)
        if options:
            if route_key is not None:
                return options
            if not any(plan.waypoints == primary.waypoints for plan in options) and primary.total_distance_meters < options[0].total_distance_meters:
                options.insert(0, primary)
            return options
    return [primary]

@router.get('/api/v1/path', response_model=PathResponse, tags=['Navigation'])
def get_shortest_path(start_node_id: str, target_node_id: str, db: Session = Depends(get_db)):
    path, distance = CampusGraph(db).shortest_path(start_node_id, target_node_id)
    return PathResponse(start_node_id=start_node_id, target_node_id=target_node_id, path=path, total_distance_meters=distance, estimated_walk_time_minutes=round(distance / WALK_SPEED_M_PER_MIN, 2))


@router.get('/api/v1/reroute', response_model=RoutePlan, tags=['Navigation'])
def reroute(current_lat: float = Query(..., ge=-90, le=90), current_lng: float = Query(..., ge=-180, le=180), destination_id: str = Query(...), db: Session = Depends(get_db), route_key: str | None = None):
    return _route_options(current_lat, current_lng, destination_id, db, route_key)[0]


@router.get('/api/v1/graph/nodes', response_model=List[WalkwayNodeSchema], tags=['Navigation'])
def list_graph_nodes(db: Session = Depends(get_db)):
    return [node_schema(n) for n in db.query(WalkwayNode).order_by(WalkwayNode.id)]


@router.get('/api/v1/graph/edges', response_model=List[WalkwayEdgeSchema], tags=['Navigation'])
def list_graph_edges(db: Session = Depends(get_db)):
    graph = CampusGraph(db)
    return [WalkwayEdgeSchema(source_id=s, target_id=t, distance_m=w, bidirectional=True)
            for s, t, w in graph.edges]
