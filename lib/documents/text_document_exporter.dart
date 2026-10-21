import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

abstract interface class TextDocumentExporter {
  Future<void> share({
    required String title,
    required String content,
    Rect? sharePositionOrigin,
  });
}

/// Prepares a temporary UTF-8 TXT attachment and opens the native share sheet.
/// The user chooses a destination (for example Files on iOS or a Downloads
/// provider on Android); a successful share-sheet launch is not a save receipt.
class PlatformTextDocumentExporter implements TextDocumentExporter {
  PlatformTextDocumentExporter({
    Future<Directory> Function()? temporaryDirectoryProvider,
    Future<void> Function({
      required File file,
      required String title,
      required Rect? sharePositionOrigin,
    })? shareAction,
  })  : _temporaryDirectoryProvider =
            temporaryDirectoryProvider ?? getTemporaryDirectory,
        _shareAction = shareAction ?? _shareWithPlatform;

  final Future<Directory> Function() _temporaryDirectoryProvider;
  final Future<void> Function({
    required File file,
    required String title,
    required Rect? sharePositionOrigin,
  }) _shareAction;

  @override
  Future<void> share({
    required String title,
    required String content,
    Rect? sharePositionOrigin,
  }) async {
    final normalizedTitle = title.trim();
    if (normalizedTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'A document title is required.');
    }

    final temporaryDirectory = await _temporaryDirectoryProvider();
    final exportDirectory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}omnistudio_exports',
    );
    await exportDirectory.create(recursive: true);

    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final file = File(
      '${exportDirectory.path}${Platform.pathSeparator}'
      '${_safeFilenameStem(normalizedTitle)}_$timestamp.txt',
    );
    await file.writeAsString(content, encoding: const Utf8Encoder(), flush: true);
    await _shareAction(
      file: file,
      title: normalizedTitle,
      sharePositionOrigin: sharePositionOrigin,
    );
  }

  static String _safeFilenameStem(String title) {
    final safe = title
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '-')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'^\.+|\.+$'), '');
    return safe.isEmpty ? 'documento' : safe;
  }

  static Future<void> _shareWithPlatform({
    required File file,
    required String title,
    required Rect? sharePositionOrigin,
  }) async {
    await Share.shareXFiles(
      [
        XFile(
          file.path,
          mimeType: 'text/plain',
          name: '${_safeFilenameStem(title)}.txt',
        ),
      ],
      subject: title,
      text: title,
      sharePositionOrigin: sharePositionOrigin,
    );
  }
}
