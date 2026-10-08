import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

void main() {
  runApp(const OmniStudioPrototypeApp());
}

class OmniStudioPrototypeApp extends StatelessWidget {
  const OmniStudioPrototypeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OmniStudio Prototype',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5B4BDB),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0D0C14),
        useMaterial3: true,
      ),
      home: const CameraFilterScreen(),
    );
  }
}

enum PrototypeFilter { ears, glasses, crown }

class CameraFilterScreen extends StatefulWidget {
  const CameraFilterScreen({super.key});

  @override
  State<CameraFilterScreen> createState() => _CameraFilterScreenState();
}

class _CameraFilterScreenState extends State<CameraFilterScreen> {
  CameraController? _controller;
  PrototypeFilter _filter = PrototypeFilter.glasses;
  String? _cameraError;
  bool _starting = true;

  @override
  void initState() {
    super.initState();
    _startCamera();
  }

  Future<void> _startCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('no_camera', 'No hay cámaras disponibles.');
      }
      final camera = cameras.firstWhere(
        (item) => item.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _starting = false;
      });
    } on CameraException catch (error) {
      if (!mounted) return;
      setState(() {
        _cameraError = error.description ?? 'No se pudo iniciar la cámara.';
        _starting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cameraError = 'La cámara no está disponible en este dispositivo.';
        _starting = false;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _takePhoto() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.takePicture();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto de prueba capturada')),
      );
    } on CameraException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo capturar la foto')),
      );
    }
  }

  String get _filterLabel => switch (_filter) {
        PrototypeFilter.ears => 'Orejas',
        PrototypeFilter.glasses => 'Gafas',
        PrototypeFilter.crown => 'Corona',
      };

  String get _filterEmoji => switch (_filter) {
        PrototypeFilter.ears => '🐰',
        PrototypeFilter.glasses => '🕶️',
        PrototypeFilter.crown => '👑',
      };

  @override
  Widget build(BuildContext context) {
    final cameraReady = _controller?.value.isInitialized ?? false;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Row(
                children: [
                  const Icon(Icons.auto_awesome, color: Color(0xFFB6A9FF)),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'OmniStudio',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF28243B),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text('PRUEBA', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.center,
                    children: [
                      if (cameraReady)
                        CameraPreview(_controller!)
                      else
                        ColoredBox(
                          color: const Color(0xFF191724),
                          child: Center(
                            child: _starting
                                ? const CircularProgressIndicator()
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.camera_alt_outlined, size: 46),
                                      const SizedBox(height: 12),
                                      Text(_cameraError ?? 'Vista previa no disponible'),
                                    ],
                                  ),
                          ),
                        ),
                      if (cameraReady)
                        Positioned(
                          top: 20,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text('Filtro manual: $_filterLabel'),
                          ),
                        ),
                      if (cameraReady)
                        Center(
                          child: Text(
                            _filterEmoji,
                            style: const TextStyle(fontSize: 90),
                          ),
                        ),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 16,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.65),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: const Text(
                            'Demostración visual. Los accesorios son superposiciones '
                            'manuales, no siguen el rostro.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _FilterChoice(
                    label: 'Orejas',
                    emoji: '🐰',
                    selected: _filter == PrototypeFilter.ears,
                    onTap: () => setState(() => _filter = PrototypeFilter.ears),
                  ),
                  _FilterChoice(
                    label: 'Gafas',
                    emoji: '🕶️',
                    selected: _filter == PrototypeFilter.glasses,
                    onTap: () => setState(() => _filter = PrototypeFilter.glasses),
                  ),
                  _FilterChoice(
                    label: 'Corona',
                    emoji: '👑',
                    selected: _filter == PrototypeFilter.crown,
                    onTap: () => setState(() => _filter = PrototypeFilter.crown),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: IconButton.filled(
                key: const ValueKey('capture-photo'),
                onPressed: cameraReady ? _takePhoto : null,
                iconSize: 32,
                padding: const EdgeInsets.all(18),
                icon: const Icon(Icons.camera_alt),
                tooltip: 'Capturar foto de prueba',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChoice extends StatelessWidget {
  const _FilterChoice({
    required this.label,
    required this.emoji,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String emoji;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text('$emoji  $label'),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: const Color(0xFF5B4BDB),
      backgroundColor: const Color(0xFF242132),
    );
  }
}
