"""Build the campus graph from the supplied KML trace and its mapped joins."""

import json
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

from .campus_map import CampusMap, MapNode
from .graph import BUILDING_ENTRANCE_KIND
from .spatial import project_point_on_segment

DATA = Path(__file__).resolve().parent / 'data' / 'campus_survey.json'
PLACEMARK_PREFIX = 'KML_'
FISHERIES = {'second_gate', 'cof', 'marine_science_museum', 'dormitel'}


@dataclass(frozen=True)
class Survey:
    campus: CampusMap
    catalog: dict[str, dict]
    registrar_links: dict[str, list[tuple[str, str]]]


@lru_cache(maxsize=1)
def load_survey() -> Survey:
    data = json.loads(DATA.read_text(encoding='utf-8'))
    lines = [list(map(tuple, line)) for line in data['paths']]
    cuts = [[{0.0: a, 1.0: b} for a, b in zip(line, line[1:])] for line in lines]
    nodes, ids, entrances, catalog = {}, {}, {}, {}
    connectors = []

    def node(position, *, key=None, name='Campus walkway', kind='waypoint'):
        if position in ids:
            if key is not None:
                raise ValueError(f'Duplicate mapped destination at {position}')
            return ids[position]
        key = key or f'{PLACEMARK_PREFIX}W{len(ids):03d}'
        ids[position] = key
        nodes[key] = MapNode(position, name, kind)
        return key

    def attach(position, line_no, max_gap):
        line = lines[line_no - 1]
        def candidate(i):
            lat, lng, meters, fraction = project_point_on_segment(
                *position[::-1], *line[i][::-1], *line[i + 1][::-1])
            return meters, i, fraction, (round(lng, 8), round(lat, 8))
        meters, i, fraction, point = min(candidate(i) for i in range(len(line) - 1))
        if meters > max_gap:
            raise ValueError(f'Unresolved join to path {line_no}: {meters:.2f} m')
        # Round projections to the same precision as the KML-derived survey.
        cuts[line_no - 1][i][fraction] = point
        return i + fraction, point

    registrar_joins = []
    for line, endpoint, into, *limit in data['junctions']:
        origin = lines[line - 1][endpoint]
        chainage, target = attach(origin, into, limit[0] if limit else 1)
        connectors.append((origin, target, 'gym' if (line, into) == (2, 1) else None))
        if (line, into) == (2, 1):
            registrar_joins.append(chainage)

    for poi_id, name, category, line, raw in data['destinations']:
        point = tuple(raw)
        entrance = node(point, key=f'{PLACEMARK_PREFIX}P_{poi_id}', name=name,
                        kind=BUILDING_ENTRANCE_KIND)
        entrances[poi_id] = entrance
        _, target = attach(point, line, 5.5)
        connectors.append((point, target, 'shared' if poi_id in {'main_gate', 'poi_01'} else None))
        catalog[poi_id] = dict(name=name, building=name, category=category,
                               floor='', zone='Fisheries Zone' if poi_id in FISHERIES else 'Main Campus Zone',
                               longitude=point[0], latitude=point[1])

    for office in data.get('offices', []):
        poi_id, building_id = office['id'], office['building_id']
        if poi_id in catalog or building_id not in catalog:
            raise ValueError(f'Invalid office ID or mapped building: {poi_id} / {building_id}')
        building = catalog[building_id]
        entrances[poi_id] = entrances[building_id]
        catalog[poi_id] = {
            **building,
            'name': office['name'], 'category': office['category'],
            'floor': office.get('floor', ''),
            'indoor_directions': office.get('indoor_directions'),
        }

    links = set()
    variants = {'registrar_cas': set(), 'registrar_gym': set()}
    fork, rejoin = sorted(registrar_joins)

    def link(a, b, branch=None):
        if a == b:
            return
        edge = tuple(sorted((node(a), node(b))))
        links.add(edge)
        if branch in ('cas', 'shared'):
            variants['registrar_cas'].add(edge)
        if branch in ('gym', 'shared'):
            variants['registrar_gym'].add(edge)

    for line, segments in enumerate(cuts, 1):
        for index, segment in enumerate(segments):
            for (first, a), (last, b) in zip(sorted(segment.items()), sorted(segment.items())[1:]):
                mid = index + (first + last) / 2
                branch = ('cas' if fork < mid < rejoin else 'shared') if line == 1 else ('gym' if line == 2 else None)
                link(a, b, branch)
    for a, b, branch in connectors:
        link(a, b, branch)

    adjacency = {key: set() for key in nodes}
    for a, b in links:
        adjacency[a].add(b)
        adjacency[b].add(a)
    pending, visited = [entrances['main_gate']], set()
    while pending:
        current = pending.pop()
        if current not in visited:
            visited.add(current)
            pending.extend(adjacency[current] - visited)
    if len(visited) != len(nodes):
        raise ValueError('The mapped campus survey has disconnected walkways')

    return Survey(CampusMap(nodes, sorted(links), entrances), catalog,
                  {key: sorted(edges) for key, edges in variants.items()})
