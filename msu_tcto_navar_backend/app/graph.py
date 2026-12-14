import heapq
import math
from dataclasses import dataclass
from typing import Optional
from fastapi import HTTPException
from .models import WalkwayNode, WalkwayEdge
from .spatial import compute_haversine, project_point_on_segment

SNAP_VIRTUAL_ID = '__snap__'
WALK_SPEED_M_PER_MIN = 80.0

# Building entrance walkway nodes get typed metadata; everything else is a waypoint.
BUILDING_ENTRANCE_KIND = 'building_entrance'
WAYPOINT_KIND = 'waypoint'


@dataclass
class GraphSnap:
    kind: str  # 'node' | 'edge'
    lat: float
    lng: float
    offset_meters: float
    node_id: Optional[str] = None
    edge_source_id: Optional[str] = None
    edge_target_id: Optional[str] = None
    edge_fraction: float = 0.0


class CampusGraph:
    def __init__(self, db):
        self._load(db.query(WalkwayNode).all(), db.query(WalkwayEdge).all())

    @classmethod
    def from_walkways(cls, nodes, edges):
        graph = cls.__new__(cls)
        graph._load(nodes, edges)
        return graph

    def _load(self, nodes, edges):
        self.nodes = {n.id: n for n in nodes}
        self.adjacency = {n: [] for n in self.nodes}
        self.weights = {}
        for edge in edges:
            if edge.source_id in self.nodes and edge.target_id in self.nodes and edge.source_id != edge.target_id:
                if not math.isfinite(edge.distance_meters) or edge.distance_meters < 0:
                    raise HTTPException(503, 'Invalid walkway edge distance.')
                key = tuple(sorted((edge.source_id, edge.target_id)))
                weight = self._verified_distance(edge)
                self.weights[key] = min(weight, self.weights.get(key, weight))
        self.edges = [(a, b, w) for (a, b), w in sorted(self.weights.items())]
        for a, b, weight in self.edges:
            self.adjacency[a].append((b, weight))
            self.adjacency[b].append((a, weight))

    def _verified_distance(self, edge: WalkwayEdge) -> float:
        """Use stored weight, but verify/floor it with live Haversine."""
        a = self.nodes[edge.source_id]
        b = self.nodes[edge.target_id]
        haversine = compute_haversine(a.latitude, a.longitude, b.latitude, b.longitude)
        stored = edge.distance_meters
        return round(max(stored, haversine), 2)

    def get_nearest_node(self, lat, lng):
        if not self.nodes:
            raise HTTPException(503, 'Campus walkway graph is empty.')
        return min(self.nodes, key=lambda key: (compute_haversine(
            lat, lng, self.nodes[key].latitude, self.nodes[key].longitude, precise=True), key))

    def snap(self, lat: float, lng: float) -> GraphSnap:
        """Snap raw GPS to the nearest walkable node OR point on any edge."""
        if not self.nodes:
            raise HTTPException(503, 'Campus walkway graph is empty.')

        node_id = self.get_nearest_node(lat, lng)
        node = self.nodes[node_id]
        node_dist = compute_haversine(lat, lng, node.latitude, node.longitude, precise=True)
        best = GraphSnap(kind='node', lat=node.latitude, lng=node.longitude,
                         offset_meters=node_dist, node_id=node_id)

        for source_id, target_id, _weight in self.edges:
            a = self.nodes[source_id]
            b = self.nodes[target_id]
            proj_lat, proj_lng, offset, t = project_point_on_segment(
                lat, lng, a.latitude, a.longitude, b.latitude, b.longitude)
            if not 0 < t < 1 or offset >= best.offset_meters - 1e-6:
                continue
            best = GraphSnap(kind='edge', lat=proj_lat, lng=proj_lng,
                             offset_meters=offset, edge_source_id=source_id,
                             edge_target_id=target_id, edge_fraction=t)
        return best

    def shortest_path(self, start, target):
        if start not in self.nodes or target not in self.nodes:
            raise HTTPException(404, 'Node not found in campus graph.')
        return self._dijkstra(self.adjacency, start, target)

    def _dijkstra(self, adjacency, start, target):
        if start not in adjacency or target not in adjacency:
            raise HTTPException(404, 'Node not found in campus graph.')
        queue = [(0.0, start, [start])]
        visited = set()
        while queue:
            distance, node, path = heapq.heappop(queue)
            if node in visited:
                continue
            if node == target:
                return path, round(distance, 2)
            visited.add(node)
            for neighbor, weight in adjacency.get(node, []):
                if neighbor not in visited:
                    heapq.heappush(queue, (distance + weight, neighbor, path + [neighbor]))
        raise HTTPException(404, 'No walkable route found.')

    def segment_weight(self, source, target, snap: GraphSnap) -> float:
        if source != SNAP_VIRTUAL_ID:
            return self.weights[tuple(sorted((source, target)))]
        a, b = snap.edge_source_id, snap.edge_target_id
        weight = self.weights[(a, b)]
        source_part = round(weight * snap.edge_fraction, 2)
        return source_part if target == a else round(weight - source_part, 2)

    def shortest_path_from_point(self, lat: float, lng: float, target: str):
        """Snap (lat,lng) to nearest node/edge, then Dijkstra to `target`.

        Returns (snap, ordered_path). `ordered_path` may contain
        SNAP_VIRTUAL_ID as the first element when snapped onto an edge.
        """
        if target not in self.nodes:
            raise HTTPException(404, 'Node not found in campus graph.')
        snap = self.snap(lat, lng)

        if snap.kind == 'node':
            path, _ = self.shortest_path(snap.node_id, target)
            return snap, path

        adjacency = {key: list(value) for key, value in self.adjacency.items()}
        a = snap.edge_source_id
        b = snap.edge_target_id
        adjacency[SNAP_VIRTUAL_ID] = [(n, self.segment_weight(SNAP_VIRTUAL_ID, n, snap)) for n in (a, b)]
        path, _ = self._dijkstra(adjacency, SNAP_VIRTUAL_ID, target)
        return snap, path
