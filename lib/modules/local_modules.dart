import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../social/social_repository.dart';
import 'package:share_plus/share_plus.dart';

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

Future<void> _shareLocalFile(BuildContext context, File file, String subject) async {
  try {
    await Share.shareXFiles(
      [XFile(file.path)],
      subject: subject,
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir la hoja para compartir.')),
      );
    }
  }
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudieron importar los archivos.')),
        );
      }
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
    final title = TextEditingController(text: file == null ? '' : file.uri.pathSegments.last.replaceFirst(RegExp(r'\.[^.]+$'), ''));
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
      final requested = '${_safeName(title.text)}.$extension';
      final target = file == null
          ? await _uniqueFile(dir, requested)
          : File('${dir.path}/$requested');
      if (!mounted) {
        title.dispose();
        body.dispose();
        return;
      }
      final targetExists = await target.exists();
      if (!mounted) {
        title.dispose();
        body.dispose();
        return;
      }
      if (targetExists && target.path != file?.path) {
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
  Future<void> _exportDocument(File file) async {
    try {
      final bytes = await file.readAsBytes();
      final savedPath = await FilePicker.platform.saveFile(
        fileName: file.uri.pathSegments.last,
        bytes: bytes,
      );
      if (!mounted || savedPath == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Documento exportado.')),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo exportar el documento.')),
        );
      }
    }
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
            key: const ValueKey('documents-search-field'),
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
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Acciones del documento',
                    onSelected: (action) {
                      if (action == 'export') _exportDocument(file);
                      if (action == 'share') _shareLocalFile(context, file, 'Documento de OmniStudio');
                      if (action == 'delete') _delete(file);
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'export', child: ListTile(
                        leading: Icon(Icons.file_download_outlined), title: Text('Exportar copia'))),
                      PopupMenuItem(value: 'share', child: ListTile(
                        leading: Icon(Icons.ios_share), title: Text('Compartir / abrir en otra app'))),
                      PopupMenuItem(value: 'delete', child: ListTile(
                        leading: Icon(Icons.delete_outline), title: Text('Eliminar'))),
                    ],
                  ),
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
  // Create the platform-backed player only when playback is requested. This
  // keeps browsing the local library independent from audio platform setup.
  AudioPlayer? _player;
  final List<File> _tracks = [];
  int _current = -1;
  bool _busy = false;
  bool _shuffle = false;
  LoopMode _loopMode = LoopMode.off;
  String? _error;
  final TextEditingController _search = TextEditingController();
  Map<String, List<String>> _playlists = {};
  String _selectedPlaylist = 'Todas';
  static const _playlistsKey = 'omni_music_playlists_v1';
  @override void initState() { super.initState(); _loadTracks(); _loadPlaylists(); }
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
  @override void dispose() { _search.dispose(); _player?.dispose(); super.dispose(); }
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
  Future<void> _loadPlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_playlistsKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final parsed = <String, List<String>>{};
      for (final entry in decoded.entries) {
        if (entry.key is String && entry.value is List) {
          parsed[entry.key as String] = (entry.value as List).whereType<String>().toList();
        }
      }
      if (mounted) setState(() => _playlists = parsed);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudieron cargar las playlists locales.');
    }
  }

  Future<void> _savePlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_playlistsKey, jsonEncode(_playlists));
  }

  Future<void> _createPlaylist() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Nueva playlist'),
        content: TextField(controller: controller, autofocus: true,
          maxLength: 40, decoration: const InputDecoration(labelText: 'Nombre')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Crear')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    if (_playlists.containsKey(name)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ya existe una playlist con ese nombre.')),
      );
      return;
    }
    setState(() { _playlists[name] = []; _selectedPlaylist = name; });
    await _savePlaylists();
  }

  Future<void> _addTrackToPlaylist(File file) async {
    if (_playlists.isEmpty) {
      await _createPlaylist();
      if (_playlists.isEmpty || !mounted) return;
    }
    final names = _playlists.keys.toList()..sort();
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Añadir a playlist'),
        children: names.map((name) => SimpleDialogOption(
          onPressed: () => Navigator.pop(dialogContext, name),
          child: Text(name),
        )).toList(),
      ),
    );
    if (selected == null || !mounted) return;
    final trackName = file.uri.pathSegments.last;
    final tracks = _playlists[selected]!;
    if (!tracks.contains(trackName)) tracks.add(trackName);
    setState(() => _selectedPlaylist = selected);
    await _savePlaylists();
  }

  Future<void> _deletePlaylist(String name) async {
    setState(() {
      _playlists.remove(name);
      if (_selectedPlaylist == name) _selectedPlaylist = 'Todas';
    });
    await _savePlaylists();
  }

  Future<void> _exportTrack(File file) async {
    try {
      final bytes = await file.readAsBytes();
      final savedPath = await FilePicker.platform.saveFile(
        fileName: file.uri.pathSegments.last,
        bytes: bytes,
      );
      if (!mounted || savedPath == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Audio exportado.')),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo exportar el audio.')),
        );
      }
    }
  }

  Future<void> _removeTrack(int index) async {
    final file = _tracks[index];
    final currentPath = _current >= 0 ? _tracks[_current].path : null;
    if (currentPath == file.path) {
      await _player?.stop();
      _current = -1;
    }
    await file.delete();
    await _loadTracks();
    if (currentPath != null && currentPath != file.path) {
      final nextIndex = _tracks.indexWhere((track) => track.path == currentPath);
      if (nextIndex >= 0 && mounted) setState(() => _current = nextIndex);
    }
  }

  Future<void> _play(int index) async {
    try {
      final player = _player ??= AudioPlayer();
      await player.setFilePath(_tracks[index].path);
      if (mounted) setState(() { _current = index; _error = null; });
      await player.play();
    } catch (e) { if (mounted) setState(() => _error = 'No se pudo reproducir el archivo: $e'); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    body: Column(children: [
      _player == null
        ? Card(margin: const EdgeInsets.all(12), child: ListTile(
            leading: const Icon(Icons.music_note, color: _moduleAccent, size: 34),
            title: const Text('Reproductor local'),
            subtitle: Text(_tracks.isEmpty ? 'Importa audio guardado en tu dispositivo' : '${_tracks.length} pista(s)'),
            trailing: const Icon(Icons.play_circle, size: 36),
          ))
        : StreamBuilder<PlayerState>(stream: _player!.playerStateStream, builder: (context, snapshot) {
            final player = _player!;
            final playing = snapshot.data?.playing ?? false;
            return Card(margin: const EdgeInsets.all(12), child: ListTile(
              leading: const Icon(Icons.music_note, color: _moduleAccent, size: 34),
              title: Text(_current >= 0 ? _tracks[_current].uri.pathSegments.last : 'Reproductor local'),
              subtitle: Text(_tracks.isEmpty ? 'Importa audio guardado en tu dispositivo' : '${_tracks.length} pista(s)'),
              trailing: IconButton(tooltip: playing ? 'Pausar' : 'Reproducir',
                icon: Icon(playing ? Icons.pause_circle : Icons.play_circle, size: 36),
                onPressed: _current < 0 ? null : () => playing ? player.pause() : player.play()),
            ));
          }),
      if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent))),
      if (_busy) const LinearProgressIndicator(),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: TextField(
          key: const ValueKey('music-library-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Buscar en tu música',
            suffixIcon: _search.text.isEmpty ? null : IconButton(
              onPressed: () { _search.clear(); setState(() {}); },
              icon: const Icon(Icons.close),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Row(children: [
          Expanded(child: DropdownButtonFormField<String>(
            value: _selectedPlaylist,
            decoration: const InputDecoration(labelText: 'Biblioteca / playlist'),
            items: [
              const DropdownMenuItem(value: 'Todas', child: Text('Todas las pistas')),
              ..._playlists.keys.map((name) => DropdownMenuItem(value: name, child: Text(name))),
            ],
            onChanged: (value) => setState(() => _selectedPlaylist = value ?? 'Todas'),
          )),
          IconButton(tooltip: 'Crear playlist', onPressed: _createPlaylist,
            icon: const Icon(Icons.playlist_add)),
          if (_selectedPlaylist != 'Todas')
            IconButton(tooltip: 'Eliminar playlist', onPressed: () => _deletePlaylist(_selectedPlaylist),
              icon: const Icon(Icons.delete_outline)),
        ]),
      ),
      if (_current >= 0) _MusicPlaybackControls(
        player: _player!,
        shuffle: _shuffle,
        loopMode: _loopMode,
        onShuffle: () async {
          final next = !_shuffle;
          await _player!.setShuffleModeEnabled(next);
          if (mounted) setState(() => _shuffle = next);
        },
        onLoop: () async {
          final next = _loopMode == LoopMode.off ? LoopMode.all :
              _loopMode == LoopMode.all ? LoopMode.one : LoopMode.off;
          await _player!.setLoopMode(next);
          if (mounted) setState(() => _loopMode = next);
        },
      ),
      Expanded(child: _tracks.isEmpty ? const Center(child: Text('Tu biblioteca local está vacía.')) : Builder(
        builder: (context) {
          final query = _search.text.trim().toLowerCase();
          final selectedNames = _selectedPlaylist == 'Todas' ? null : _playlists[_selectedPlaylist]?.toSet() ?? <String>{};
          final filtered = _tracks.where((file) => (selectedNames == null || selectedNames.contains(file.uri.pathSegments.last)) && file.uri.pathSegments.last.toLowerCase().contains(query)).toList();
          if (filtered.isEmpty) return const Center(child: Text('No hay pistas que coincidan con la búsqueda.'));
          return ListView.builder(itemCount: filtered.length, itemBuilder: (context, i) {
            final file = filtered[i];
            final actualIndex = _tracks.indexOf(file);
            return ListTile(
              leading: Icon(_current == actualIndex ? Icons.equalizer : Icons.audio_file_outlined),
              title: Text(file.uri.pathSegments.last),
              selected: _current == actualIndex,
              onTap: () => _play(actualIndex),
              trailing: PopupMenuButton<String>(
                tooltip: 'Acciones de la pista',
                onSelected: (action) {
                  if (action == 'export') _exportTrack(file);
                  if (action == 'share') _shareLocalFile(context, file, 'Audio de OmniStudio');
                  if (action == 'add_playlist') _addTrackToPlaylist(file);
                  if (action == 'delete') _removeTrack(actualIndex);
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'export', child: ListTile(
                    leading: Icon(Icons.file_download_outlined), title: Text('Exportar copia'))),
                  PopupMenuItem(value: 'share', child: ListTile(
                    leading: Icon(Icons.ios_share), title: Text('Compartir'))),
                  PopupMenuItem(value: 'add_playlist', child: ListTile(
                    leading: Icon(Icons.playlist_add), title: Text('Añadir a playlist'))),
                  PopupMenuItem(value: 'delete', child: ListTile(
                    leading: Icon(Icons.delete_outline), title: Text('Eliminar')),
                  ),
                ],
              ),
            );
          });
        },
      )),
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
  final TextEditingController _fileSearch = TextEditingController();
  final Dio _dio = Dio();
  CancelToken? _cancel;
  List<File> _files = [];
  double? _progress;
  String? _status;
  bool _busy = false;
  @override void initState() { super.initState(); _refresh(); }
  @override void dispose() { _url.dispose(); _fileSearch.dispose(); _cancel?.cancel('Pantalla cerrada'); _dio.close(); super.dispose(); }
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
  Future<void> _exportDownload(File file) async {
    try {
      final bytes = await file.readAsBytes();
      final savedPath = await FilePicker.platform.saveFile(
        fileName: file.uri.pathSegments.last,
        bytes: bytes,
      );
      if (!mounted || savedPath == null) return;
      setState(() => _status = 'Copia exportada.');
    } catch (_) {
      if (mounted) setState(() => _status = 'No se pudo exportar el archivo.');
    }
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
    Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        key: const ValueKey('downloads-file-search'),
        controller: _fileSearch,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: 'Buscar archivos descargados',
          suffixIcon: _fileSearch.text.isEmpty ? null : IconButton(
            onPressed: () { _fileSearch.clear(); setState(() {}); },
            icon: const Icon(Icons.close),
          ),
        ),
      ),
    ),
    Expanded(child: _files.isEmpty ? const Center(child: Text('No hay descargas guardadas.')) : Builder(
      builder: (context) {
        final query = _fileSearch.text.trim().toLowerCase();
        final filtered = _files.where((file) => file.uri.pathSegments.last.toLowerCase().contains(query)).toList();
        if (filtered.isEmpty) return const Center(child: Text('No hay archivos que coincidan con la búsqueda.'));
        return ListView.builder(itemCount: filtered.length, itemBuilder: (context, i) {
          final file = filtered[i];
          return ListTile(leading: const Icon(Icons.insert_drive_file_outlined),
            title: Text(file.uri.pathSegments.last),
            subtitle: Text('${(file.lengthSync() / 1024).toStringAsFixed(1)} KB'),
            trailing: PopupMenuButton<String>(
              tooltip: 'Acciones del archivo',
              onSelected: (action) {
                if (action == 'export') _exportDownload(file);
                if (action == 'share') _shareLocalFile(context, file, 'Archivo descargado de OmniStudio');
                if (action == 'delete') _delete(file);
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'export', child: ListTile(
                  leading: Icon(Icons.file_download_outlined), title: Text('Exportar copia'))),
                PopupMenuItem(value: 'share', child: ListTile(
                  leading: Icon(Icons.ios_share), title: Text('Compartir / abrir en otra app'))),
                PopupMenuItem(value: 'delete', child: ListTile(
                  leading: Icon(Icons.delete_outline), title: Text('Eliminar'))),
              ],
            ));
        });
      },
    )),
  ]);
}

class LocalSettingsScreen extends StatefulWidget {
  const LocalSettingsScreen({
    super.key,
    required this.email,
    required this.displayName,
    required this.onSignOut,
    required this.uid,
    required this.socialRepository,
  });
  final String email;
  final String displayName;
  final VoidCallback onSignOut;
  final String uid;
  final SocialRepository socialRepository;
  @override State<LocalSettingsScreen> createState() => _LocalSettingsScreenState();
}
class _LocalSettingsScreenState extends State<LocalSettingsScreen> {
  bool _notifications = true, _sound = true, _loading = true;
  final TextEditingController _usernameController = TextEditingController();
  bool _usernameLoading = true, _usernameSaving = false;
  String? _usernameError;
  String _language = 'Español', _appearance = 'Oscuro';
  @override void initState() { super.initState(); _load(); _loadUsername(); }
  @override void dispose() { _usernameController.dispose(); super.dispose(); }
  Future<void> _loadUsername() async {
    try {
      final username = await widget.socialRepository.loadMyUsername(widget.uid);
      if (mounted) setState(() { _usernameController.text = username; _usernameLoading = false; });
    } catch (error) {
      if (mounted) setState(() { _usernameError = error.toString(); _usernameLoading = false; });
    }
  }
  Future<void> _saveUsername() async {
    if (_usernameSaving) return;
    setState(() { _usernameSaving = true; _usernameError = null; });
    try {
      await widget.socialRepository.updateMyUsername(widget.uid, _usernameController.text);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nombre de usuario guardado.')));
    } catch (error) {
      if (mounted) setState(() => _usernameError = error.toString());
    } finally { if (mounted) setState(() => _usernameSaving = false); }
  }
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
      Card(
        child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person_outline)),
          title: Text(widget.displayName.isEmpty ? 'Cuenta autenticada' : widget.displayName),
          subtitle: Text(widget.email.isEmpty ? 'Sesión activa' : widget.email),
        ),
      ),
      const Text('Perfil Social', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      if (_usernameLoading) const LinearProgressIndicator(),
      if (!_usernameLoading) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(key: const ValueKey('settings-social-username'), controller: _usernameController,
          enabled: !_usernameSaving, maxLength: 20, textCapitalization: TextCapitalization.none,
          decoration: const InputDecoration(labelText: 'Nombre de usuario', prefixText: '@', helperText: '3–20: letras minúsculas, números, punto o guion bajo.')),
        if (_usernameError != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_usernameError!, style: const TextStyle(color: Colors.redAccent))),
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(
          key: const ValueKey('settings-save-username'), onPressed: _usernameSaving ? null : _saveUsername,
          icon: _usernameSaving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save),
          label: const Text('Guardar usuario'),
        )),
      ]))),
      const SizedBox(height: 12),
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
      ListTile(
        leading: const Icon(Icons.logout),
        title: const Text('Cerrar sesión'),
        subtitle: const Text('Cierra la sesión de esta cuenta en el dispositivo.'),
        onTap: () async {
          final confirm = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('¿Cerrar sesión?'),
              content: const Text('Tendrás que iniciar sesión nuevamente para acceder a OmniStudio.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cerrar sesión')),
              ],
            ),
          );
          if (confirm == true) widget.onSignOut();
        },
      ),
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
      final value = position.inMilliseconds.toDouble().clamp(0.0, max > 0 ? max : 1.0).toDouble();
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
