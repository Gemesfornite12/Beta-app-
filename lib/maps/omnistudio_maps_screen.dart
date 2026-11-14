import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

class OmniStudioMapsScreen extends StatefulWidget {
  const OmniStudioMapsScreen({super.key, this.client});
  final http.Client? client;
  @override
  State<OmniStudioMapsScreen> createState() => _OmniStudioMapsScreenState();
}

class _OmniStudioMapsScreenState extends State<OmniStudioMapsScreen> {
  late final http.Client _client = widget.client ?? http.Client();
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  LatLng? _current, _destination;
  List<LatLng> _route = const [];
  String? _destinationName, _distanceLabel, _durationLabel, _error;
  bool _locating = false, _searching = false, _routing = false, _routeReady = false;
  static const LatLng _costaRicaCenter = LatLng(9.9347, -84.0875);

  @override
  void dispose() {
    _searchController.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<void> _locateMe() async {
    if (_locating) return;
    setState(() { _locating = true; _error = null; });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('Activa el servicio de ubicaciÃ³n del telÃ©fono.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw StateError('No se concediÃ³ permiso para acceder a tu ubicaciÃ³n.');
      }
      if (permission == LocationPermission.deniedForever) {
        throw StateError('El permiso de ubicaciÃ³n estÃ¡ bloqueado. ActÃ­valo en Ajustes.');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      if (!mounted) return;
      final point = LatLng(position.latitude, position.longitude);
      setState(() => _current = point);
      _mapController.move(point, 15);
      if (_destination != null) await _loadRoute();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _searchDestination() async {
    final query = _searchController.text.trim();
    if (query.length < 3) {
      setState(() => _error = 'Escribe un destino con al menos 3 caracteres.');
      return;
    }
    setState(() { _searching = true; _error = null; _routeReady = false; });
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': query, 'format': 'jsonv2', 'limit': '1', 'addressdetails': '1',
      });
      final response = await _client.get(uri, headers: {
        'Accept': 'application/json',
        'User-Agent': 'OmniStudio-Flutter/0.1 navigation',
      }).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw StateError('No se pudo buscar el destino (${response.statusCode}).');
      }
      final results = jsonDecode(response.body);
      if (results is! List || results.isEmpty || results.first is! Map) {
        throw StateError('No encontramos ese destino. Prueba con otra direcciÃ³n.');
      }
      final first = results.first as Map;
      final lat = double.tryParse('${first['lat']}');
      final lon = double.tryParse('${first['lon']}');
      if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
        throw StateError('El servicio devolviÃ³ coordenadas no vÃ¡lidas.');
      }
      final destination = LatLng(lat, lon);
      if (!mounted) return;
      setState(() {
        _destination = destination;
        _destinationName = first['display_name']?.toString() ?? query;
        _route = const [];
        _distanceLabel = null;
        _durationLabel = null;
      });
      if (_current == null) {
        await _locateMe();
      } else {
        await _loadRoute();
      }
      if (mounted && _current != null) {
        _mapController.fitCamera(CameraFit.coordinates(
          coordinates: [_current!, destination], padding: const EdgeInsets.all(56), maxZoom: 15,
        ));
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _loadRoute() async {
    final start = _current, end = _destination;
    if (start == null || end == null || _routing) return;
    setState(() { _routing = true; _error = null; _routeReady = false; });
    try {
      final uri = Uri.https('router.project-osrm.org',
        '/route/v1/driving/${start.longitude},${start.latitude};${end.longitude},${end.latitude}',
        {'overview': 'full', 'geometries': 'geojson', 'steps': 'false'});
      final response = await _client.get(uri, headers: {
        'Accept': 'application/json', 'User-Agent': 'OmniStudio-Flutter/0.1 navigation',
      }).timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) {
        throw StateError('No se pudo calcular la ruta (${response.statusCode}).');
      }
      final payload = jsonDecode(response.body);
      if (payload is! Map || payload['code'] != 'Ok' || payload['routes'] is! List ||
          (payload['routes'] as List).isEmpty) {
        throw StateError('No hay una ruta disponible para este destino.');
      }
      final route = (payload['routes'] as List).first as Map;
      final coordinates = (route['geometry'] as Map?)?['coordinates'];
      if (coordinates is! List || coordinates.isEmpty) {
        throw StateError('El servicio no devolviÃ³ el trazado de la ruta.');
      }
      final points = coordinates.whereType<List>().where((point) => point.length >= 2)
        .map((point) => LatLng((point[1] as num).toDouble(), (point[0] as num).toDouble()))
        .toList(growable: false);
      if (!mounted) return;
      final meters = (route['distance'] as num?)?.toDouble();
      final seconds = (route['duration'] as num?)?.toDouble();
      setState(() {
        _route = points;
        _distanceLabel = meters == null ? null : meters >= 1000
          ? '${(meters / 1000).toStringAsFixed(1)} km' : '${meters.round()} m';
        _durationLabel = seconds == null ? null : _formatDuration(seconds);
        _routeReady = true;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _routing = false);
    }
  }

  String _formatDuration(double seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 60) return '$minutes min aprox.';
    final hours = minutes ~/ 60, rest = minutes % 60;
    return rest == 0 ? '$hours h aprox.' : '$hours h $rest min aprox.';
  }

  Future<void> _openExternalNavigation() async {
    final end = _destination;
    if (end == null) return;
    final start = _current;
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      if (start != null) 'api': '1',
      if (start != null) 'origin': '${start.latitude},${start.longitude}',
      'destination': '${end.latitude},${end.longitude}',
      'travelmode': 'driving',
    });
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) setState(() => _error = 'No se pudo abrir Google Maps.');
  }

  void _clearDestination() => setState(() {
    _destination = null; _destinationName = null; _route = const [];
    _distanceLabel = null; _durationLabel = null; _routeReady = false; _error = null;
  });

  @override
  Widget build(BuildContext context) {
    final center = _current ?? _destination ?? _costaRicaCenter;
    return Scaffold(
      appBar: AppBar(title: const Text('Mapas y rutas'), actions: [
        IconButton(tooltip: 'Mi ubicaciÃ³n', onPressed: _locating ? null : _locateMe,
          icon: _locating ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.my_location)),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 8), child: Row(children: [
          Expanded(child: TextField(controller: _searchController, textInputAction: TextInputAction.search,
            onSubmitted: (_) => _searchDestination(),
            decoration: const InputDecoration(hintText: 'Â¿A dÃ³nde quieres ir?', prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(), isDense: true))),
          const SizedBox(width: 8),
          IconButton.filled(tooltip: 'Buscar destino', onPressed: _searching || _routing ? null : _searchDestination,
            icon: _searching ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.arrow_forward)),
        ])),
        if (_error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        Expanded(child: FlutterMap(mapController: _mapController,
          options: MapOptions(initialCenter: center, initialZoom: 7.5),
          children: [
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.omnistudio.omnistudioFlutterPrototype', maxZoom: 19),
            if (_route.isNotEmpty) PolylineLayer(polylines: [
              Polyline(points: _route, strokeWidth: 5, color: Theme.of(context).colorScheme.primary),
            ]),
            MarkerLayer(markers: [
              if (_current != null) Marker(point: _current!, width: 44, height: 44,
                child: const Icon(Icons.my_location, color: Colors.blueAccent, size: 34)),
              if (_destination != null) Marker(point: _destination!, width: 44, height: 44,
                child: const Icon(Icons.location_pin, color: Colors.redAccent, size: 42)),
            ]),
            RichAttributionWidget(attributions: [
              TextSourceAttribution('Â© OpenStreetMap contributors',
                onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright'))),
            ]),
          ])),
        if (_destinationName != null) Material(color: Theme.of(context).colorScheme.surface,
          child: Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.place, color: Colors.redAccent), const SizedBox(width: 8),
                Expanded(child: Text(_destinationName!, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
                IconButton(onPressed: _clearDestination, tooltip: 'Quitar destino', icon: const Icon(Icons.close)),
              ]),
              if (_routeReady && _distanceLabel != null && _durationLabel != null)
                Padding(padding: const EdgeInsets.only(left: 32, bottom: 8),
                  child: Text('$_distanceLabel Â· $_durationLabel Â· ruta estimada',
                    style: const TextStyle(color: Colors.white70))),
              if (_routing) const LinearProgressIndicator(),
              FilledButton.icon(onPressed: _routeReady ? _openExternalNavigation : null,
                icon: const Icon(Icons.navigation), label: const Text('Iniciar navegaciÃ³n en Google Maps')),
            ]))),
      ]),
    );
  }
}
