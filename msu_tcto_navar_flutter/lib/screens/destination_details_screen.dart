import 'package:flutter/material.dart';

import '../models/poi_model.dart';
import '../services/api_service.dart';
import '../widgets/poi_image.dart';
import 'ar_nav_screen.dart';

class DestinationDetailsScreen extends StatelessWidget {
  const DestinationDetailsScreen({super.key, required this.poi, required this.api,
      this.informationOnly = false});

  final Poi poi;
  final ApiService api;
  final bool informationOnly;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Destination details')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(height: 210, child: PoiImage(poi: poi))),
        const SizedBox(height: 18),
        Text(poi.name, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        ListTile(contentPadding: EdgeInsets.zero, title: const Text('Building'), subtitle: Text(poi.building)),
        if (poi.floor.trim().isNotEmpty)
          ListTile(contentPadding: EdgeInsets.zero, title: const Text('Floor'), subtitle: Text(poi.floor)),
        if (poi.indoorDirections.trim().isNotEmpty)
          ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Inside the building'),
              subtitle: Text(poi.indoorDirections)),
        if (poi.description.isNotEmpty) Text(poi.description),
        const SizedBox(height: 12),
        const Text('Walking directions end at the outdoor entrance.'),
      ]),
      bottomNavigationBar: informationOnly ? null : SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: FilledButton.icon(
             onPressed: () => Navigator.of(context).push<void>(
                 MaterialPageRoute(builder: (_) => ArNavScreen(poi: poi, api: api))),
            icon: const Icon(Icons.navigation_outlined),
             label: const Text('Start Navigation')),
        ),
      ),
    );
  }
}
