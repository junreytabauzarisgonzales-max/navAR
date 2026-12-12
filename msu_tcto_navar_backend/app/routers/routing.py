from typing import List
from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session
from ..database import get_db
from ..graph import CampusGraph, WALK_SPEED_M_PER_MIN
from ..models import WalkwayNode
from ..route_plan import build_route_plan, node_schema
from ..schemas import (Coordinate, PathResponse, RoutePlan,
                       WalkwayNodeSchema, WalkwayEdgeSchema)
from .pois import _get_poi_or_404

router = APIRouter()

@router.get('/route', response_model=RoutePlan, tags=['Navigation'])
@router.get('/api/v1/route/plan', response_model=RoutePlan, tags=['Navigation'])
@router.get('/api/v1/route', response_model=RoutePlan, tags=['Navigation'])
def get_walkable_route(start_lat: float = Query(..., ge=-90, le=90), start_lng: float = Query(..., ge=-180, le=180), destination_id: str = Query(...), db: Session = Depends(get_db)):
    """Snap to a node or edge and return the typed Dijkstra route plus legacy waypoints."""
    destination = _get_poi_or_404(db, destination_id)
    graph = CampusGraph(db)
    target = destination.entrance_node_id or graph.get_nearest_node(destination.latitude, destination.longitude)
    snap, path = graph.shortest_path_from_point(start_lat, start_lng, target)
    return build_route_plan(graph, snap, path, Coordinate(lat=start_lat, lng=start_lng), destination)

@router.get('/api/v1/path', response_model=PathResponse, tags=['Navigation'])
def get_shortest_path(start_node_id: str, target_node_id: str, db: Session = Depends(get_db)):
    path, distance = CampusGraph(db).shortest_path(start_node_id, target_node_id)
    return PathResponse(start_node_id=start_node_id, target_node_id=target_node_id, path=path, total_distance_meters=distance, estimated_walk_time_minutes=round(distance / WALK_SPEED_M_PER_MIN, 2))


@router.get('/api/v1/reroute', response_model=RoutePlan, tags=['Navigation'])
def reroute(current_lat: float = Query(..., ge=-90, le=90), current_lng: float = Query(..., ge=-180, le=180), destination_id: str = Query(...), db: Session = Depends(get_db)):
    return get_walkable_route(current_lat, current_lng, destination_id, db)


@router.get('/api/v1/graph/nodes', response_model=List[WalkwayNodeSchema], tags=['Navigation'])
def list_graph_nodes(db: Session = Depends(get_db)):
    return [node_schema(n) for n in db.query(WalkwayNode).order_by(WalkwayNode.id)]


@router.get('/api/v1/graph/edges', response_model=List[WalkwayEdgeSchema], tags=['Navigation'])
def list_graph_edges(db: Session = Depends(get_db)):
    graph = CampusGraph(db)
    return [WalkwayEdgeSchema(source_id=s, target_id=t, distance_m=w, bidirectional=True)
            for s, t, w in graph.edges]
