import os
from pathlib import Path
from tempfile import TemporaryDirectory
from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parent.parent
IS_VERCEL = os.getenv('VERCEL') == '1'
if IS_VERCEL:
    # Each function process seeds its own database on writable temporary storage.
    _runtime_dir = TemporaryDirectory(prefix='navar-')
    DATABASE_URL = f"sqlite:///{Path(_runtime_dir.name) / 'campus_data.db'}"
else:
    load_dotenv(ROOT / '.env')
    DATABASE_URL = os.getenv('DATABASE_URL', f"sqlite:///{ROOT / 'campus_data.db'}")
APP_NAME = os.getenv('APP_NAME', 'MSU-TCTO NavAR Backend API')
CORS_ORIGINS = [s.strip() for s in os.getenv('CORS_ORIGINS', '*').split(',') if s.strip()]
