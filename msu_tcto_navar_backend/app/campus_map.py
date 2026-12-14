"""Compile campus-scale WGS 84 Point and LineString features into a walkway graph."""

import argparse
import json
import re
from dataclasses import dataclass
from pathlib import Path

from .graph import BUILDING_ENTRANCE_KIND, WAYPOINT_KIND

NODE_METADATA = ('building_name', 'college_code', 'office_code', 'description')
Position = tuple[float, float]  # GeoJSON order: longitude, latitude


@dataclass(frozen=True)
class MapNode:
    position: Position
    name: str
    kind: str = WAYPOINT_KIND
    metadata: dict[str, str] | None = None


@dataclass(frozen=True)
class CampusMap:
    nodes: dict[str, MapNode]
    links: list[tuple[str, str]]
    entrances: dict[str, str]


def _position(raw, label: str) -> Position:
    if (not isinstance(raw, list) or len(raw) != 2
            or any(type(value) not in (int, float) or not -limit <= value <= limit
                   for value, limit in zip(raw, (180, 90)))):
        raise ValueError(f'{label}: expected WGS 84 [longitude, latitude] coordinates')
    return round(raw[0], 8), round(raw[1], 8)


def _identifier(raw, label: str) -> str:
    if not isinstance(raw, str) or not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_-]*', raw):
        raise ValueError(f'{label}: expected an ID using letters, digits, underscores or hyphens')
    return raw


def load_campus_map(path: Path | None = None) -> CampusMap:
    if path is None:
        from .campus_survey import load_survey
        return load_survey().campus
    return compile_campus_map(_read_geojson(path))


def _read_geojson(path: Path):
    with path.open(encoding='utf-8-sig') as stream:
        document = json.load(stream)
    if (not isinstance(document, dict) or document.get('type') != 'FeatureCollection'
            or not isinstance(document.get('features'), list)):
        raise ValueError(f'{path}: expected a GeoJSON FeatureCollection')
    return document['features']


def compile_campus_map(features: list) -> CampusMap:
    nodes, names_by_position, lines, entrances = {}, {}, {}, {}
    for index, feature in enumerate(features, 1):
        label = f'Feature {index}'
        if not isinstance(feature, dict) or feature.get('type') != 'Feature':
            raise ValueError(f'{label}: expected a GeoJSON Feature')
        props, geometry = feature.get('properties'), feature.get('geometry')
        if not isinstance(props, dict) or not isinstance(geometry, dict):
            raise ValueError(f'{label}: expected properties and geometry objects')
        coordinates = geometry.get('coordinates')
        if geometry.get('type') == 'LineString':
            walkway_id = _identifier(props.get('walkway_id'), f'{label} walkway_id')
            if walkway_id in lines or not isinstance(coordinates, list) or len(coordinates) < 2:
                raise ValueError(f'{walkway_id}: expected a unique line ID and at least two vertices')
            lines[walkway_id] = [_position(point, walkway_id) for point in coordinates]
            continue
        if geometry.get('type') != 'Point':
            raise ValueError(f'{label}: only Point and LineString geometry is supported')

        node_id = _identifier(props.get('node_id'), f'{label} node_id')
        position = _position(coordinates, node_id)
        if node_id in nodes or position in names_by_position:
            raise ValueError(f'{node_id}: duplicate point ID or coordinates')
        name = props.get('name')
        kind = props.get('kind') or WAYPOINT_KIND
        if not isinstance(name, str) or not name.strip() or kind not in (WAYPOINT_KIND, BUILDING_ENTRANCE_KIND):
            raise ValueError(f'{node_id}: expected a name and a valid node kind')
        metadata = {key: props[key] for key in NODE_METADATA if props.get(key) not in (None, '')}
        if any(not isinstance(value, str) for value in metadata.values()):
            raise ValueError(f'{node_id}: node metadata must be text')
        nodes[node_id] = MapNode(position, name, kind, metadata)
        names_by_position[position] = node_id

        ids = props.get('destination_ids')
        if ids is not None and ids != '':
            if kind != BUILDING_ENTRANCE_KIND or not isinstance(ids, str):
                raise ValueError(f'{node_id}: destination_ids must be comma-separated text on an entrance')
            for raw in ids.split(','):
                poi_id = _identifier(raw.strip(), f'{node_id} destination_ids')
                if poi_id in entrances:
                    raise ValueError(f'{poi_id}: destination is assigned to more than one entrance or listed twice')
                entrances[poi_id] = node_id

    adjacency = {node_id: set() for node_id in nodes}
    links = []
    for walkway_id, vertices in lines.items():
        for endpoint in (vertices[0], vertices[-1]):
            if endpoint not in names_by_position:
                raise ValueError(f'{walkway_id}: snap each line endpoint to a named Point')
        previous = None
        for index, position in enumerate(vertices):
            if position in names_by_position:
                node_id = names_by_position[position]
            else:
                node_id = f'__bend__:{walkway_id}:{index}'
                nodes[node_id] = MapNode(position, 'Walkway bend')
                adjacency[node_id] = set()
            if previous is not None:
                if position == vertices[index - 1] or node_id in adjacency[previous]:
                    raise ValueError(f'{walkway_id}: zero-length or duplicate walkway segment')
                links.append((previous, node_id))
                adjacency[previous].add(node_id)
                adjacency[node_id].add(previous)
            previous = node_id

    if not links:
        raise ValueError('Campus map has no walkway links')
    pending, visited = [links[0][0]], set()
    while pending:
        current = pending.pop()
        if current not in visited:
            visited.add(current)
            pending.extend(adjacency[current] - visited)
    if disconnected := nodes.keys() - visited:
        raise ValueError(f'Disconnected walkway nodes: {", ".join(sorted(disconnected))}')
    return CampusMap(nodes, links, entrances)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Validate and optionally combine campus walkway GeoJSON layers')
    parser.add_argument('paths', nargs='*', type=Path, help='GeoJSON inputs (defaults to the bundled map)')
    parser.add_argument('--output', type=Path, help='write the validated FeatureCollection here')
    args = parser.parse_args()
    try:
        features = [feature for path in args.paths for feature in _read_geojson(path)]
        campus = compile_campus_map(features) if args.paths else load_campus_map()
        if args.output:
            if not args.paths:
                parser.error('--output requires GeoJSON input files')
            args.output.write_text(json.dumps({'type': 'FeatureCollection', 'features': features},
                                              ensure_ascii=False, indent=2, allow_nan=False) + '\n', encoding='utf-8')
    except (ValueError, OSError) as error:
        parser.error(str(error))
    print(f'{len(campus.nodes)} nodes, {len(campus.links)} links, {len(campus.entrances)} destination assignments')
