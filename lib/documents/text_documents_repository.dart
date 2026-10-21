import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class TextDocument {
  const TextDocument({
    required this.id,
    required this.title,
    required this.content,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String content;
  final DateTime updatedAt;
}

abstract interface class TextDocumentsRepository {
  Future<List<TextDocument>> listDocuments();
  Future<TextDocument?> getDocument(String id);
  Future<TextDocument> saveDocument({
    String? id,
    required String title,
    required String content,
  });
}

/// Stores UTF-8 TXT files in an app-owned directory on this device only.
/// No account, Firebase, or network service is used by this repository.
class LocalTextDocumentsRepository implements TextDocumentsRepository {
  LocalTextDocumentsRepository({
    Future<Directory> Function()? documentsDirectoryProvider,
  }) : _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documentsDirectoryProvider;
  int _idCounter = 0;

  static final RegExp _validId = RegExp(r'^\d+(?:_\d+)?$');

  Future<Directory> _directory() async {
    final applicationDirectory = await _documentsDirectoryProvider();
    final directory = Directory(
      '${applicationDirectory.path}${Platform.pathSeparator}omnistudio_documents',
    );
    await directory.create(recursive: true);
    return directory;
  }

  @override
  Future<List<TextDocument>> listDocuments() async {
    final directory = await _directory();
    final documents = <TextDocument>[];
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final id = _idFromPath(entry.path);
      if (id == null) continue;
      final document = await _readDocument(entry, id);
      if (document != null) documents.add(document);
    }
    documents.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return documents;
  }

  @override
  Future<TextDocument?> getDocument(String id) async {
    _validateId(id);
    final directory = await _directory();
    final file = _textFile(directory, id);
    if (!await file.exists()) return null;
    return _readDocument(file, id);
  }

  @override
  Future<TextDocument> saveDocument({
    String? id,
    required String title,
    required String content,
  }) async {
    final normalizedTitle = title.trim();
    if (normalizedTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'A document title is required.');
    }

    final directory = await _directory();
    final documentId = id == null ? await _newId(directory) : _validateId(id);
    final file = _textFile(directory, documentId);
    final metadataFile = _metadataFile(directory, documentId);

    // The document file is plain UTF-8 text. Its sidecar stores only the title,
    // so document contents remain ordinary .txt files users can export.
    await _writeAtomically(file, content);
    await _writeAtomically(
      metadataFile,
      jsonEncode(<String, Object?>{'title': normalizedTitle}),
    );

    return TextDocument(
      id: documentId,
      title: normalizedTitle,
      content: content,
      updatedAt: await file.lastModified(),
    );
  }

  Future<String> _newId(Directory directory) async {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    var id = '$timestamp';
    while (await _textFile(directory, id).exists()) {
      id = '${timestamp}_${_idCounter++}';
    }
    return id;
  }

  String _validateId(String id) {
    if (!_validId.hasMatch(id)) {
      throw ArgumentError.value(id, 'id', 'Invalid local document identifier.');
    }
    return id;
  }

  String? _idFromPath(String path) {
    final name = path.split(Platform.pathSeparator).last;
    final match = RegExp(r'^doc_(\d+(?:_\d+)?)\.txt$').firstMatch(name);
    return match?.group(1);
  }

  File _textFile(Directory directory, String id) =>
      File('${directory.path}${Platform.pathSeparator}doc_$id.txt');

  File _metadataFile(Directory directory, String id) =>
      File('${directory.path}${Platform.pathSeparator}doc_$id.meta.json');

  Future<TextDocument?> _readDocument(File file, String id) async {
    try {
      final content = await file.readAsString(encoding: utf8);
      var title = 'Documento';
      final metadata = _metadataFile(file.parent, id);
      if (await metadata.exists()) {
        try {
          final decoded = jsonDecode(await metadata.readAsString());
          if (decoded is Map<String, dynamic> && decoded['title'] is String) {
            final candidate = (decoded['title'] as String).trim();
            if (candidate.isNotEmpty) title = candidate;
          }
        } on FormatException {
          // Keep a usable fallback title if a sidecar was interrupted or edited.
        }
      }
      return TextDocument(
        id: id,
        title: title,
        content: content,
        updatedAt: await file.lastModified(),
      );
    } on FileSystemException {
      // Ignore files that become unavailable during a directory scan.
      return null;
    }
  }

  Future<void> _writeAtomically(File destination, String contents) async {
    final temporary = File(
      '${destination.path}.tmp-${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      await temporary.writeAsString(contents, encoding: utf8, flush: true);
      await temporary.rename(destination.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}
