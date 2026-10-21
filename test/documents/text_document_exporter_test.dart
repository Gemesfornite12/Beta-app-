import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/documents/text_document_exporter.dart';

void main() {
  late Directory temporaryDirectory;
  File? sharedFile;
  String? sharedTitle;
  Rect? sharedOrigin;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp('omnistudio-export-');
    sharedFile = null;
    sharedTitle = null;
    sharedOrigin = null;
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  PlatformTextDocumentExporter exporter() => PlatformTextDocumentExporter(
        temporaryDirectoryProvider: () async => temporaryDirectory,
        shareAction: ({
          required File file,
          required String title,
          required Rect? sharePositionOrigin,
        }) async {
          sharedFile = file;
          sharedTitle = title;
          sharedOrigin = sharePositionOrigin;
        },
      );

  test('writes a UTF-8 TXT attachment and delegates destination choice to the OS', () async {
    const origin = Rect.fromLTWH(1, 2, 30, 40);
    await exporter().share(
      title: 'Notas / viaje',
      content: 'Heredia — café ☕',
      sharePositionOrigin: origin,
    );

    expect(sharedFile, isNotNull);
    expect(sharedFile!.path, matches(RegExp(r'.*Notas_-_viaje_\d+\.txt$')));
    expect(await sharedFile!.readAsString(), 'Heredia — café ☕');
    expect(sharedTitle, 'Notas / viaje');
    expect(sharedOrigin, origin);
  });

  test('rejects an empty title before creating or sharing a file', () async {
    await expectLater(
      exporter().share(title: '  ', content: 'content'),
      throwsArgumentError,
    );
    expect(sharedFile, isNull);
    final exportDirectory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}omnistudio_exports',
    );
    expect(await exportDirectory.exists(), isFalse);
  });
}
