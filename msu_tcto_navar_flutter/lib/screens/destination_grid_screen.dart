import 'dart:async';
import 'package:flutter/material.dart';
import '../models/poi_model.dart';
import '../core/config/app_config.dart';
import '../services/api_service.dart';
import '../services/destination_catalog.dart';
import '../services/route_start_location.dart';
import 'ar_nav_screen.dart';

class DestinationGridScreen extends StatefulWidget {
  const DestinationGridScreen({super.key, this.apiService});
  final ApiService? apiService;
  @override
  State<DestinationGridScreen> createState() => _DestinationGridScreenState();
}

class _DestinationGridScreenState extends State<DestinationGridScreen> {
  late final _api = widget.apiService ?? ApiService();
  final _search = TextEditingController();
  Timer? _debounce;
  List<Poi> _pois = [];
  String _category = 'All';
  String? _error;
  bool _loading = true;
  String? _openingStatus;
  bool get _opening => _openingStatus != null;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items =
          await _api.getPois(category: _category, search: _search.text);
      if (mounted && request == _request) {
        setState(() {
          _pois = items;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && request == _request) {
        setState(() {
          _error = e is ApiException
              ? e.toString()
              : 'Cannot load destinations. Please try again.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _select(Poi poi) async {
    if (_opening) return;
    setState(() => _openingStatus = 'Getting your location…');
    try {
      final position = await getRouteStartLocation();
      if (!mounted) return;
      setState(() => _openingStatus = 'Finding your route…');
      final route = await _api.getRoute(
          startLat: position.latitude,
          startLng: position.longitude,
          destinationId: poi.id);
      if (!mounted) return;
      if (route.waypoints.isEmpty) {
        throw StateError('No walkway route available.');
      }
      await Navigator.push(
          context,
          MaterialPageRoute<void>(
              builder: (_) => ArNavScreen(
                  poi: poi, route: route, initialPosition: position)));
    } catch (e) {
      if (mounted) {
        final message = switch (e) {
          StateError(:final message) => message.toString(),
          TimeoutException(:final message) => message ?? 'Please try again.',
          ApiException() => e.toString(),
          _ => 'Unable to start navigation. Check location settings and try again.',
        };
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _openingStatus = null);
    }
  }

  Future<void> _openEntry(DestinationEntry entry) async {
    if (!entry.isBuilding) {
      await _select(entry.poi);
      return;
    }
    final poi = await showModalBottomSheet<Poi>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
            child: SizedBox(
                height: MediaQuery.sizeOf(sheet).height * .65,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(entry.title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 22))),
                      const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 16),
                          child: Text('Choose an office or destination')),
                      Expanded(
                          child: ListView(children: [
                        for (final office in entry.offices!)
                          ListTile(
                              leading: const Icon(Icons.meeting_room_outlined),
                              title: Text(office.name),
                              subtitle: Text(office.floor),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.pop(sheet, office)),
                      ])),
                    ]))));
    if (mounted && poi != null) await _select(poi);
  }

  Widget _thumbnail(Poi poi) {
    Widget local() => Image.asset('assets/buildings/${poi.id}.jpg',
        fit: BoxFit.cover,
        errorBuilder: (_, error, stack) => const Center(
            child:
                Icon(Icons.location_city, color: Color(0xFFFFB300), size: 48)));
    final url = poi.imageUrl;
    if (url != null && url.startsWith('/static/')) {
      final uri = Uri.parse(AppConfig.apiBaseUrl).resolve(url);
      return Image.network(uri.toString(),
          fit: BoxFit.cover, errorBuilder: (_, error, stack) => local());
    }
    return local();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = destinationEntries(_pois, _category);
    return Scaffold(
      backgroundColor: const Color(0xFF44002D),
      appBar: AppBar(title: const Text('Choose your destination'), actions: [
        IconButton(
            tooltip: 'Refresh destinations',
            onPressed: _loading || _opening ? null : _load,
            icon: const Icon(Icons.refresh))
      ]),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
                controller: _search,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search campus landmarks',
                    filled: true,
                    fillColor: Colors.white12),
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 250), _load);
                })),
        SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              for (final category in [
                'All',
                'Offices',
                'Buildings',
                'Facilities',
                'Departments'
              ])
                Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                        label: Text(category),
                        selected: _category == category,
                        selectedColor: const Color(0xFFFFB300),
                        onSelected: (_) {
                          _debounce?.cancel();
                          setState(() => _category = category);
                          _load();
                        })),
            ])),
        if (!_loading && _error == null)
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                  '${entries.length} destination${entries.length == 1 ? "" : "s"}',
                  style: const TextStyle(color: Colors.white70))),
        if (_opening) ...[
          Text(_openingStatus!, style: const TextStyle(color: Colors.white)),
          LinearProgressIndicator(
              color: const Color(0xFFFFB300), semanticsLabel: _openingStatus),
        ],
        Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                        Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(_error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white))),
                        TextButton(onPressed: _load, child: const Text('Retry'))
                      ]))
                    : _pois.isEmpty
                        ? const Center(
                            child: Text('No matching landmarks',
                                style: TextStyle(color: Colors.white)))
                        : GridView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: entries.length,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    childAspectRatio: .82,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12),
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              final poi = entry.poi;
                              return Card(
                                  color: const Color(0xFF720044),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                      onTap: _opening
                                          ? null
                                          : () => _openEntry(entry),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Expanded(child: _thumbnail(poi)),
                                            Padding(
                                                padding:
                                                    const EdgeInsets.all(10),
                                                child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(entry.title,
                                                          maxLines: 2,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: const TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold)),
                                                      Text(entry.subtitle,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: const TextStyle(
                                                              color: Color(
                                                                  0xFFFFB300))),
                                                    ])),
                                          ])));
                            })),
      ]),
    );
  }
}
