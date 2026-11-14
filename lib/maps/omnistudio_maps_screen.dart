import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:http/http.dart' as http;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mbx;

class OmniStudioMapsScreen extends StatefulWidget {
  const OmniStudioMapsScreen({super.key, this.client});

  final http.Client? client;

  @override
  State<OmniStudioMapsScreen> createState() => _OmniStudioMapsScreenState();
}

class _OmniStudioMapsScreenState extends State<OmniStudioMapsScreen> {
  static const _accessToken = String.fromEnvironment('MAPBOX_ACCESS_TOKEN');
  static const _initialLatitude = 9.9347;
  static const _initialLongitude = -84.0875;

  late final http.Client _client = widget.client ?? http.Client();
  final _searchController = TextEditingController();
  mbx.MapboxMap? _map;
  mbx.PolylineAnnotationManager? _routeManager;
  mbx.CircleAnnotationManager? _pointManager;
  geo.Position? _current;
  double? _destinationLat;
  double? _destinationLon;
  String? _destinationName;
  String? _distanceLabel;
  String? _durationLabel;
  String? _error;
  List<String> _steps = const [];
  bool _locating = false;
  bool _searching = false;
  bool _routing = false;

  bool get _hasToken => _accessToken.startsWith('pk.');

  @override
  void initState() {
    super.initState();
    // Opening the Maps screen is an explicit location-use context: request
    // permission immediately instead of requiring the user to discover the icon.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _locateMe();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    if (widget.client == null) _client.close();
    super.dispose();
  }

  Future<void> _onMapCreated(mbx.MapboxMap map) async {
    _map = map;
    _routeManager = await map.annotations.createPolylineAnnotationManager();
    _pointManager = await map.annotations.createCircleAnnotationManager();
    await _refreshPoints();
  }

  Future<void> _refreshPoints() async {
    final manager = _pointManager;
    if (manager == null) return;
    await manager.deleteAll();
    final current = _current;
    if (current != null) {
      await manager.create(mbx.CircleAnnotationOptions(
        geometry: mbx.Point(coordinates: mbx.Position(current.longitude, current.latitude)),
        circleRadius: 8,
        circleColor: Colors.blueAccent.value,
        circleStrokeColor: Colors.white.value,
        circleStrokeWidth: 2,
      ));
    }
    final lat = _destinationLat;
    final lon = _destinationLon;
    if (lat != null && lon != null) {
      await manager.create(mbx.CircleAnnotationOptions(
        geometry: mbx.Point(coordinates: mbx.Position(lon, lat)),
        circleRadius: 9,
        circleColor: Colors.redAccent.value,
        circleStrokeColor: Colors.white.value,
        circleStrokeWidth: 2,
      ));
    }
  }

  Future<void> _moveCamera(double latitude, double longitude, {double zoom = 14}) async {
    await _map?.setCamera(mbx.CameraOptions(
      center: mbx.Point(coordinates: mbx.Position(longitude, latitude)),
      zoom: zoom,
    ));
  }

  Future<void> _locateMe() async {
    if (_locating) return;
    setState(() { _locating = true; _error = null; });
    try {
      // Ask for runtime permission first. A disabled GPS service must not
      // prevent Android from showing the permission prompt.
      var permission = await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied) {
        permission = await geo.Geolocator.requestPermission();
      }
      if (permission == geo.LocationPermission.denied ||
          permission == geo.LocationPermission.deniedForever) {
        throw StateError('El permiso de ubicación está denegado. Actívalo en Ajustes > Aplicaciones > OmniStudio > Permisos > Ubicación.');
      }
      if (!await geo.Geolocator.isLocationServiceEnabled()) {
        throw StateError('Permiso concedido. Ahora activa la ubicación (GPS) del teléfono.');
      }
      final position = await geo.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      setState(() => _current = position);
      await _refreshPoints();
      await _moveCamera(position.latitude, position.longitude);
      if (_destinationLat != null) await _loadRoute();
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
    if (!_hasToken) {
      setState(() => _error = 'Falta configurar MAPBOX_ACCESS_TOKEN en la compilación Staging.');
      return;
    }
    setState(() { _searching = true; _error = null; });
    try {
      final uri = Uri.https(
        'api.mapbox.com',
        '/geocoding/v5/mapbox.places/${Uri.encodeComponent(query)}.json',
        {'access_token': _accessToken, 'limit': '1', 'language': 'es', 'country': 'cr'},
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw StateError('Mapbox no pudo buscar el destino (${response.statusCode}).');
      }
      final payload = jsonDecode(response.body);
      final features = payload is Map ? payload['features'] : null;
      if (features is! List || features.isEmpty || features.first is! Map) {
        throw StateError('No encontramos ese destino. Prueba con otra dirección.');
      }
      final feature = features.first as Map;
      final center = feature['center'];
      if (center is! List || center.length < 2) {
        throw StateError('Mapbox devolvió coordenadas no válidas.');
      }
      final lon = (center[0] as num).toDouble();
      final lat = (center[1] as num).toDouble();
      if (!mounted) return;
      setState(() {
        _destinationLat = lat;
        _destinationLon = lon;
        _destinationName = feature['place_name']?.toString() ?? query;
        _distanceLabel = null;
        _durationLabel = null;
        _steps = const [];
      });
      await _refreshPoints();
      if (_current == null) {
        await _locateMe();
      } else {
        await _moveCamera(lat, lon);
        await _loadRoute();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _loadRoute() async {
    final start = _current;
    final lat = _destinationLat;
    final lon = _destinationLon;
    if (start == null || lat == null || lon == null || _routing || !_hasToken) return;
    setState(() { _routing = true; _error = null; });
    try {
      final coordinates = '${start.longitude},${start.latitude};$lon,$lat';
      final uri = Uri.https(
        'api.mapbox.com',
        '/directions/v5/mapbox/driving-traffic/$coordinates',
        {
          'access_token': _accessToken,
          'geometries': 'geojson',
          'overview': 'full',
          'steps': 'true',
          'language': 'es',
          'voice_instructions': 'true',
          'banner_instructions': 'true',
          'alternatives': 'true',
        },
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) {
        throw StateError('Mapbox no pudo calcular la ruta (${response.statusCode}).');
      }
      final payload = jsonDecode(response.body);
      final routes = payload is Map ? payload['routes'] : null;
      if (routes is! List || routes.isEmpty || routes.first is! Map) {
        throw StateError('No hay una ruta disponible para ese destino.');
      }
      final route = routes.first as Map;
      final geometry = route['geometry'];
      final rawCoordinates = geometry is Map ? geometry['coordinates'] : null;
      if (rawCoordinates is! List || rawCoordinates.isEmpty) {
        throw StateError('Mapbox no devolvió el trazado de la ruta.');
      }
      final positions = rawCoordinates.whereType<List>()
          .where((point) => point.length >= 2)
          .map((point) => mbx.Position(
                (point[0] as num).toDouble(),
                (point[1] as num).toDouble(),
              )).toList(growable: false);
      final legs = route['legs'];
      final firstLeg = legs is List && legs.isNotEmpty && legs.first is Map
          ? legs.first as Map : null;
      final rawSteps = firstLeg?['steps'];
      final instructions = <String>[];
      if (rawSteps is List) {
        for (final item in rawSteps) {
          if (item is! Map) continue;
          final maneuver = item['maneuver'];
          final instruction = maneuver is Map ? maneuver['instruction'] : null;
          if (instruction is String && instruction.isNotEmpty) instructions.add(instruction);
        }
      }
      final manager = _routeManager;
      if (manager != null) {
        await manager.deleteAll();
        await manager.create(mbx.PolylineAnnotationOptions(
          geometry: mbx.LineString(coordinates: positions),
          lineColor: const Color(0xFF6D5DFB).value,
          lineWidth: 6,
        ));
      }
      if (!mounted) return;
      final meters = (route['distance'] as num?)?.toDouble();
      final seconds = (route['duration'] as num?)?.toDouble();
      setState(() {
        _distanceLabel = meters == null ? null : meters >= 1000
            ? '${(meters / 1000).toStringAsFixed(1)} km' : '${meters.round()} m';
        _durationLabel = seconds == null ? null : _formatDuration(seconds);
        _steps = instructions;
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
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours h aprox.' : '$hours h $rest min aprox.';
  }

  void _clearDestination() {
    setState(() {
      _destinationLat = null;
      _destinationLon = null;
      _destinationName = null;
      _distanceLabel = null;
      _durationLabel = null;
      _steps = const [];
      _error = null;
    });
    _routeManager?.deleteAll();
    _refreshPoints();
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasToken) {
      return Scaffold(
        appBar: AppBar(title: const Text('Mapbox Navigation')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.map_outlined, size: 56),
              SizedBox(height: 16),
              Text('Mapbox está preparado, pero falta el token público de Staging.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 17)),
              SizedBox(height: 8),
              Text('Puedes comprobar el permiso GPS aunque el mapa requiera configurar MAPBOX_ACCESS_TOKEN.',
                textAlign: TextAlign.center),
              SizedBox(height: 16),
              // Keep the location-permission action available even when the
              // Mapbox token is missing, rather than hiding the GPS feature.
              ElevatedButton.icon(
                onPressed: _locating ? null : _locateMe,
                icon: _locating
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.my_location),
                label: const Text('Permitir acceso a mi ubicación'),
              ),
              if (_error != null) ...[
                SizedBox(height: 12),
                Text(_error!, textAlign: TextAlign.center),
              ],
              if (_current != null) ...[
                SizedBox(height: 12),
                Text('Ubicación detectada correctamente.', textAlign: TextAlign.center),
              ],
            ]),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mapbox · Mapas y rutas'),
        actions: [
          IconButton(
            tooltip: 'Mi ubicación',
            onPressed: _locating ? null : _locateMe,
            icon: _locating
                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.my_location),
          ),
        ],
      ),
      body: Stack(children: [
        mbx.MapWidget(
          key: const ValueKey('mapbox-map'),
          styleUri: mbx.MapboxStyles.MAPBOX_STREETS,
          cameraOptions: mbx.CameraOptions(
            center: mbx.Point(coordinates: mbx.Position(_initialLongitude, _initialLatitude)),
            zoom: 7.5,
          ),
          onMapCreated: _onMapCreated,
        ),
        Positioned(
          top: 12, left: 12, right: 12,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(children: [
                Expanded(child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _searchDestination(),
                  decoration: const InputDecoration(
                    hintText: '¿A dónde quieres ir?',
                    prefixIcon: Icon(Icons.search),
                    border: InputBorder.none,
                  ),
                )),
                IconButton(
                  tooltip: 'Buscar destino',
                  onPressed: _searching || _routing ? null : _searchDestination,
                  icon: _searching
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.arrow_forward),
                ),
              ]),
            ),
          ),
        ),
        if (_error != null)
          Positioned(
            top: 76, left: 12, right: 12,
            child: Material(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
              ),
            ),
          ),
        if (_destinationName != null)
          Positioned(
            left: 12, right: 12, bottom: 12,
            child: Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(16),
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Icon(Icons.place, color: Colors.redAccent),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_destinationName!, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600))),
                      IconButton(onPressed: _clearDestination, tooltip: 'Quitar destino', icon: const Icon(Icons.close)),
                    ]),
                    if (_distanceLabel != null && _durationLabel != null)
                      Text('$_distanceLabel · $_durationLabel · estimación de tráfico',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (_routing) const LinearProgressIndicator(),
                    if (_steps.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Text('Indicaciones de la ruta', style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      for (final step in _steps.take(3))
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('• $step', maxLines: 2, overflow: TextOverflow.ellipsis),
                        ),
                      if (_steps.length > 3)
                        Text('Y ${_steps.length - 3} indicaciones más…',
                          style: const TextStyle(color: Colors.white60, fontSize: 12)),
                    ],
                    const SizedBox(height: 6),
                    const Text('Vista previa de ruta. La guía giro a giro en vivo y por voz requiere integrar el Navigation SDK nativo.',
                      style: TextStyle(color: Colors.white60, fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
