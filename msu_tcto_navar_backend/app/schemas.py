from typing import List, Literal, Optional
from pydantic import BaseModel, Field

class Coordinate(BaseModel):
    lat: float = Field(ge=-90, le=90)
    lng: float = Field(ge=-180, le=180)


class POIBase(BaseModel):
    description: Optional[str] = None
    indoor_directions: Optional[str] = None
    image_url: Optional[str] = None
    image_caption: Optional[str] = None
    image_source: Optional[str] = None
    name: str
    building: str
    category: str
    floor: str
    zone: str
    coordinates: Coordinate


class POIResponse(POIBase):
    id: str
    distance_meters: Optional[float] = None
    bearing_degrees: Optional[float] = None


class POICreate(BaseModel):
    description: Optional[str] = None
    indoor_directions: Optional[str] = None
    image_url: Optional[str] = None
    image_caption: Optional[str] = None
    image_source: Optional[str] = None
    id: str
    name: str
    building: str
    category: str
    floor: str
    zone: str
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)


class POIUpdate(BaseModel):
    description: Optional[str] = None
    indoor_directions: Optional[str] = None
    image_url: Optional[str] = None
    image_caption: Optional[str] = None
    image_source: Optional[str] = None
    name: Optional[str] = None
    building: Optional[str] = None
    category: Optional[str] = None
    floor: Optional[str] = None
    zone: Optional[str] = None
    latitude: Optional[float] = None
    longitude: Optional[float] = None


class ZoneSummary(BaseModel):
    zone: str
    poi_count: int


class RouteResponse(BaseModel):
    destination_id: str
    total_distance_meters: float
    estimated_walk_time_minutes: float
    waypoints: List[Coordinate]
    turn_instructions: List[str]


class PathResponse(BaseModel):
    start_node_id: str
    target_node_id: str
    path: List[str]
    total_distance_meters: float
    estimated_walk_time_minutes: float


NodeKind = Literal['waypoint', 'building_entrance']


class WalkwayNodeSchema(BaseModel):
    id: str
    name: str
    kind: NodeKind = 'waypoint'
    latitude: float
    longitude: float
    building_name: Optional[str] = None
    college_code: Optional[str] = None
    office_code: Optional[str] = None
    description: Optional[str] = None


class WalkwayEdgeSchema(BaseModel):
    source_id: str
    target_id: str
    distance_m: float = Field(ge=0)
    bidirectional: bool = True


class GraphSnap(BaseModel):
    """Where raw GPS was snapped onto the walkable graph."""
    kind: Literal['node', 'edge']
    point: Coordinate
    offset_meters: float = 0.0
    bearing_deg: Optional[float] = Field(default=None, ge=0, lt=360)
    node_id: Optional[str] = None
    edge_source_id: Optional[str] = None
    edge_target_id: Optional[str] = None


class RouteSegment(BaseModel):
    """One ordered route entry. `distance_m`/`bearing_deg` describe the incoming
    segment from the previous entry; `remaining_distance_m` is total remaining
    distance to the destination along the route."""
    index: int
    node_id: str
    kind: NodeKind = 'waypoint'
    name: str
    coordinates: Coordinate
    distance_m: float = Field(default=0, ge=0)
    bearing_deg: Optional[float] = Field(default=None, ge=0, lt=360)
    remaining_distance_m: float = Field(default=0, ge=0)
    building_name: Optional[str] = None
    college_code: Optional[str] = None
    office_code: Optional[str] = None
    description: Optional[str] = None


class RoutePlan(RouteResponse):
    route_key: Optional[str] = None
    route_label: Optional[str] = None
    destination: Coordinate
    target_node_id: str
    start_snap: GraphSnap
    total_distance_m: float
    total_remaining_distance_m: float
    segments: List[RouteSegment]
