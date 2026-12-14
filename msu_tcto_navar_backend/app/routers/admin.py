import re
from io import BytesIO
from pathlib import Path
from uuid import uuid4
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status
from PIL import Image, UnidentifiedImageError
from sqlalchemy.orm import Session
from ..database import get_db
from ..models import POI
from ..schemas import POICreate, POIResponse, POIUpdate
from ..static import UPLOAD_DIR
from .pois import _get_poi_or_404, _to_poi_response

router = APIRouter()

@router.post("/api/v1/admin/pois", response_model=POIResponse, status_code=status.HTTP_201_CREATED, tags=["Admin"])
def create_poi(poi_data: POICreate, db: Session = Depends(get_db)):
    if db.get(POI, poi_data.id) is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"POI with ID '{poi_data.id}' already exists.",
        )

    poi = POI(
        id=poi_data.id,
        name=poi_data.name,
        building=poi_data.building,
        category=poi_data.category,
        floor=poi_data.floor,
        zone=poi_data.zone,
        latitude=poi_data.latitude,
        longitude=poi_data.longitude,
        description=poi_data.description,
        indoor_directions=poi_data.indoor_directions,
        image_url=poi_data.image_url,
        image_caption=poi_data.image_caption,
        image_source=poi_data.image_source,
    )
    db.add(poi)
    db.commit()
    db.refresh(poi)
    return _to_poi_response(poi)


@router.put("/api/v1/admin/pois/{poi_id}", response_model=POIResponse, tags=["Admin"])
def update_poi(poi_id: str, poi_data: POIUpdate, db: Session = Depends(get_db)):
    poi = _get_poi_or_404(db, poi_id)
    for field, value in poi_data.model_dump(exclude_unset=True).items():
        if value is not None:
            setattr(poi, field, value)

    db.commit()
    db.refresh(poi)
    return _to_poi_response(poi)


@router.delete("/api/v1/admin/pois/{poi_id}", tags=["Admin"])
def delete_poi(poi_id: str, db: Session = Depends(get_db)):
    poi = _get_poi_or_404(db, poi_id)
    db.delete(poi)
    db.commit()
    return {"detail": f"POI with ID '{poi_id}' deleted."}



@router.post('/api/v1/admin/pois/{poi_id}/upload-photo', response_model=POIResponse, tags=['Admin'])
async def upload_photo(poi_id: str, file: UploadFile = File(...), db: Session = Depends(get_db)):
    poi = _get_poi_or_404(db, poi_id)
    if not re.fullmatch(r'[A-Za-z0-9_-]+', poi_id):
        raise HTTPException(400, 'POI ID is not a safe image filename.')
    if Path(file.filename or '').suffix.lower() != '.jpg':
        raise HTTPException(415, 'Upload a .jpg image.')
    data = await file.read(5 * 1024 * 1024 + 1)
    await file.close()
    if len(data) > 5 * 1024 * 1024:
        raise HTTPException(413, 'Image must be at most 5 MB.')
    try:
        with Image.open(BytesIO(data)) as image:
            if image.format != 'JPEG':
                raise HTTPException(415, 'File must contain JPEG image data.')
            image.verify()
    except (UnidentifiedImageError, OSError, Image.DecompressionBombError):
        raise HTTPException(415, 'Invalid JPEG image.')
    target = UPLOAD_DIR / f'{poi_id}.jpg'
    temporary = UPLOAD_DIR / f'{uuid4().hex}.tmp'
    try:
        temporary.write_bytes(data)
        temporary.replace(target)
        poi.image_url = f'/static/uploads/{poi_id}.jpg'
        db.commit()
        db.refresh(poi)
    finally:
        temporary.unlink(missing_ok=True)
    return _to_poi_response(poi)
