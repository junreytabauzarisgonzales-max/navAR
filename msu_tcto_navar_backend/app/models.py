from sqlalchemy import Column, Float, String, ForeignKey
from .database import Base

class POI(Base):
    __tablename__ = "pois"

    id = Column(String, primary_key=True, index=True)
    name = Column(String, nullable=False)
    building = Column(String, nullable=False)
    category = Column(String, nullable=False)
    floor = Column(String, nullable=False)
    zone = Column(String, nullable=False)
    latitude = Column(Float, nullable=False)
    longitude = Column(Float, nullable=False)
    description = Column(String, nullable=True)
    indoor_directions = Column(String, nullable=True)
    image_url = Column(String, nullable=True)
    image_caption = Column(String, nullable=True)
    image_source = Column(String, nullable=True)
    entrance_node_id = Column(String, ForeignKey('walkway_nodes.id'), nullable=True)


class WalkwayNode(Base):
    __tablename__ = 'walkway_nodes'
    id = Column(String, primary_key=True)
    name = Column(String, nullable=False)
    latitude = Column(Float, nullable=False)
    longitude = Column(Float, nullable=False)
    # Typed node kinds (NAvSU-style): 'waypoint' vs 'building_entrance'.
    kind = Column(String, nullable=False, default='waypoint')
    # Building metadata for typed nodes; never overwrites existing coordinates.
    building_name = Column(String, nullable=True)
    college_code = Column(String, nullable=True)
    office_code = Column(String, nullable=True)
    description = Column(String, nullable=True)

class WalkwayEdge(Base):
    __tablename__ = 'walkway_edges'
    source_id = Column(String, ForeignKey('walkway_nodes.id'), primary_key=True)
    target_id = Column(String, ForeignKey('walkway_nodes.id'), primary_key=True)
    # Bidirectional walkable edge; Haversine-verified distance in meters.
    distance_meters = Column(Float, nullable=False)
