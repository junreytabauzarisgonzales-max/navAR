from contextlib import asynccontextmanager
from fastapi import Depends, FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy.orm import Session
from app.config import APP_NAME, CORS_ORIGINS, IS_VERCEL
from app.database import get_db
from app.models import POI, WalkwayNode, WalkwayEdge
from app.seed import seed_database
from app.routers import pois, routing
from fastapi.staticfiles import StaticFiles
from app.static import STATIC_DIR, UPLOAD_DIR

@asynccontextmanager
async def lifespan(app):
    seed_database()
    yield

def health_check(db: Session = Depends(get_db)):
    return {'status': 'online', 'app': APP_NAME, 'poi_count': db.query(POI).count(), 'walkway_node_count': db.query(WalkwayNode).count(), 'walkway_edge_count': db.query(WalkwayEdge).count()}


def create_app(*, include_admin=True):
    app = FastAPI(title=APP_NAME, lifespan=lifespan)
    app.add_middleware(CORSMiddleware, allow_origins=CORS_ORIGINS, allow_credentials='*' not in CORS_ORIGINS, allow_methods=['*'], allow_headers=['*'])
    app.add_api_route('/', health_check)
    app.include_router(pois.router)
    app.include_router(routing.router)
    if include_admin and not IS_VERCEL:
        from app.routers import admin

        app.include_router(admin.router)
    if not IS_VERCEL:
        UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
        app.mount("/static", StaticFiles(directory=str(STATIC_DIR)), name="static")
    return app


app = create_app()


def create_lan_app():
    return create_app(include_admin=False)


if __name__ == '__main__':
    import os
    import uvicorn
    uvicorn.run('main:app', host=os.getenv('HOST', '0.0.0.0'), port=int(os.getenv('PORT', 8000)))
