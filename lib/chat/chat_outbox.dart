import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

const maxChatOutboxAttachmentBytes = 50 * 1024 * 1024;

/// A locally durable chat item. The same ID must be reused by every remote
/// destination so retries can be reconciled without creating a new message.
class ChatOutboxEntry {
  const ChatOutboxEntry({
    required this.id,
    required this.uid,
    required this.channelId,
    this.channelType = 'channel',
    required this.kind,
    required this.timestamp,
    required this.streamSynced,
    required this.firebaseSynced,
    this.text = '',
    this.parentId,
    this.fileName = '',
    this.mimeType = '',
    this.mediaType = '',
    this.caption = '',
    this.localFilePath,
    this.localThumbnailPath,
    this.uploadedMediaUrl,
    this.uploadedThumbnailUrl,
  });

  final String id;
  final String uid;
  final String channelId;
  final String channelType;
  final String kind;
  final int timestamp;
  final bool streamSynced;
  final bool firebaseSynced;
  final String text;
  final String? parentId;
  final String fileName;
  final String mimeType;
  final String mediaType;
  final String caption;
  final String? localFilePath;
  final String? localThumbnailPath;
  final String? uploadedMediaUrl;
  final String? uploadedThumbnailUrl;

  bool get fullySynced => streamSynced && firebaseSynced;

  ChatOutboxEntry copyWith({
    bool? streamSynced,
    bool? firebaseSynced,
    String? uploadedMediaUrl,
    String? uploadedThumbnailUrl,
  }) =>
      ChatOutboxEntry(
        id: id,
        uid: uid,
        channelId: channelId,
        channelType: channelType,
        kind: kind,
        timestamp: timestamp,
        streamSynced: streamSynced ?? this.streamSynced,
        firebaseSynced: firebaseSynced ?? this.firebaseSynced,
        text: text,
        parentId: parentId,
        fileName: fileName,
        mimeType: mimeType,
        mediaType: mediaType,
        caption: caption,
        localFilePath: localFilePath,
        localThumbnailPath: localThumbnailPath,
        uploadedMediaUrl: uploadedMediaUrl ?? this.uploadedMediaUrl,
        uploadedThumbnailUrl: uploadedThumbnailUrl ?? this.uploadedThumbnailUrl,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'uid': uid,
        'channelId': channelId,
        'channelType': channelType,
        'kind': kind,
        'timestamp': timestamp,
        'streamSynced': streamSynced,
        'firebaseSynced': firebaseSynced,
        'text': text,
        'parentId': parentId,
        'fileName': fileName,
        'mimeType': mimeType,
        'mediaType': mediaType,
        'caption': caption,
        'localFilePath': localFilePath,
        'localThumbnailPath': localThumbnailPath,
        'uploadedMediaUrl': uploadedMediaUrl,
        'uploadedThumbnailUrl': uploadedThumbnailUrl,
      };

  factory ChatOutboxEntry.fromJson(Map<String, Object?> json) =>
      ChatOutboxEntry(
        id: json['id'] as String,
        uid: json['uid'] as String,
        channelId: json['channelId'] as String,
        channelType: json['channelType'] as String? ?? 'channel',
        kind: json['kind'] as String,
        timestamp: json['timestamp'] as int,
        streamSynced: json['streamSynced'] == true,
        firebaseSynced: json['firebaseSynced'] == true,
        text: json['text'] as String? ?? '',
        parentId: json['parentId'] as String?,
        fileName: json['fileName'] as String? ?? '',
        mimeType: json['mimeType'] as String? ?? '',
        mediaType: json['mediaType'] as String? ?? '',
        caption: json['caption'] as String? ?? '',
        localFilePath: json['localFilePath'] as String?,
        localThumbnailPath: json['localThumbnailPath'] as String?,
        uploadedMediaUrl: json['uploadedMediaUrl'] as String?,
        uploadedThumbnailUrl: json['uploadedThumbnailUrl'] as String?,
      );
}

/// Persists pending messages and original attachments in application-support
/// storage. It never deletes originals after an upload or a single-server ack.
class ChatOutboxStore {
  ChatOutboxStore({Directory? directory}) : _providedDirectory = directory;

  final Directory? _providedDirectory;
  static final Random _random = Random.secure();
  static final StreamController<ChatOutboxEntry> _changes =
      StreamController<ChatOutboxEntry>.broadcast();

  Future<Directory> _directory() async {
    final base = _providedDirectory ?? await getApplicationSupportDirectory();
    final directory =
        Directory('${base.path}${Platform.pathSeparator}chat_outbox');
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  String _newId() {
    const alphabet =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-';
    return List.generate(24, (_) => alphabet[_random.nextInt(alphabet.length)])
        .join();
  }

  String _safeSegment(String value) {
    final safe = value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    if (safe.isEmpty) throw ArgumentError('Identificador vacío.');
    return safe;
  }

  Future<File> _entryFile(String uid, String id) async {
    final directory = await _directory();
    return File(
      '${directory.path}${Platform.pathSeparator}${_safeSegment(uid)}_${_safeSegment(id)}.json',
    );
  }

  Future<void> _save(ChatOutboxEntry entry) async {
    final file = await _entryFile(entry.uid, entry.id);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(entry.toJson()), flush: true);
    // rename is atomic on the Android/iOS filesystems when source and target
    // are in the same directory. Do not delete the old record first.
    await temp.rename(file.path);
    _changes.add(entry);
  }

  /// Emits the durable acknowledgement state for one message, including its
  /// final fully-synced state after it leaves [pendingFor].
  Stream<ChatOutboxEntry?> watchEntry({
    required String uid,
    required String id,
  }) {
    late StreamSubscription<ChatOutboxEntry> subscription;
    late final StreamController<ChatOutboxEntry?> controller;
    controller = StreamController<ChatOutboxEntry?>(
      onListen: () {
        subscription = _changes.stream
            .where((entry) => entry.uid == uid && entry.id == id)
            .listen(controller.add, onError: controller.addError);
        get(uid: uid, id: id).then((entry) {
          if (!controller.isClosed) controller.add(entry);
        }, onError: controller.addError);
      },
      onCancel: () => subscription.cancel(),
    );
    return controller.stream;
  }

  Future<ChatOutboxEntry> enqueueText({
    required String uid,
    required String channelId,
    String channelType = 'channel',
    required String text,
    String? parentId,
    int? timestamp,
  }) async {
    final normalized = text.trim();
    if (uid.trim().isEmpty || channelId.trim().isEmpty || normalized.isEmpty) {
      throw ArgumentError('El usuario, canal y mensaje son obligatorios.');
    }
    final entry = ChatOutboxEntry(
      id: _newId(),
      uid: uid,
      channelId: channelId,
      channelType: channelType,
      kind: 'text',
      text: normalized,
      parentId: parentId?.trim(),
      timestamp: timestamp ?? DateTime.now().millisecondsSinceEpoch,
      streamSynced: false,
      firebaseSynced: false,
    );
    await _save(entry);
    return entry;
  }

  Future<ChatOutboxEntry> enqueueAttachment({
    required String uid,
    required String channelId,
    String channelType = 'channel',
    required String filePath,
    required String fileName,
    required String mimeType,
    required String mediaType,
    String? thumbnailPath,
    required String caption,
    int? timestamp,
  }) async {
    if (uid.trim().isEmpty || channelId.trim().isEmpty) {
      throw ArgumentError('El usuario y el canal son obligatorios.');
    }
    if (!const {'image', 'video', 'gif', 'audio', 'document'}.contains(mediaType)) {
      throw ArgumentError.value(mediaType, 'mediaType', 'Tipo de archivo no admitido.');
    }
    final normalizedMime = mimeType.trim().toLowerCase();
    if (normalizedMime.isEmpty ||
        (mediaType == 'image' && !normalizedMime.startsWith('image/')) ||
        (mediaType == 'video' && !normalizedMime.startsWith('video/')) ||
        (mediaType == 'gif' && normalizedMime != 'image/gif') ||
        (mediaType == 'audio' && !const {'audio/ogg', 'audio/opus', 'audio/mp4'}.contains(normalizedMime))) {
      throw ArgumentError('El MIME no corresponde al tipo de adjunto.');
    }
    if (fileName.trim().isEmpty) {
      throw ArgumentError('El nombre del archivo es obligatorio.');
    }
    if (mediaType == 'video' && (thumbnailPath == null || thumbnailPath.isEmpty)) {
      throw ArgumentError('El video necesita una miniatura.');
    }

    final source = File(filePath);
    if (!await source.exists()) {
      throw ArgumentError('El archivo original no existe.');
    }
    final sourceBytes = await source.length();
    if (sourceBytes <= 0 || sourceBytes > maxChatOutboxAttachmentBytes) {
      throw FormatException('El archivo debe tener entre 1 byte y 50 MiB.');
    }

    final id = _newId();
    final directory = await _directory();
    final mediaDirectory = Directory(
      '${directory.path}${Platform.pathSeparator}media${Platform.pathSeparator}${_safeSegment(uid)}',
    );
    await mediaDirectory.create(recursive: true);
    final extensionMatch = RegExp(r'\.[A-Za-z0-9]{1,10}$').firstMatch(fileName);
    final extension = extensionMatch?.group(0) ?? '';
    final storedFile = File(
      '${mediaDirectory.path}${Platform.pathSeparator}$id$extension',
    );
    File? storedThumbnail;

    try {
      await source.copy(storedFile.path);
      if (thumbnailPath != null && thumbnailPath.isNotEmpty) {
        final thumbnail = File(thumbnailPath);
        if (!await thumbnail.exists() || await thumbnail.length() == 0) {
          throw ArgumentError('La miniatura original no existe o está vacía.');
        }
        storedThumbnail = File(
          '${mediaDirectory.path}${Platform.pathSeparator}$id-thumb.jpg',
        );
        await thumbnail.copy(storedThumbnail.path);
      }
      final entry = ChatOutboxEntry(
        id: id,
        uid: uid,
        channelId: channelId,
        channelType: channelType,
        kind: 'attachment',
        timestamp: timestamp ?? DateTime.now().millisecondsSinceEpoch,
        streamSynced: false,
        firebaseSynced: false,
        fileName: fileName,
        mimeType: normalizedMime,
        mediaType: mediaType,
        caption: caption,
        localFilePath: storedFile.path,
        localThumbnailPath: storedThumbnail?.path,
      );
      await _save(entry);
      return entry;
    } catch (_) {
      if (await storedFile.exists()) await storedFile.delete();
      if (storedThumbnail != null && await storedThumbnail.exists()) {
        await storedThumbnail.delete();
      }
      rethrow;
    }
  }

  Future<void> saveUploadedMedia({
    required String uid,
    required String id,
    required String mediaUrl,
    String? thumbnailUrl,
  }) async {
    if (mediaUrl.trim().isEmpty) {
      throw ArgumentError.value(mediaUrl, 'mediaUrl');
    }
    final entry = await get(uid: uid, id: id);
    if (entry == null) throw StateError('El mensaje pendiente ya no existe.');
    await _save(entry.copyWith(
      uploadedMediaUrl: mediaUrl,
      uploadedThumbnailUrl: thumbnailUrl,
    ));
  }

  Future<void> markSynced({
    required String uid,
    required String id,
    required String destination,
  }) async {
    if (destination != 'stream' && destination != 'firebase') {
      throw ArgumentError.value(destination, 'destination');
    }
    final entry = await get(uid: uid, id: id);
    if (entry == null) throw StateError('El mensaje pendiente ya no existe.');
    await _save(entry.copyWith(
      streamSynced: destination == 'stream' ? true : entry.streamSynced,
      firebaseSynced: destination == 'firebase' ? true : entry.firebaseSynced,
    ));
  }

  Future<ChatOutboxEntry?> get({
    required String uid,
    required String id,
  }) async {
    final file = await _entryFile(uid, id);
    if (!await file.exists()) return null;
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map) {
      throw const FormatException('Registro local inválido.');
    }
    final entry = ChatOutboxEntry.fromJson(Map<String, Object?>.from(decoded));
    if (entry.uid != uid || entry.id != id) {
      throw const FormatException('El registro local no coincide con su propietario.');
    }
    return entry;
  }

  Future<List<ChatOutboxEntry>> pendingFor(String uid) async {
    final directory = await _directory();
    final prefix = '${_safeSegment(uid)}_';
    final entries = <ChatOutboxEntry>[];
    await for (final entity in directory.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      final name = entity.uri.pathSegments.last;
      if (!name.startsWith(prefix)) continue;
      final decoded = jsonDecode(await entity.readAsString());
      if (decoded is! Map) continue;
      final entry = ChatOutboxEntry.fromJson(Map<String, Object?>.from(decoded));
      if (entry.uid == uid && !entry.fullySynced) entries.add(entry);
    }
    entries.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return entries;
  }
}

