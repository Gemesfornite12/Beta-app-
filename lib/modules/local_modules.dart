import 'dart:io';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _moduleAccent = Color(0xFFB6A9FF);
Future<Directory> _moduleDir(String name) async {
  final root = await getApplicationDocumentsDirectory();
  final dir = Directory('${root.path}/omnistudio/$name');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}
String _safeName(String value) {
  final name = value.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_').trim();
  return name.isEmpty ? 'archivo' : name;
}

Future<File> _uniqueFile(Directory directory, String requestedName) async {
  final safeName = _safeName(requestedName);
  final dot = safeName.lastIndexOf('.');
  final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
  final extension = dot > 0 ? safeName.substring(dot) : '';
  var candidate = File('${directory.path}/$safeName');
  var suffix = 1;
  while (await candidate.exists()) {
    candidate = File('${directory.path}/$stem (${suffix++})$extension');
  }
  return candidate;
}

class LocalDocumentsScreen extends StatefulWidget {
  const LocalDocumentsScreen({super.key});
  @override State<LocalDocumentsScreen> createState() => _LocalDocumentsScreenState();
}
class _LocalDocumentsScreenState extends State<LocalDocumentsScreen> {
  List<File> _files = [];
  bool _loading = true;
  final TextEditingController _search = TextEditingController();
  @override void initState() { super.initState(); _refresh(); }
  @override void dispose() { _search.dispose(); super.dispose(); }
  Future<void> _refresh() async {
    try {
      final dir = await _moduleDir('documents');
      final files = dir.listSync().whereType<File>().toList()
        ..sort((a,b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (mounted) setState(() { _files = files; _loading = false; });
    } catch (_) { if (mounted) setState(() => _loading = false); }
  }
  Future<void> _importFiles() async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
      type: FileType.any,
    );
    if (result == null) return;
    try {
      final dir = await _moduleDir('documents');
      var skipped = false;
      for (final item in result.files) {
        final bytes = item.bytes;
        if (bytes == null || bytes.isEmpty) { skipped = true; continue; }
        final target = await _uniqueFile(dir, item.name);
        await target.writeAsBytes(bytes, flush: true);
      }
      await _refresh();
      if (mounted && skipped) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Algunos archivos no pudieron importarse.')),
        );
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudieron importar los archivos.')),
      );
    }
  }

  Future<void> _openDocument(File file) async {
    final extension = file.path.split('.').last.toLowerCase();
    if (extension == 'md' || extension == 'txt') {
      await _edit(file);
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(file.uri.pathSegments.last),
        content: const Text('Este archivo está guardado localmente. La vista previa de este formato todavía no está disponible.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
      ),
    );
  }

  Future<void> _edit([File? file]) async {
    final title = TextEditingController(text: file == null ? '' : file.uri.pathSegments.last.replaceFirst(RegExp(r'\.[^.]+
    final body = TextEditingController(text: file == null ? '' : await file.readAsString());
    if (!mounted) return;
    final save = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(file == null ? 'Nuevo documento' : 'Editar documento'),
      content: SizedBox(width: 520, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Título')),
        const SizedBox(height: 12),
        TextField(controller: body, minLines: 5, maxLines: 12,
          decoration: const InputDecoration(labelText: 'Contenido', alignLabelWithHint: true)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
      ],
    ));
    if (save == true && title.text.trim().isNotEmpty) {
      final dir = await _moduleDir('documents');
      final extension = file == null ? 'md' : file.path.split('.').last;
      final requested = _safeName(title.text) + '.' + extension;
      final target = file == null
          ? await _uniqueFile(dir, requested)
          : File(dir.path + '/' + requested);
      if (await target.exists() && target.path != file?.path) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ya existe un documento con ese nombre.')),
        );
        title.dispose();
        body.dispose();
        return;
      }
      await target.writeAsString(body.text, flush: true);
      if (file != null && file.path != target.path && await file.exists()) await file.delete();
      await _refresh();
    }
    title.dispose(); body.dispose();
  }
  Future<void> _delete(File file) async { await file.delete(); await _refresh(); }
  @override Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visibleFiles = _files.where((file) =>
      file.uri.pathSegments.last.toLowerCase().contains(query)).toList();
    return Scaffold(
    body: _loading ? const Center(child: CircularProgressIndicator()) :
      Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Buscar documentos',
              suffixIcon: _search.text.isEmpty ? null : IconButton(
                tooltip: 'Limpiar búsqueda',
                onPressed: () { _search.clear(); setState(() {}); },
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        ),
        Expanded(
          child: visibleFiles.isEmpty
            ? Center(child: Text(_files.isEmpty
                ? 'Todavía no hay documentos. Crea o importa uno.'
                : 'No hay documentos que coincidan con la búsqueda.'))
            : ListView.builder(padding: const EdgeInsets.all(12), itemCount: visibleFiles.length,
              itemBuilder: (context, i) {
                final file = visibleFiles[i];
                return Card(child: ListTile(
                  leading: const Icon(Icons.description_outlined, color: _moduleAccent),
                  title: Text(file.uri.pathSegments.last),
                  subtitle: Text(file.lastModifiedSync().toLocal().toString()),
                  onTap: () => _openDocument(file),
                  trailing: IconButton(tooltip: 'Eliminar', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(file)),
                ));
              }),
        ),
      ]),
    floatingActionButton: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        FloatingActionButton.small(
          heroTag: 'import-document',
          onPressed: _importFiles,
          child: const Icon(Icons.file_upload_outlined),
        ),
        const SizedBox(height: 10),
        FloatingActionButton.extended(
          heroTag: 'new-document',
          onPressed: () => _edit(),
          icon: const Icon(Icons.add),
          label: const Text('Nuevo documento'),
        ),
      ],
    ),
  );
  }
}

class LocalMusicScreen extends StatefulWidget {
  const LocalMusicScreen({super.key});
  @override State<LocalMusicScreen> createState() => _LocalMusicScreenState();
}
class _LocalMusicScreenState extends State<LocalMusicScreen> {
  final AudioPlayer _player = AudioPlayer();
  final List<File> _tracks = [];
  int _current = -1;
  bool _busy = false;
  bool _shuffle = false;
  LoopMode _loopMode = LoopMode.off;
  String? _error;
  @override void initState() { super.initState(); _loadTracks(); }
  Future<void> _loadTracks() async {
    try {
      final dir = await _moduleDir('music');
      final files = dir.listSync().whereType<File>().toList()
        ..sort((a, b) => a.uri.pathSegments.last.compareTo(b.uri.pathSegments.last));
      if (mounted) setState(() { _tracks..clear()..addAll(files); });
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo cargar la biblioteca local.');
    }
  }
  @override void dispose() { _player.dispose(); super.dispose(); }
  Future<void> _addTracks() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.audio, allowMultiple: true);
    if (result == null) return;
    setState(() => _busy = true);
    try {
      final dir = await _moduleDir('music');
      for (final item in result.files) {
        final path = item.path;
        if (path == null) continue;
        final source = File(path);
        if (!await source.exists()) continue;
        final target = File('${dir.path}/${DateTime.now().microsecondsSinceEpoch}_${_safeName(item.name)}');
        await source.copy(target.path);
        _tracks.add(target);
      }
      await _loadTracks();
      if (mounted) setState(() { _busy = false; _error = null; });
    } catch (e) { if (mounted) setState(() { _busy = false; _error = 'No se pudieron importar los audios: $e'; }); }
  }
  Future<void> _removeTrack(int index) async {
    final file = _tracks[index];
    if (_current == index) {
      await _player.stop();
      _current = -1;
    }
    await file.delete();
    await _loadTracks();
  }

  Future<void> _play(int index) async {
    try {
      await _player.setFilePath(_tracks[index].path);
      if (mounted) setState(() { _current = index; _error = null; });
      await _player.play();
    } catch (e) { if (mounted) setState(() => _error = 'No se pudo reproducir el archivo: $e'); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    body: Column(children: [
      StreamBuilder<PlayerState>(stream: _player.playerStateStream, builder: (context, snapshot) {
        final playing = snapshot.data?.playing ?? false;
        return Card(margin: const EdgeInsets.all(12), child: ListTile(
          leading: const Icon(Icons.music_note, color: _moduleAccent, size: 34),
          title: Text(_current >= 0 ? _tracks[_current].uri.pathSegments.last : 'Reproductor local'),
          subtitle: Text(_tracks.isEmpty ? 'Importa audio guardado en tu dispositivo' : '${_tracks.length} pista(s)'),
          trailing: IconButton(tooltip: playing ? 'Pausar' : 'Reproducir',
            icon: Icon(playing ? Icons.pause_circle : Icons.play_circle, size: 36),
            onPressed: _current < 0 ? null : () => playing ? _player.pause() : _player.play()),
        ));
      }),
      if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent))),
      if (_busy) const LinearProgressIndicator(),
      if (_current >= 0) _MusicPlaybackControls(
        player: _player,
        shuffle: _shuffle,
        loopMode: _loopMode,
        onShuffle: () async {
          final next = !_shuffle;
          await _player.setShuffleModeEnabled(next);
          if (mounted) setState(() => _shuffle = next);
        },
        onLoop: () async {
          final next = _loopMode == LoopMode.off ? LoopMode.all :
              _loopMode == LoopMode.all ? LoopMode.one : LoopMode.off;
          await _player.setLoopMode(next);
          if (mounted) setState(() => _loopMode = next);
        },
      ),
      Expanded(child: _tracks.isEmpty ? const Center(child: Text('Tu biblioteca local está vacía.')) :
        ListView.builder(itemCount: _tracks.length, itemBuilder: (context, i) => ListTile(
          leading: Icon(_current == i ? Icons.equalizer : Icons.audio_file_outlined),
          title: Text(_tracks[i].uri.pathSegments.last),
          selected: _current == i,
          onTap: () => _play(i),
          trailing: IconButton(
            tooltip: 'Eliminar pista',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _removeTrack(i),
          ),
        ))),
    ]),
    floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _addTracks,
      icon: const Icon(Icons.library_add), label: const Text('Importar audio')),
  );
}

class LocalDownloadsScreen extends StatefulWidget {
  const LocalDownloadsScreen({super.key});
  @override State<LocalDownloadsScreen> createState() => _LocalDownloadsScreenState();
}
class _LocalDownloadsScreenState extends State<LocalDownloadsScreen> {
  final TextEditingController _url = TextEditingController();
  final Dio _dio = Dio();
  CancelToken? _cancel;
  List<File> _files = [];
  double? _progress;
  String? _status;
  bool _busy = false;
  @override void initState() { super.initState(); _refresh(); }
  @override void dispose() { _url.dispose(); _cancel?.cancel('Pantalla cerrada'); _dio.close(); super.dispose(); }
  Future<void> _refresh() async {
    try {
      final dir = await _moduleDir('downloads');
      final files = dir.listSync().whereType<File>().toList()
        ..sort((a,b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (mounted) setState(() => _files = files);
    } catch (_) {
      if (mounted) setState(() => _files = []);
    }
  }
  Future<void> _download() async {
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null || !{'http','https'}.contains(uri.scheme) || uri.host.isEmpty) {
      setState(() => _status = 'Introduce una URL HTTP o HTTPS válida.'); return;
    }
    setState(() { _busy = true; _progress = 0; _status = null; });
    _cancel = CancelToken();
    try {
      final dir = await _moduleDir('downloads');
      final name = _safeName(uri.pathSegments.isEmpty || uri.pathSegments.last.isEmpty
        ? 'descarga-${DateTime.now().millisecondsSinceEpoch}.bin' : uri.pathSegments.last);
      final target = await _uniqueFile(dir, name);
      await _dio.download(uri.toString(), target.path, cancelToken: _cancel,
        onReceiveProgress: (received, total) {
          if (mounted) setState(() => _progress = total > 0 ? received / total : null);
        });
      if (mounted) setState(() { _busy = false; _progress = 1; _status = 'Descarga completada.'; });
      await _refresh();
    } on DioException catch (e) {
      if (mounted) setState(() { _busy = false; _status = CancelToken.isCancel(e) ? 'Descarga cancelada.' : 'No se pudo descargar el archivo.'; });
    } catch (_) { if (mounted) setState(() { _busy = false; _status = 'Ocurrió un error al descargar.'; }); }
  }
  Future<void> _delete(File file) async { await file.delete(); await _refresh(); }
  @override Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: _url, keyboardType: TextInputType.url,
        decoration: const InputDecoration(labelText: 'URL del archivo', hintText: 'https://ejemplo.com/archivo.zip', prefixIcon: Icon(Icons.link))),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: FilledButton.icon(onPressed: _busy ? null : _download, icon: const Icon(Icons.download), label: const Text('Descargar'))),
        if (_busy) IconButton(tooltip: 'Cancelar descarga', onPressed: () => _cancel?.cancel('Cancelado por el usuario'), icon: const Icon(Icons.cancel_outlined)),
      ]),
      if (_busy) ...[const SizedBox(height: 10), LinearProgressIndicator(value: _progress)],
      if (_status != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_status!)),
    ])),
    const Divider(height: 1),
    Expanded(child: _files.isEmpty ? const Center(child: Text('No hay descargas guardadas.')) :
      ListView.builder(itemCount: _files.length, itemBuilder: (context, i) {
        final file = _files[i];
        return ListTile(leading: const Icon(Icons.insert_drive_file_outlined),
          title: Text(file.uri.pathSegments.last),
          subtitle: Text('${(file.lengthSync() / 1024).toStringAsFixed(1)} KB'),
          trailing: IconButton(tooltip: 'Eliminar archivo', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(file)));
      })),
  ]);
}

class LocalSettingsScreen extends StatefulWidget {
  const LocalSettingsScreen({super.key});
  @override State<LocalSettingsScreen> createState() => _LocalSettingsScreenState();
}
class _LocalSettingsScreenState extends State<LocalSettingsScreen> {
  bool _notifications = true, _sound = true, _loading = true;
  String _language = 'Español', _appearance = 'Oscuro';
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _notifications = p.getBool('omni_notifications_enabled') ?? true;
        _sound = p.getBool('omni_sound_enabled') ?? true;
        _language = p.getString('omni_language') ?? 'Español';
        _appearance = p.getString('omni_appearance') ?? 'Oscuro';
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }
  Future<void> _boolPref(String key, bool value) async { final p = await SharedPreferences.getInstance(); await p.setBool(key, value); }
  Future<void> _stringPref(String key, String value) async { final p = await SharedPreferences.getInstance(); await p.setString(key, value); }
  @override Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Preferencias de este dispositivo', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      SwitchListTile(title: const Text('Notificaciones'),
        subtitle: const Text('Preferencia local; no cambia los permisos del sistema.'),
        value: _notifications, onChanged: (v) { setState(() => _notifications = v); _boolPref('omni_notifications_enabled', v); }),
      SwitchListTile(title: const Text('Sonidos'), value: _sound,
        onChanged: (v) { setState(() => _sound = v); _boolPref('omni_sound_enabled', v); }),
      ListTile(title: const Text('Idioma preferido'), trailing: DropdownButton<String>(value: _language,
        items: const ['Español','English'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) { if (v != null) { setState(() => _language = v); _stringPref('omni_language', v); } })),
      ListTile(title: const Text('Apariencia preferida'), trailing: DropdownButton<String>(value: _appearance,
        items: const ['Oscuro','Claro','Sistema'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) { if (v != null) { setState(() => _appearance = v); _stringPref('omni_appearance', v); } })),
      const Divider(),
      const ListTile(leading: Icon(Icons.shield_outlined), title: Text('Privacidad y seguridad'),
        subtitle: Text('Las preferencias se guardan en este dispositivo. Firebase y Supabase no se modifican.')),
    ]);
  }
}


class _MusicPlaybackControls extends StatelessWidget {
  const _MusicPlaybackControls({
    required this.player,
    required this.shuffle,
    required this.loopMode,
    required this.onShuffle,
    required this.onLoop,
  });

  final AudioPlayer player;
  final bool shuffle;
  final LoopMode loopMode;
  final VoidCallback onShuffle;
  final VoidCallback onLoop;

  String _time(Duration? duration) {
    if (duration == null) return '--:--';
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration>(
    stream: player.positionStream,
    builder: (context, snapshot) {
      final position = snapshot.data ?? Duration.zero;
      final duration = player.duration ?? Duration.zero;
      final max = duration.inMilliseconds.toDouble();
      final value = position.inMilliseconds.toDouble().clamp(0, max > 0 ? max : 1);
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(children: [
            Slider(
              value: value,
              max: max > 0 ? max : 1,
              onChanged: max <= 0 ? null : (next) => player.seek(Duration(milliseconds: next.round())),
            ),
            Row(children: [
              Text(_time(position), style: Theme.of(context).textTheme.labelSmall),
              const Spacer(),
              IconButton(
                tooltip: shuffle ? 'Desactivar aleatorio' : 'Activar aleatorio',
                onPressed: onShuffle,
                icon: Icon(Icons.shuffle, color: shuffle ? _moduleAccent : null),
              ),
              IconButton(
                tooltip: loopMode == LoopMode.off ? 'Repetición desactivada' : loopMode == LoopMode.one ? 'Repetir pista' : 'Repetir lista',
                onPressed: onLoop,
                icon: Icon(
                  loopMode == LoopMode.off ? Icons.repeat :
                  loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
                  color: loopMode == LoopMode.off ? null : _moduleAccent,
                ),
              ),
              Text(_time(duration), style: Theme.of(context).textTheme.labelSmall),
            ]),
          ]),
        ),
      );
    },
  );
}
), ''));
    final body = TextEditingController(text: file == null ? '' : await file.readAsString());
    if (!mounted) return;
    final save = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(file == null ? 'Nuevo documento' : 'Editar documento'),
      content: SizedBox(width: 520, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: title, decoration: const InputDecoration(labelText: 'Título')),
        const SizedBox(height: 12),
        TextField(controller: body, minLines: 5, maxLines: 12,
          decoration: const InputDecoration(labelText: 'Contenido', alignLabelWithHint: true)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
      ],
    ));
    if (save == true && title.text.trim().isNotEmpty) {
      final dir = await _moduleDir('documents');
      final extension = file == null ? 'md' : file.path.split('.').last;
      final requested = _safeName(title.text) + '.' + extension;
      final target = file == null
          ? await _uniqueFile(dir, requested)
          : File(dir.path + '/' + requested);
      if (await target.exists() && target.path != file?.path) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Ya existe un documento con ese nombre.')),
        );
        title.dispose();
        body.dispose();
        return;
      }
      await target.writeAsString(body.text, flush: true);
      if (file != null && file.path != target.path && await file.exists()) await file.delete();
      await _refresh();
    }
    title.dispose(); body.dispose();
  }
  Future<void> _delete(File file) async { await file.delete(); await _refresh(); }
  @override Widget build(BuildContext context) => Scaffold(
    body: _loading ? const Center(child: CircularProgressIndicator()) :
      _files.isEmpty ? const Center(child: Text('Todavía no hay documentos. Crea uno para comenzar.')) :
      ListView.builder(padding: const EdgeInsets.all(12), itemCount: _files.length,
        itemBuilder: (context, i) {
          final file = _files[i];
          return Card(child: ListTile(
            leading: const Icon(Icons.description_outlined, color: _moduleAccent),
            title: Text(file.uri.pathSegments.last),
            subtitle: Text(file.lastModifiedSync().toLocal().toString()),
            onTap: () => _openDocument(file),
            trailing: IconButton(tooltip: 'Eliminar', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(file)),
          ));
        }),
    floatingActionButton: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        FloatingActionButton.small(
          heroTag: 'import-document',
          onPressed: _importFiles,
          child: const Icon(Icons.file_upload_outlined),
        ),
        const SizedBox(height: 10),
        FloatingActionButton.extended(
          heroTag: 'new-document',
          onPressed: () => _edit(),
          icon: const Icon(Icons.add),
          label: const Text('Nuevo documento'),
        ),
      ],
    ),
  );
}

class LocalMusicScreen extends StatefulWidget {
  const LocalMusicScreen({super.key});
  @override State<LocalMusicScreen> createState() => _LocalMusicScreenState();
}
class _LocalMusicScreenState extends State<LocalMusicScreen> {
  final AudioPlayer _player = AudioPlayer();
  final List<File> _tracks = [];
  int _current = -1;
  bool _busy = false;
  bool _shuffle = false;
  LoopMode _loopMode = LoopMode.off;
  String? _error;
  @override void initState() { super.initState(); _loadTracks(); }
  Future<void> _loadTracks() async {
    try {
      final dir = await _moduleDir('music');
      final files = dir.listSync().whereType<File>().toList()
        ..sort((a, b) => a.uri.pathSegments.last.compareTo(b.uri.pathSegments.last));
      if (mounted) setState(() { _tracks..clear()..addAll(files); });
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo cargar la biblioteca local.');
    }
  }
  @override void dispose() { _player.dispose(); super.dispose(); }
  Future<void> _addTracks() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.audio, allowMultiple: true);
    if (result == null) return;
    setState(() => _busy = true);
    try {
      final dir = await _moduleDir('music');
      for (final item in result.files) {
        final path = item.path;
        if (path == null) continue;
        final source = File(path);
        if (!await source.exists()) continue;
        final target = File('${dir.path}/${DateTime.now().microsecondsSinceEpoch}_${_safeName(item.name)}');
        await source.copy(target.path);
        _tracks.add(target);
      }
      await _loadTracks();
      if (mounted) setState(() { _busy = false; _error = null; });
    } catch (e) { if (mounted) setState(() { _busy = false; _error = 'No se pudieron importar los audios: $e'; }); }
  }
  Future<void> _removeTrack(int index) async {
    final file = _tracks[index];
    if (_current == index) {
      await _player.stop();
      _current = -1;
    }
    await file.delete();
    await _loadTracks();
  }

  Future<void> _play(int index) async {
    try {
      await _player.setFilePath(_tracks[index].path);
      if (mounted) setState(() { _current = index; _error = null; });
      await _player.play();
    } catch (e) { if (mounted) setState(() => _error = 'No se pudo reproducir el archivo: $e'); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    body: Column(children: [
      StreamBuilder<PlayerState>(stream: _player.playerStateStream, builder: (context, snapshot) {
        final playing = snapshot.data?.playing ?? false;
        return Card(margin: const EdgeInsets.all(12), child: ListTile(
          leading: const Icon(Icons.music_note, color: _moduleAccent, size: 34),
          title: Text(_current >= 0 ? _tracks[_current].uri.pathSegments.last : 'Reproductor local'),
          subtitle: Text(_tracks.isEmpty ? 'Importa audio guardado en tu dispositivo' : '${_tracks.length} pista(s)'),
          trailing: IconButton(tooltip: playing ? 'Pausar' : 'Reproducir',
            icon: Icon(playing ? Icons.pause_circle : Icons.play_circle, size: 36),
            onPressed: _current < 0 ? null : () => playing ? _player.pause() : _player.play()),
        ));
      }),
      if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent))),
      if (_busy) const LinearProgressIndicator(),
      if (_current >= 0) _MusicPlaybackControls(
        player: _player,
        shuffle: _shuffle,
        loopMode: _loopMode,
        onShuffle: () async {
          final next = !_shuffle;
          await _player.setShuffleModeEnabled(next);
          if (mounted) setState(() => _shuffle = next);
        },
        onLoop: () async {
          final next = _loopMode == LoopMode.off ? LoopMode.all :
              _loopMode == LoopMode.all ? LoopMode.one : LoopMode.off;
          await _player.setLoopMode(next);
          if (mounted) setState(() => _loopMode = next);
        },
      ),
      Expanded(child: _tracks.isEmpty ? const Center(child: Text('Tu biblioteca local está vacía.')) :
        ListView.builder(itemCount: _tracks.length, itemBuilder: (context, i) => ListTile(
          leading: Icon(_current == i ? Icons.equalizer : Icons.audio_file_outlined),
          title: Text(_tracks[i].uri.pathSegments.last),
          selected: _current == i,
          onTap: () => _play(i),
          trailing: IconButton(
            tooltip: 'Eliminar pista',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _removeTrack(i),
          ),
        ))),
    ]),
    floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _addTracks,
      icon: const Icon(Icons.library_add), label: const Text('Importar audio')),
  );
}

class LocalDownloadsScreen extends StatefulWidget {
  const LocalDownloadsScreen({super.key});
  @override State<LocalDownloadsScreen> createState() => _LocalDownloadsScreenState();
}
class _LocalDownloadsScreenState extends State<LocalDownloadsScreen> {
  final TextEditingController _url = TextEditingController();
  final Dio _dio = Dio();
  CancelToken? _cancel;
  List<File> _files = [];
  double? _progress;
  String? _status;
  bool _busy = false;
  @override void initState() { super.initState(); _refresh(); }
  @override void dispose() { _url.dispose(); _cancel?.cancel('Pantalla cerrada'); _dio.close(); super.dispose(); }
  Future<void> _refresh() async {
    try {
      final dir = await _moduleDir('downloads');
      final files = dir.listSync().whereType<File>().toList()
        ..sort((a,b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (mounted) setState(() => _files = files);
    } catch (_) {
      if (mounted) setState(() => _files = []);
    }
  }
  Future<void> _download() async {
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null || !{'http','https'}.contains(uri.scheme) || uri.host.isEmpty) {
      setState(() => _status = 'Introduce una URL HTTP o HTTPS válida.'); return;
    }
    setState(() { _busy = true; _progress = 0; _status = null; });
    _cancel = CancelToken();
    try {
      final dir = await _moduleDir('downloads');
      final name = _safeName(uri.pathSegments.isEmpty || uri.pathSegments.last.isEmpty
        ? 'descarga-${DateTime.now().millisecondsSinceEpoch}.bin' : uri.pathSegments.last);
      final target = await _uniqueFile(dir, name);
      await _dio.download(uri.toString(), target.path, cancelToken: _cancel,
        onReceiveProgress: (received, total) {
          if (mounted) setState(() => _progress = total > 0 ? received / total : null);
        });
      if (mounted) setState(() { _busy = false; _progress = 1; _status = 'Descarga completada.'; });
      await _refresh();
    } on DioException catch (e) {
      if (mounted) setState(() { _busy = false; _status = CancelToken.isCancel(e) ? 'Descarga cancelada.' : 'No se pudo descargar el archivo.'; });
    } catch (_) { if (mounted) setState(() { _busy = false; _status = 'Ocurrió un error al descargar.'; }); }
  }
  Future<void> _delete(File file) async { await file.delete(); await _refresh(); }
  @override Widget build(BuildContext context) => Column(children: [
    Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: _url, keyboardType: TextInputType.url,
        decoration: const InputDecoration(labelText: 'URL del archivo', hintText: 'https://ejemplo.com/archivo.zip', prefixIcon: Icon(Icons.link))),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: FilledButton.icon(onPressed: _busy ? null : _download, icon: const Icon(Icons.download), label: const Text('Descargar'))),
        if (_busy) IconButton(tooltip: 'Cancelar descarga', onPressed: () => _cancel?.cancel('Cancelado por el usuario'), icon: const Icon(Icons.cancel_outlined)),
      ]),
      if (_busy) ...[const SizedBox(height: 10), LinearProgressIndicator(value: _progress)],
      if (_status != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_status!)),
    ])),
    const Divider(height: 1),
    Expanded(child: _files.isEmpty ? const Center(child: Text('No hay descargas guardadas.')) :
      ListView.builder(itemCount: _files.length, itemBuilder: (context, i) {
        final file = _files[i];
        return ListTile(leading: const Icon(Icons.insert_drive_file_outlined),
          title: Text(file.uri.pathSegments.last),
          subtitle: Text('${(file.lengthSync() / 1024).toStringAsFixed(1)} KB'),
          trailing: IconButton(tooltip: 'Eliminar archivo', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(file)));
      })),
  ]);
}

class LocalSettingsScreen extends StatefulWidget {
  const LocalSettingsScreen({super.key});
  @override State<LocalSettingsScreen> createState() => _LocalSettingsScreenState();
}
class _LocalSettingsScreenState extends State<LocalSettingsScreen> {
  bool _notifications = true, _sound = true, _loading = true;
  String _language = 'Español', _appearance = 'Oscuro';
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _notifications = p.getBool('omni_notifications_enabled') ?? true;
        _sound = p.getBool('omni_sound_enabled') ?? true;
        _language = p.getString('omni_language') ?? 'Español';
        _appearance = p.getString('omni_appearance') ?? 'Oscuro';
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }
  Future<void> _boolPref(String key, bool value) async { final p = await SharedPreferences.getInstance(); await p.setBool(key, value); }
  Future<void> _stringPref(String key, String value) async { final p = await SharedPreferences.getInstance(); await p.setString(key, value); }
  @override Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Preferencias de este dispositivo', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      SwitchListTile(title: const Text('Notificaciones'),
        subtitle: const Text('Preferencia local; no cambia los permisos del sistema.'),
        value: _notifications, onChanged: (v) { setState(() => _notifications = v); _boolPref('omni_notifications_enabled', v); }),
      SwitchListTile(title: const Text('Sonidos'), value: _sound,
        onChanged: (v) { setState(() => _sound = v); _boolPref('omni_sound_enabled', v); }),
      ListTile(title: const Text('Idioma preferido'), trailing: DropdownButton<String>(value: _language,
        items: const ['Español','English'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) { if (v != null) { setState(() => _language = v); _stringPref('omni_language', v); } })),
      ListTile(title: const Text('Apariencia preferida'), trailing: DropdownButton<String>(value: _appearance,
        items: const ['Oscuro','Claro','Sistema'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) { if (v != null) { setState(() => _appearance = v); _stringPref('omni_appearance', v); } })),
      const Divider(),
      const ListTile(leading: Icon(Icons.shield_outlined), title: Text('Privacidad y seguridad'),
        subtitle: Text('Las preferencias se guardan en este dispositivo. Firebase y Supabase no se modifican.')),
    ]);
  }
}


class _MusicPlaybackControls extends StatelessWidget {
  const _MusicPlaybackControls({
    required this.player,
    required this.shuffle,
    required this.loopMode,
    required this.onShuffle,
    required this.onLoop,
  });

  final AudioPlayer player;
  final bool shuffle;
  final LoopMode loopMode;
  final VoidCallback onShuffle;
  final VoidCallback onLoop;

  String _time(Duration? duration) {
    if (duration == null) return '--:--';
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration>(
    stream: player.positionStream,
    builder: (context, snapshot) {
      final position = snapshot.data ?? Duration.zero;
      final duration = player.duration ?? Duration.zero;
      final max = duration.inMilliseconds.toDouble();
      final value = position.inMilliseconds.toDouble().clamp(0, max > 0 ? max : 1);
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(children: [
            Slider(
              value: value,
              max: max > 0 ? max : 1,
              onChanged: max <= 0 ? null : (next) => player.seek(Duration(milliseconds: next.round())),
            ),
            Row(children: [
              Text(_time(position), style: Theme.of(context).textTheme.labelSmall),
              const Spacer(),
              IconButton(
                tooltip: shuffle ? 'Desactivar aleatorio' : 'Activar aleatorio',
                onPressed: onShuffle,
                icon: Icon(Icons.shuffle, color: shuffle ? _moduleAccent : null),
              ),
              IconButton(
                tooltip: loopMode == LoopMode.off ? 'Repetición desactivada' : loopMode == LoopMode.one ? 'Repetir pista' : 'Repetir lista',
                onPressed: onLoop,
                icon: Icon(
                  loopMode == LoopMode.off ? Icons.repeat :
                  loopMode == LoopMode.one ? Icons.repeat_one : Icons.repeat,
                  color: loopMode == LoopMode.off ? null : _moduleAccent,
                ),
              ),
              Text(_time(duration), style: Theme.of(context).textTheme.labelSmall),
            ]),
          ]),
        ),
      );
    },
  );
}
