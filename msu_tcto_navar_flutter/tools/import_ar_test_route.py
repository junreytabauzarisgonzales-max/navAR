"""Convert one KML path and destination pin to private Flutter build defines."""

import argparse
import json
from math import cos, hypot, isfinite, radians
from pathlib import Path
from xml.etree import ElementTree


def positions(element):
    coordinate_string = element.findtext('{*}coordinates', '')
    result = []
    for token in coordinate_string.split():
        lng, lat = map(float, token.split(',')[:2])
        if not (isfinite(lat) and isfinite(lng) and abs(lat) <= 90 and abs(lng) <= 180):
            raise ValueError('Invalid KML coordinates')
        result.append([lat, lng])
    return result


def meters(a, b):
    return 111195 * hypot(a[0] - b[0], (a[1] - b[1]) * cos(radians((a[0] + b[0]) / 2)))


def load_route(root):
    paths = root.findall('.//{*}Placemark//{*}LineString')
    pins = root.findall('.//{*}Placemark//{*}Point')
    if len(paths) != 1 or len(pins) != 1:
        raise ValueError('Provide one drawn path and one destination pin')
    waypoints = []
    for point in positions(paths[0]):
        if not waypoints or point != waypoints[-1]:
            waypoints.append(point)
    pin = positions(pins[0])
    if len(waypoints) < 2 or len(pin) != 1:
        raise ValueError('The path needs at least two vertices and the pin needs one position')
    pin = pin[0]
    if meters(pin, waypoints[0]) < meters(pin, waypoints[-1]):
        waypoints.reverse()
    if meters(pin, waypoints[-1]) > 5:
        raise ValueError('Draw the path to within 5 m of the destination pin')
    if pin != waypoints[-1]:
        waypoints.append(pin)
    return waypoints


def load_home(root):
    placemarks = root.findall('.//{*}Placemark')
    pins = {}
    for placemark in placemarks:
        name = placemark.findtext('{*}name', '').lower().split()
        if 'home' not in name:
            continue
        marker = placemark.find('{*}Point')
        if marker is not None:
            role = next((role for role in ('start', 'end')
                         if any(word.startswith(role) for word in name)), None)
            if role:
                if role in pins or len(positions(marker)) != 1:
                    raise ValueError(f'Expected one Home {role} pin')
                pins[role] = positions(marker)[0]
    if len(pins) != 2:
        raise ValueError('Expected a Home start pin and a Home end pin')

    matches = []
    for line in root.findall('.//{*}Placemark//{*}LineString'):
        points = positions(line)
        if len(points) < 2:
            continue
        for ordered in (points, points[::-1]):
            if meters(ordered[0], pins['start']) <= 3 and meters(ordered[-1], pins['end']) <= 3:
                matches.append(ordered)
    if len(matches) != 1:
        raise ValueError('Expected one path between the two Home pins')
    # Use the named arrival pin without adding a tiny final leg on short sketches.
    matches[0][-1] = pins['end']
    return [point for index, point in enumerate(matches[0])
            if index == 0 or point != matches[0][index - 1]]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('kml', type=Path)
    parser.add_argument('--home', action='store_true', help='Extract the Home path and pins from a combined campus KML')
    args = parser.parse_args()
    try:
        root = ElementTree.parse(args.kml)
        waypoints = load_home(root) if args.home else load_route(root)
        if len(waypoints) < 2:
            raise ValueError('The route needs at least two distinct waypoints')
    except (OSError, ValueError, ElementTree.ParseError) as error:
        parser.error(str(error))
    output_dir = Path(__file__).resolve().parents[1] / '.navar-test'
    output_dir.mkdir(exist_ok=True)
    output = output_dir / ('home.json' if args.home else 'route.json')
    key = 'NAVAR_HOME_ROUTE' if args.home else 'NAVAR_TEST_ROUTE'
    output.write_text(json.dumps({key: json.dumps(waypoints, separators=(',', ':'))}),
                      encoding='utf-8')
    length = sum(meters(a, b) for a, b in zip(waypoints, waypoints[1:]))
    print(f'Private route: {len(waypoints)} waypoints, {length:.1f} m. Saved to .navar-test/{output.name}.')


if __name__ == '__main__':
    main()
