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
      home: const OmniStudioShell(),
    );
  }
}

enum BetaSection {
  inicio('inicio', 'Inicio', Icons.home_outlined),
  socialCamera('social-camera', 'Social/cámara', Icons.camera_alt_outlined),
  chat('chat', 'Chat', Icons.chat_bubble_outline),
  mapas('mapas', 'Mapas', Icons.map_outlined),
  sara('sara', 'Sara IA', Icons.auto_awesome_outlined),
  documentos('documentos', 'Documentos', Icons.description_outlined),
  musica('musica', 'Música', Icons.music_note_outlined),
  descargasAjustes('descargas-ajustes', 'Descargas/ajustes', Icons.settings_outlined);

  const BetaSection(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;
}

class OmniStudioShell extends StatefulWidget {
  const OmniStudioShell({super.key});

  @override
  State<OmniStudioShell> createState() => _OmniStudioShellState();
}

class _OmniStudioShellState extends State<OmniStudioShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  BetaSection _section = BetaSection.inicio;

  void _selectSection(BetaSection section) {
    setState(() => _section = section);
    _scaffoldKey.currentState?.closeDrawer();
  }

  Widget _sectionBody() {
    return switch (_section) {
      BetaSection.inicio => _HomePage(onOpenSection: _selectSection),
      BetaSection.socialCamera => const CameraFilterScreen(),
      BetaSection.chat => const _PendingPage(
          section: BetaSection.chat,
          description: 'Conversaciones y grupos de OmniStudio aparecerán aquí.',
        ),
      BetaSection.mapas => const _PendingPage(
          section: BetaSection.mapas,
          description: 'La navegación y las rutas se integrarán en una fase posterior.',
        ),
      BetaSection.sara => const _PendingPage(
          section: BetaSection.sara,
          description: 'El asistente de OmniStudio todavía no está conectado en este prototipo.',
        ),
      BetaSection.documentos => const _PendingPage(
          section: BetaSection.documentos,
          description: 'La creación y sincronización de documentos están pendientes.',
        ),
      BetaSection.musica => const _PendingPage(
          section: BetaSection.musica,
          description: 'El estudio y los proyectos musicales todavía no están disponibles.',
        ),
      BetaSection.descargasAjustes => const _PendingPage(
          section: BetaSection.descargasAjustes,
          description: 'Las descargas y los ajustes de la app se añadirán en próximas fases.',
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        leading: Builder(
          builder: (context) => IconButton(
            key: const ValueKey('open-navigation-menu'),
            tooltip: 'Abrir menú',
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: Text(
          _section.label,
          key: ValueKey('section-title-${_section.id}'),
        ),
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 24, 20, 16),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome, color: Color(0xFFB6A9FF), size: 28),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'OmniStudio Beta',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: [
                    for (final section in BetaSection.values)
                      ListTile(
                        key: ValueKey('drawer-item-${section.id}'),
                        leading: Icon(section.icon),
                        title: Text(section.label),
                        selected: _section == section,
                        onTap: () => _selectSection(section),
                      ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Prototipo Flutter · migración incremental',
                  style: TextStyle(fontSize: 12, color: Colors.white60),
                ),
              ),
            ],
          ),
        ),
      ),
      body: _sectionBody(),
    );
  }
}

class _HomePage extends StatelessWidget {
  const _HomePage({required this.onOpenSection});

  final ValueChanged<BetaSection> onOpenSection;

  @override
  Widget build(BuildContext context) {
    final sections = BetaSection.values.where((item) => item != BetaSection.inicio);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Tu espacio OmniStudio',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Text(
          'Primera fase de navegación Flutter. La cámara de prueba funciona; las demás áreas se habilitarán gradualmente.',
          style: TextStyle(color: Colors.white70, height: 1.45),
        ),
        const SizedBox(height: 20),
        for (final section in sections)
          Card(
            color: const Color(0xFF191724),
            child: ListTile(
              leading: Icon(section.icon, color: const Color(0xFFB6A9FF)),
              title: Text(section.label),
              subtitle: Text(section == BetaSection.socialCamera
                  ? 'Prueba de cámara disponible'
                  : 'Siguiente fase · aún no conectado'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onOpenSection(section),
            ),
          ),
      ],
    );
  }
}

class _PendingPage extends StatelessWidget {
  const _PendingPage({required this.section, required this.description});

  final BetaSection section;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(section.icon, size: 54, color: const Color(0xFFB6A9FF)),
            const SizedBox(height: 18),
            Text(section.label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            const Chip(label: Text('Siguiente fase · aún no conectado')),
            const SizedBox(height: 12),
            Text(description,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, height: 1.5)),
          ],
        ),
      ),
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
    return SafeArea(
      child: Column(
        children: [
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
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text('Filtro manual: $_filterLabel'),
                        ),
                      ),
                    if (cameraReady)
                      Center(
                        child: Text(_filterEmoji, style: const TextStyle(fontSize: 90)),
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
            padding: const EdgeInsets.only(bottom: 18),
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
