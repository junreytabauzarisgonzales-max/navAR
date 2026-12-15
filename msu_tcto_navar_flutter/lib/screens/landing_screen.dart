import 'package:flutter/material.dart';
import '../services/local_ar_test_api.dart';
import '../widgets/brand_header.dart';
import 'destination_grid_screen.dart';

class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF44002D),
        body: Stack(fit: StackFit.expand, children: [
          Image.asset('assets/gallery/landing-campus.png',
              fit: BoxFit.cover,
              errorBuilder: (_, error, stack) => const SizedBox()),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xD9A00065),
                  Color(0x886D004B),
                  Color(0xF0330024)
                ],
                stops: [0, .48, 1],
              ),
            ),
          ),
          SafeArea(child: LayoutBuilder(builder: (context, bounds) {
            final wide = bounds.maxWidth >= 800;
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: bounds.maxHeight),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                      horizontal: wide ? 64 : 28, vertical: 28),
                  child: IntrinsicHeight(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        const BrandHeader(light: true),
                        const SizedBox(height: 70),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                              color: Colors.white12,
                              borderRadius: BorderRadius.circular(30),
                              border: Border.all(color: Colors.white30)),
                          child: const Text('WELCOME TO MSU–TCTO',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 2)),
                        ),
                        const SizedBox(height: 24),
                        Text('Explore your\ncampus with\nconfidence.',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: wide ? 72 : 46,
                                height: 1.04,
                                letterSpacing: -1.8,
                                fontWeight: FontWeight.w800)),
                        const SizedBox(height: 22),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: const Text(
                              'From your first visit to your next class, find buildings, discover offices, and follow a clear path across campus.',
                              style: TextStyle(
                                  color: Color(0xFFEEDBE7),
                                  fontSize: 16,
                                  height: 1.65)),
                        ),
                        const SizedBox(height: 30),
                        Wrap(spacing: 18, runSpacing: 12, children: [
                          for (final item in [
                            (Icons.photo_library_outlined, 'Discover'),
                            (Icons.map_outlined, 'Find your route'),
                            (Icons.explore_outlined, 'Navigate')
                          ])
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(item.$1,
                                  size: 18, color: const Color(0xFFFFD29A)),
                              const SizedBox(width: 7),
                              Text(item.$2,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 12))
                            ]),
                        ]),
                        const SizedBox(height: 40),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                         builder: (_) => DestinationGridScreen(
                                             apiService: LocalArTestApi.fromBuild()))),
                                style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: const Color(0xFF8D005D),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 24, vertical: 19)),
                                child: const Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('Get started',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 16)),
                                      Icon(Icons.arrow_forward)
                                    ]),
                              )),
                        ),
                        TextButton.icon(
                          onPressed: () => showModalBottomSheet<void>(
                            context: context,
                            showDragHandle: true,
                            builder: (context) => const SafeArea(
                              child: SingleChildScrollView(
                                padding: EdgeInsets.fromLTRB(16, 0, 16, 20),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ListTile(title: Text('How to use NavAR')),
                                    ListTile(
                                      leading: Icon(Icons.location_on_outlined),
                                      title: Text('Choose a destination'),
                                      subtitle: Text(
                                          'Open its details and tap Start Navigation.'),
                                    ),
                                    ListTile(
                                      leading: Icon(Icons.view_in_ar),
                                      title: Text('Point your phone along the walkway'),
                                      subtitle: Text(
                                          'Hold it upright and move slowly while AR finds the ground. Follow the red chevrons.'),
                                    ),
                                    ListTile(
                                      leading: Icon(Icons.map_outlined),
                                      title: Text('Check the map or destination details'),
                                      subtitle: Text(
                                          'Tap Map to see the route or Information for the floor and office notes.'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.help_outline, color: Colors.white),
                          label: const Text('How to use AR',
                              style: TextStyle(color: Colors.white)),
                        ),
                        const SizedBox(height: 26),
                        const Text(
                            'MINDANAO STATE UNIVERSITY\nTAWI-TAWI COLLEGE OF TECHNOLOGY AND OCEANOGRAPHY',
                            style: TextStyle(
                                color: Colors.white70,
                                fontSize: 8,
                                height: 1.7,
                                letterSpacing: 1)),
                        const SizedBox(height: 16),
                        const Text('Campus photo · MSU-TCTO official website',
                            style:
                                TextStyle(color: Colors.white54, fontSize: 9)),
                      ])),
                ),
              ),
            );
          })),
        ]),
      );
}
