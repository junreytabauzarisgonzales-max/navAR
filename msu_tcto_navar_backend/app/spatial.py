import math

def compute_haversine(lat1: float, lon1: float, lat2: float, lon2: float, *, precise: bool = False) -> float:
    r = 6371000.0
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    delta_phi = math.radians(lat2 - lat1)
    delta_lambda = math.radians(lon2 - lon1)

    a = (
        math.sin(delta_phi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(delta_lambda / 2.0) ** 2
    )
    a = min(1.0, max(0.0, a))
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a))
    return r * c if precise else round(r * c, 2)


def compute_bearing(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    delta_lambda = math.radians(lon2 - lon1)

    y = math.sin(delta_lambda) * math.cos(phi2)
    x = math.cos(phi1) * math.sin(phi2) - math.sin(phi1) * math.cos(phi2) * math.cos(delta_lambda)
    initial_bearing_deg = math.degrees(math.atan2(y, x))
    return round(initial_bearing_deg % 360.0, 2) % 360.0


def get_cardinal_direction(bearing: float) -> str:
    directions = ('North', 'Northeast', 'East', 'Southeast', 'South', 'Southwest', 'West', 'Northwest')
    return directions[int((bearing % 360 + 22.5) // 45) % 8]


def project_point_on_segment(
    lat: float,
    lng: float,
    a_lat: float,
    a_lng: float,
    b_lat: float,
    b_lng: float,
) -> tuple[float, float, float, float]:
    """Project (lat, lng) onto segment a->b.

    Returns (proj_lat, proj_lng, offset_meters, t) where t in [0, 1] is the
    fraction along the segment. Uses a local equirectangular projection in
    meters (campus-scale); offset is the Haversine distance to the projection.
    """
    m_per_deg_lat = 111132.954
    m_per_deg_lng = 111132.954 * math.cos(math.radians((a_lat + b_lat) / 2))
    px, py = lng * m_per_deg_lng, lat * m_per_deg_lat
    ax, ay = a_lng * m_per_deg_lng, a_lat * m_per_deg_lat
    bx, by = b_lng * m_per_deg_lng, b_lat * m_per_deg_lat
    dx, dy = bx - ax, by - ay
    squared = dx * dx + dy * dy
    t = 0.0 if squared == 0 else ((px - ax) * dx + (py - ay) * dy) / squared
    t = max(0.0, min(1.0, t))
    proj_lat = a_lat + (b_lat - a_lat) * t
    proj_lng = a_lng + (b_lng - a_lng) * t
    offset = compute_haversine(lat, lng, proj_lat, proj_lng, precise=True)
    return proj_lat, proj_lng, offset, t
