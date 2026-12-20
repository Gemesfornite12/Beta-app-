import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

import 'gif_file_validation.dart';

class LocalChatAttachment {
  const LocalChatAttachment({
    required this.filePath,
    required this.fileName,
    required this.mimeType,
    required this.mediaType,
    this.thumbnailPath,
    this.temporaryDirectoryPath,
  });

  final String filePath;
  final String fileName;
  final String mimeType;
  final String mediaType;
  final String? thumbnailPath;
  final String? temporaryDirectoryPath;

  String get previewPath => thumbnailPath ?? filePath;
}

abstract interface class ChatAttachmentPicker {
  Future<LocalChatAttachment?> pickImage();
  Future<LocalChatAttachment?> pickGif();
  Future<LocalChatAttachment?> pickVideo();
  Future<LocalChatAttachment?> pickFile();
  Future<void> deleteTemporaryPreview(LocalChatAttachment attachment);
}

/// Opens the platform gallery and creates an actual frame thumbnail for each video.
/// It never substitutes a generic icon/image if thumbnail extraction fails.
class DeviceChatAttachmentPicker implements ChatAttachmentPicker {
  DeviceChatAttachmentPicker({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<LocalChatAttachment?> pickImage() async {
    final file = await _picker.pickImage(source: ImageSource.gallery);
    if (file == null) return null;
    final mimeType = file.mimeType ?? lookupMimeType(file.name) ?? 'image/jpeg';
    final normalizedMime = mimeType.split(';').first.trim().toLowerCase();
    if (!normalizedMime.startsWith('image/')) {
      throw const FormatException('Selecciona una foto o un GIF.');
    }
    final isGif = normalizedMime == 'image/gif' ||
        file.name.toLowerCase().endsWith('.gif');
    if (isGif && normalizedMime != 'image/gif') {
      throw const FormatException('El GIF seleccionado no tiene un tipo image/gif válido.');
    }
    return LocalChatAttachment(
      filePath: file.path,
      fileName: file.name,
      mimeType: normalizedMime,
      mediaType: isGif ? 'gif' : 'image',
    );
  }

  /// Selects a GIF as a file and verifies its actual header before preserving
  /// and uploading the original bytes. The extension alone is not trusted.
  @override
  Future<LocalChatAttachment?> pickGif() async {
    final selected = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['gif'],
      allowMultiple: false,
    );
    if (selected.isEmpty) return null;
    final file = selected.single;
    if (!file.name.toLowerCase().endsWith('.gif')) {
      throw const FormatException('Selecciona un archivo GIF.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.length < 6) {
      throw const FormatException('El archivo GIF está vacío o incompleto.');
    }
    if (!hasValidGifSignature(bytes.take(6).toList())) {
      throw const FormatException('El archivo no contiene una cabecera GIF válida.');
    }
    final temporaryDirectory = Directory(
      '${Directory.systemTemp.path}/omni_chat_gif_${DateTime.now().microsecondsSinceEpoch}',
    );
    await temporaryDirectory.create(recursive: true);
    final localFile = File('${temporaryDirectory.path}/${file.name}');
    try {
      await localFile.writeAsBytes(bytes, flush: true);
    } catch (_) {
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
      rethrow;
    }
    return LocalChatAttachment(
      filePath: localFile.path,
      fileName: file.name,
      mimeType: 'image/gif',
      mediaType: 'gif',
      temporaryDirectoryPath: temporaryDirectory.path,
    );
  }

  @override
  Future<LocalChatAttachment?> pickVideo() async {
    final file = await _picker.pickVideo(source: ImageSource.gallery);
    if (file == null) return null;
    final mimeType = file.mimeType ?? lookupMimeType(file.name) ?? 'video/mp4';
    if (!mimeType.toLowerCase().startsWith('video/')) {
      throw const FormatException('Selecciona un archivo de video.');
    }
    final previewDirectory = Directory(
      '${Directory.systemTemp.path}/omni_chat_video_${DateTime.now().microsecondsSinceEpoch}',
    );
    await previewDirectory.create(recursive: true);
    String? generatedPath;
    try {
      generatedPath = await VideoThumbnail.thumbnailFile(
        video: file.path,
        thumbnailPath: previewDirectory.path,
        imageFormat: ImageFormat.JPEG,
        maxWidth: 720,
        quality: 88,
      ).timeout(const Duration(seconds: 20));
    } catch (_) {
      if (await previewDirectory.exists()) await previewDirectory.delete(recursive: true);
      rethrow;
    }
    if (generatedPath == null || generatedPath.isEmpty || !await File(generatedPath).exists()) {
      if (await previewDirectory.exists()) await previewDirectory.delete(recursive: true);
      throw StateError('No se pudo crear una miniatura real del video.');
    }
    return LocalChatAttachment(
      filePath: file.path,
      fileName: file.name,
      mimeType: mimeType,
      mediaType: 'video',
      thumbnailPath: generatedPath,
    );
  }

  @override
  Future<LocalChatAttachment?> pickFile() async {
    final selected = await FilePicker.pickFiles(type: FileType.any);
    if (selected == null || selected.files.isEmpty) return null;
    final file = selected.files.single;
    final safeName = file.name.split(RegExp(r'[/\\\\]')).last.trim();
    if (safeName.isEmpty) {
      throw const FormatException('El archivo no tiene un nombre válido.');
    }
    final mimeType = (file.mimeType ?? lookupMimeType(safeName) ?? '')
        .split(';')
        .first
        .trim()
        .toLowerCase();
    const supportedDocuments = {
      'application/pdf',
      'application/msword',
      'application/rtf',
      'application/json',
      'application/zip',
      'application/vnd.ms-excel',
      'application/vnd.ms-powerpoint',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'text/plain',
      'text/csv',
    };
    if (!supportedDocuments.contains(mimeType)) {
      throw const FormatException(
        'Tipo de documento no admitido. Usa PDF, Office, TXT, CSV, JSON o ZIP.',
      );
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > 50 * 1024 * 1024) {
      throw const FormatException('El documento debe pesar entre 1 byte y 50 MiB.');
    }
    final temporaryDirectory = Directory(
      '${Directory.systemTemp.path}/omni_chat_document_${DateTime.now().microsecondsSinceEpoch}',
    );
    await temporaryDirectory.create(recursive: true);
    final localFile = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}$safeName',
    );
    try {
      await localFile.writeAsBytes(bytes, flush: true);
    } catch (_) {
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
      rethrow;
    }
    return LocalChatAttachment(
      filePath: localFile.path,
      fileName: safeName,
      mimeType: mimeType,
      mediaType: 'document',
      temporaryDirectoryPath: temporaryDirectory.path,
    );
  }

  @override
  Future<void> deleteTemporaryPreview(LocalChatAttachment attachment) async {
    final temporaryDirectoryPath = attachment.temporaryDirectoryPath;
    if (temporaryDirectoryPath != null) {
      try {
        final directory = Directory(temporaryDirectoryPath);
        if (await directory.exists()) await directory.delete(recursive: true);
      } on FileSystemException {
        // The OS may already have cleared the temporary directory.
      }
      return;
    }
    final previewPath = attachment.thumbnailPath;
    if (previewPath == null) return;
    try {
      final previewFile = File(previewPath);
      final directory = previewFile.parent;
      await previewFile.delete();
      if (directory.path.contains('/omni_chat_video_') && await directory.exists()) {
        await directory.delete(recursive: true);
      }
    } on FileSystemException {
      // The OS may already have cleared the temporary file.
    }
  }
}
