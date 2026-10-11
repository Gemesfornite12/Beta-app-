import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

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

class TextDocumentExportService {
  TextDocumentExportService({
    Future<Directory> Function()? temporaryDirectoryProvider,
    DocumentShareAction? shareAction,
  })  : _temporaryDirectoryProvider =
            temporaryDirectoryProvider ?? getTemporaryDirectory,
        _shareAction = shareAction ?? _shareWithPlatform;

  final Future<Directory> Function() _temporaryDirectoryProvider;
  final DocumentShareAction _shareAction;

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
    final normalizedTitle = title.trim();
    if (normalizedTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'A document title is required.');
    }

    final directory = await _temporaryDirectoryProvider();
    final exportDirectory = Directory('${directory.path}${Platform.pathSeparator}omnistudio_exports');
    await exportDirectory.create(recursive: true);

    final stem = _safeFilenameStem(normalizedTitle);
    final file = File('${exportDirectory.path}${Platform.pathSeparator}$stem.txt');
    await file.writeAsString(content, encoding: const Utf8Encoder(), flush: true);
    await _shareAction(file, normalizedTitle, sharePositionOrigin);
    return file;
  }

  static String _safeFilenameStem(String title) {
    final safe = title
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '-')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'^\.+|\.+$'), '');
    return safe.isEmpty ? 'documento' : safe;
  }

  static Future<void> _shareWithPlatform(
    File file,
    String title,
    Rect? sharePositionOrigin,
  ) async {
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/plain', name: '${_safeFilenameStem(title)}.txt')],
      subject: title,
      text: title,
      sharePositionOrigin: sharePositionOrigin,
    );
  }
}
