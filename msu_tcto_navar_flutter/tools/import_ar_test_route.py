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


def load_route(kml):
    root = ElementTree.parse(kml)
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('kml', type=Path)
    args = parser.parse_args()
    try:
        waypoints = load_route(args.kml)
    except (OSError, ValueError, ElementTree.ParseError) as error:
        parser.error(str(error))
    output_dir = Path(__file__).resolve().parents[1] / '.navar-test'
    output_dir.mkdir(exist_ok=True)
    output = output_dir / 'route.json'
    output.write_text(json.dumps({'NAVAR_TEST_ROUTE': json.dumps(waypoints, separators=(',', ':'))}),
                      encoding='utf-8')
    length = sum(meters(a, b) for a, b in zip(waypoints, waypoints[1:]))
    print(f'Private test route: {len(waypoints)} waypoints, {length:.1f} m. Saved to .navar-test/route.json.')


if __name__ == '__main__':
    main()
