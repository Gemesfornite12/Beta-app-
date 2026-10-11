import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the platform share/save workflow for a generated document.
///
/// The temporary file is only a hand-off to the native share sheet. The user
/// chooses an app or a visible destination (for example, Files on iOS or a
/// storage provider on Android); this class does not claim the file was saved
/// to a user-visible location itself.
typedef DocumentShareAction = Future<void> Function(
  File file,
  String title,
  Rect? sharePositionOrigin,
);

typedef DocumentSaveAction = Future<Map<Object?, Object?>?> Function(
  String filename,
  String content,
);

class DocumentSaveOutcome {
  const DocumentSaveOutcome({required this.saved, required this.destination});

  final bool saved;

  /// `downloads` on Android 10+, `selected_location` on older Android, or
  /// `files` when the user exports through the iOS Files document picker.
  final String destination;
}

class TextDocumentExportService {
  TextDocumentExportService({
    Future<Directory> Function()? temporaryDirectoryProvider,
    DocumentShareAction? shareAction,
    DocumentSaveAction? saveAction,
  })  : _temporaryDirectoryProvider =
            temporaryDirectoryProvider ?? getTemporaryDirectory,
        _shareAction = shareAction ?? _shareWithPlatform,
        _saveAction = saveAction ?? _saveWithPlatform;

  static const MethodChannel _saveChannel =
      MethodChannel('com.omnistudio/document_export');

  final Future<Directory> Function() _temporaryDirectoryProvider;
  final DocumentShareAction _shareAction;
  final DocumentSaveAction _saveAction;

  /// Creates a UTF-8 `.txt` attachment and invokes the native share sheet.
  ///
  /// The generated file remains in the app's temporary directory for the OS
  /// share target to consume. The target app is responsible for any user-chosen
  /// copy, such as saving it into Files or Downloads.
  Future<File> createAndShare({
    required String title,
    required String content,
    Rect? sharePositionOrigin,
  }) async {
    final normalizedTitle = _normalizedTitle(title);
    final directory = await _temporaryDirectoryProvider();
    final exportDirectory =
        Directory('${directory.path}${Platform.pathSeparator}omnistudio_exports');
    await exportDirectory.create(recursive: true);

    final file = File(
      '${exportDirectory.path}${Platform.pathSeparator}${_safeFilenameStem(normalizedTitle)}.txt',
    );
    await file.writeAsString(content, encoding: const Utf8Encoder(), flush: true);
    await _shareAction(file, normalizedTitle, sharePositionOrigin);
    return file;
  }

  /// Saves the TXT through the platform's public save flow rather than sharing
  /// a temporary attachment. Android 10+ writes to the public Downloads
  /// collection using MediaStore; older Android launches the system document
  /// picker so the user can choose Downloads. iOS opens the Files export picker.
  Future<DocumentSaveOutcome> saveToDevice({
    required String title,
    required String content,
  }) async {
    final normalizedTitle = _normalizedTitle(title);
    final response = await _saveAction(
      '${_safeFilenameStem(normalizedTitle)}.txt',
      content,
    );
    final status = response?['status'];
    if (status == 'cancelled') {
      return DocumentSaveOutcome(
        saved: false,
        destination: (response?['destination'] as String?) ?? 'unknown',
      );
    }
    if (status != 'saved') {
      throw PlatformException(
        code: 'document_save_failed',
        message: 'The native document save flow did not confirm a saved file.',
      );
    }
    return DocumentSaveOutcome(
      saved: true,
      destination: (response?['destination'] as String?) ?? 'unknown',
    );
  }

  static String _normalizedTitle(String title) {
    final normalized = title.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(title, 'title', 'A document title is required.');
    }
    return normalized;
  }

  static String _safeFilenameStem(String title) {
    final safe = title
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '-')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'^\.+|\.+$'), '');
    return safe.isEmpty ? 'documento' : safe;
  }

  static Future<Map<Object?, Object?>?> _saveWithPlatform(
    String filename,
    String content,
  ) =>
      _saveChannel.invokeMapMethod<Object?, Object?>(
        'saveTextDocument',
        <String, Object?>{'filename': filename, 'content': content},
      );

  static Future<void> _shareWithPlatform(
    File file,
    String title,
    Rect? sharePositionOrigin,
  ) async {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          XFile(
            file.path,
            mimeType: 'text/plain',
            name: '${_safeFilenameStem(title)}.txt',
          ),
        ],
        subject: title,
        text: title,
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }
}
