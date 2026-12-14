from .graph import CampusGraph, GraphSnap, SNAP_VIRTUAL_ID, WALK_SPEED_M_PER_MIN, BUILDING_ENTRANCE_KIND, WAYPOINT_KIND
from .models import POI, WalkwayNode
from .schemas import Coordinate, GraphSnap as GraphSnapSchema, RoutePlan, RouteSegment, WalkwayNodeSchema
from .spatial import compute_haversine, compute_bearing, get_cardinal_direction


def node_schema(node: WalkwayNode) -> WalkwayNodeSchema:
    return WalkwayNodeSchema(
        id=node.id, name=node.name, latitude=node.latitude, longitude=node.longitude,
        kind=BUILDING_ENTRANCE_KIND if node.kind == BUILDING_ENTRANCE_KIND else WAYPOINT_KIND,
        building_name=node.building_name, college_code=node.college_code,
        office_code=node.office_code, description=node.description,
    )


def build_route_plan(graph: CampusGraph, snap: GraphSnap, path: list[str],
                     raw_start: Coordinate, destination: POI, *,
                     route_key: str | None = None, route_label: str | None = None) -> RoutePlan:
    entries = []
    for index, node_id in enumerate(path):
        if node_id == SNAP_VIRTUAL_ID:
            node = WalkwayNodeSchema(id=node_id, name='the campus walkway', latitude=snap.lat, longitude=snap.lng)
        else:
            node = node_schema(graph.nodes[node_id])
        weight = graph.segment_weight(path[index - 1], node_id, snap) if index else 0.0
        entries.append((node, weight))

    target = entries[-1][0]
    # An explicit entrance is the outdoor arrival point, not a straight-line
    # connector through a building to its catalog pin.
    mapped = route_key is not None or destination.entrance_node_id is not None
    arrival = WalkwayNodeSchema(
        id=destination.id, name=destination.name, kind=BUILDING_ENTRANCE_KIND,
        latitude=target.latitude if mapped else destination.latitude,
        longitude=target.longitude if mapped else destination.longitude,
        building_name=destination.building, description=destination.description,
    )
    entries.append((arrival, compute_haversine(target.latitude, target.longitude,
                                               arrival.latitude, arrival.longitude)))

    def bearing(a: Coordinate, b: Coordinate) -> float | None:
        return None if a == b else compute_bearing(a.lat, a.lng, b.lat, b.lng)

    snap_point = Coordinate(lat=snap.lat, lng=snap.lng)
    offset = round(snap.offset_meters, 2)
    waypoints, instructions, segments = [raw_start], [], []
    remaining = sum(weight for _, weight in entries)
    total = round(offset + remaining, 2)
    for index, (node, weight) in enumerate(entries):
        point = Coordinate(lat=node.latitude, lng=node.longitude)
        incoming = bearing(waypoints[-1], point)
        remaining -= weight
        segments.append(RouteSegment(
            index=index, node_id=node.id, name=node.name, kind=node.kind,
            coordinates=point, distance_m=weight, bearing_deg=incoming if index else None,
            remaining_distance_m=round(max(0, remaining), 2), building_name=node.building_name,
            college_code=node.college_code, office_code=node.office_code, description=node.description,
        ))
        if incoming is not None:
            waypoints.append(point)
            distance = weight if index else offset
            if distance >= 1:
                instructions.append(f'Head {get_cardinal_direction(incoming)} toward {node.name} for {round(distance)} m.')
            else:
                instructions.append(f'Continue toward {node.name}.')
    instructions.append(f'Arrive at {"the entrance for " if mapped else ""}{destination.name}.')

    return RoutePlan(
        destination_id=destination.id, destination=segments[-1].coordinates, target_node_id=target.id,
        route_key=route_key, route_label=route_label,
        start_snap=GraphSnapSchema(kind=snap.kind, point=snap_point, offset_meters=offset,
                                   bearing_deg=bearing(raw_start, snap_point), node_id=snap.node_id,
                                   edge_source_id=snap.edge_source_id, edge_target_id=snap.edge_target_id),
        total_distance_m=total, total_remaining_distance_m=total, total_distance_meters=total,
        estimated_walk_time_minutes=round(total / WALK_SPEED_M_PER_MIN, 2),
        segments=segments, waypoints=waypoints, turn_instructions=instructions,
    )
