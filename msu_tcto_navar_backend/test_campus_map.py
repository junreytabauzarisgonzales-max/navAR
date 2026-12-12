import unittest

from app.campus_map import compile_campus_map, load_campus_map


def point(node_id, coordinates, destination_ids=None):
    return {'type': 'Feature', 'properties': {
        'node_id': node_id, 'name': node_id,
        'kind': 'building_entrance' if destination_ids else 'waypoint',
        'destination_ids': destination_ids,
    }, 'geometry': {'type': 'Point', 'coordinates': coordinates}}


def walkway(walkway_id, *vertices):
    return {'type': 'Feature', 'properties': {'walkway_id': walkway_id},
            'geometry': {'type': 'LineString', 'coordinates': list(vertices)}}


class CampusMapTests(unittest.TestCase):
    def test_bends_and_shared_named_vertices_generate_links(self):
        a, bend, junction, b, c = ([119, 5], [119.001, 5], [119.001, 5.001],
                                   [119.002, 5.001], [119.001, 5.002])
        campus = compile_campus_map([
            walkway('main', a, bend, junction, b), walkway('spur', junction, c),
            point('a', a), point('b', b, 'poi_04, poi_05'),
            point('junction', junction), point('c', c),
        ])
        generated = '__bend__:main:1'
        self.assertEqual(campus.nodes[generated].position, tuple(bend))
        self.assertEqual(campus.links, [('a', generated), (generated, 'junction'),
                                        ('junction', 'b'), ('junction', 'c')])
        self.assertEqual(campus.entrances, {'poi_04': 'b', 'poi_05': 'b'})

    def test_unsnapped_ends_and_disconnected_paths_are_rejected(self):
        a, b, c, d = [119, 5], [119.001, 5], [119.002, 5], [119.003, 5]
        with self.assertRaisesRegex(ValueError, 'snap each line endpoint'):
            compile_campus_map([point('a', a), point('b', b), walkway('main', a, c)])
        with self.assertRaisesRegex(ValueError, 'Disconnected walkway nodes'):
            compile_campus_map([point('a', a), point('b', b), point('c', c), point('d', d),
                                walkway('main', a, b), walkway('spur', c, d)])

    def test_seed_keeps_unconfirmed_vice_chancellor_entrance_unassigned(self):
        campus = load_campus_map()
        self.assertNotIn('poi_02', campus.entrances)
        self.assertEqual(campus.entrances['poi_08'], 'N_ACAD')
        self.assertEqual(campus.entrances['poi_09'], 'N_ACAD')
