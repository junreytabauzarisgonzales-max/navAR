from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session
from ..database import get_db
from ..models import POI
from ..schemas import Coordinate, POIResponse, POICreate, POIUpdate, ZoneSummary
from ..spatial import compute_haversine, compute_bearing

router = APIRouter()

# Keep legacy catalog entries in local databases for future office metadata,
# but do not advertise their obsolete pins as mapped destinations.
PENDING_ENTRANCE_IDS = {'poi_02', 'poi_03', 'poi_05', 'poi_08', 'poi_09', 'poi_10', 'poi_11'}


def _public_pois(db):
    return db.query(POI).filter(
        (POI.entrance_node_id.is_not(None)) | (~POI.id.in_(PENDING_ENTRANCE_IDS))
    ).all()

def _to_poi_response(
    poi: POI,
    user_lat: Optional[float] = None,
    user_lng: Optional[float] = None,
) -> POIResponse:
    item = POIResponse(
        id=poi.id,
        name=poi.name,
        building=poi.building,
        category=poi.category,
        floor=poi.floor,
        zone=poi.zone,
        description=poi.description,
        indoor_directions=poi.indoor_directions,
        image_url=poi.image_url,
        image_caption=poi.image_caption,
        image_source=poi.image_source,
        coordinates=Coordinate(lat=poi.latitude, lng=poi.longitude),
    )
    if user_lat is not None and user_lng is not None:
        item.distance_meters = compute_haversine(
            user_lat, user_lng, poi.latitude, poi.longitude
        )
        item.bearing_degrees = compute_bearing(
            user_lat, user_lng, poi.latitude, poi.longitude
        )
    return item


def _get_poi_or_404(db: Session, poi_id: str) -> POI:
    poi = db.get(POI, poi_id)
    if poi is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"POI with ID '{poi_id}' not found.",
        )
    return poi


@router.get("/api/v1/pois", response_model=List[POIResponse], tags=["Points of Interest"])
def list_pois(
    zone: Optional[str] = Query(None, description="Filter by zone, e.g., 'Main Campus Zone' or 'Fisheries Zone'"),
    category: Optional[str] = Query(None, description="Filter by category, e.g., 'Academic Offices'"),
    search: Optional[str] = Query(None, description="Search query string against name, building, or floor"),
    user_lat: Optional[float] = Query(None, description="User current latitude"),
    user_lng: Optional[float] = Query(None, description="User current longitude"),
    db: Session = Depends(get_db),
):
    results = _public_pois(db)

    if zone:
        results = [p for p in results if zone.lower() in p.zone.lower()]

    if category and category.lower() == 'buildings':
        results = [p for p in results if p.building and p.building.strip()]
    elif category:
        terms = {
            'offices': ('office',),
            'buildings': ('building',),
            'facilities': ('facilit',),
            'departments': ('department', 'academic'),
        }.get(category.lower(), (category.lower(),))
        results = [p for p in results if any(term in p.category.lower() for term in terms)]

    if search:
        query_str = search.lower()
        results = [
            p
            for p in results
            if query_str in p.name.lower()
            or query_str in p.building.lower()
            or query_str in p.floor.lower()
            or query_str in (p.description or '').lower()
            or query_str in (p.indoor_directions or '').lower()
        ]
    return [_to_poi_response(poi, user_lat, user_lng) for poi in results]


@router.get("/api/v1/pois/{poi_id}", response_model=POIResponse, tags=["Points of Interest"])
def get_poi_by_id(
    poi_id: str,
    user_lat: Optional[float] = Query(None),
    user_lng: Optional[float] = Query(None),
    db: Session = Depends(get_db),
):
    return _to_poi_response(_get_poi_or_404(db, poi_id), user_lat, user_lng)


@router.get("/api/v1/zones", response_model=List[ZoneSummary], tags=["Metadata"])
def get_zone_summaries(db: Session = Depends(get_db)):
    zones_map: dict[str, int] = {}
    for poi in _public_pois(db):
        zone_name = poi.zone
        zones_map[zone_name] = zones_map.get(zone_name, 0) + 1

    return [ZoneSummary(zone=z, poi_count=c) for z, c in zones_map.items()]
