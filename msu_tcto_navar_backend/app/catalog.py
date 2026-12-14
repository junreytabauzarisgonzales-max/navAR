"""Gallery metadata. Photos sourced from the official university website.

Campus overview images are deliberately labelled where an office-specific
photo is unavailable. Do not imply those photos identify the destination.
"""
from sqlalchemy import inspect, text

DESCRIPTIONS = {
    'poi_01': 'Find the campus registrar for student records and registration enquiries.',
    'poi_02': 'Office of the Vice Chancellor at the CASS Building.',
    'poi_03': 'The ICTO and Chancellor’s Office are in Bulante Hall Building.',
    'poi_04': 'Explore the college offices for arts, sciences and social science disciplines.',
    'poi_05': 'Locate the mathematical sciences offices on the second floor of the CASS Building.',
    'poi_06': 'Find the college offices for business, accountancy and management studies.',
    'poi_07': 'Locate the College of Education and its academic offices.',
    'poi_08': 'Find the Islamic and Arabic studies offices in the Academic Building.',
    'poi_09': 'Locate the computer studies offices in the Academic Building.',
    'poi_10': 'Find the College of Law offices in the Academic Building.',
    'poi_11': 'Explore the fisheries, oceanography and environmental science college in the Fisheries Zone.',
}
PREVIOUS_DESCRIPTIONS = {
    'poi_02': 'Locate the Vice Chancellor office in Executive Hall on the main campus.',
    'poi_03': 'Find the ICTO and Chancellor offices in the Administration Building.',
    'poi_08': 'Find the Islamic and Arabic studies offices in the Academic Complex.',
    'poi_09': 'Locate the computer studies offices on the third floor of the Academic Complex.',
    'poi_10': 'Find the College of Law and its academic offices on the main campus.',
}
PHOTOS = {
    'poi_04': ('cass.jpg', 'CASS building', 'https://msutcto.edu.ph/programs/cas'),
    'poi_05': ('cass.jpg', 'CASS building exterior', 'https://msutcto.edu.ph/programs/cas'),
    'poi_07': ('coed.jpg', 'College of Education building', 'https://msutcto.edu.ph/programs/coed'),
    'poi_08': ('cias.jpg', 'CIAS building photo', 'https://msutcto.edu.ph/programs/cias'),
    'poi_09': ('ccs.jpg', 'CCS building photo', 'https://msutcto.edu.ph/programs/iict'),
    'poi_11': ('cofest.jpg', 'COFEST Fisheries campus building', 'https://msutcto.edu.ph/programs/cofest'),
}

def migrate_walkway_columns(engine):
    """Additive SQLite migration for typed walkway nodes; preserve coordinates/data."""
    columns = {c['name'] for c in inspect(engine).get_columns('walkway_nodes')}
    with engine.begin() as connection:
        for name, sql_type in (('kind', 'VARCHAR'), ('building_name', 'VARCHAR'),
                               ('college_code', 'VARCHAR'), ('office_code', 'VARCHAR'),
                               ('description', 'VARCHAR')):
            if name not in columns:
                connection.execute(text(f'ALTER TABLE walkway_nodes ADD COLUMN {name} {sql_type}'))


def migrate_gallery_columns(engine):
    """Add missing catalog columns without replacing existing POIs."""
    columns = {c['name'] for c in inspect(engine).get_columns('pois')}
    with engine.begin() as connection:
        for name in ('description', 'image_url', 'image_caption', 'image_source', 'indoor_directions'):
            if name not in columns:
                connection.execute(text(f'ALTER TABLE pois ADD COLUMN {name} VARCHAR'))
        if 'entrance_node_id' not in columns:
            connection.execute(text('ALTER TABLE pois ADD COLUMN entrance_node_id VARCHAR REFERENCES walkway_nodes(id)'))

def seed_gallery(db, model):
    for poi_id, description in DESCRIPTIONS.items():
        poi = db.get(model, poi_id)
        if poi is None:
            continue
        if poi.description is None or poi.description == PREVIOUS_DESCRIPTIONS.get(poi_id):
            poi.description = description
        if poi_id == 'poi_10' and poi.image_url == 'assets/gallery/law.jpg' and poi.image_caption == 'College of Law photo':
            poi.image_url = None
        if poi.image_url is None:
            filename, caption, source = PHOTOS.get(poi_id, ('campus.jpg', 'Campus overview · office photo coming soon', 'https://msutcto.edu.ph/about/campus'))
            poi.image_url = f'assets/gallery/{filename}'
            poi.image_caption = caption
            poi.image_source = source
