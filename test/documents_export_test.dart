import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/documents/documents_screen.dart';
import 'package:omnistudio_flutter_prototype/documents/text_document_export.dart';

void main() {
  late Directory temporaryDirectory;
  File? sharedFile;
  String? sharedTitle;
  Rect? shareOrigin;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp('omnistudio-documents-');
    sharedFile = null;
    sharedTitle = null;
    shareOrigin = null;
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  TextDocumentExportService exporter() => TextDocumentExportService(
        temporaryDirectoryProvider: () async => temporaryDirectory,
        shareAction: (file, title, origin) async {
          sharedFile = file;
          sharedTitle = title;
          shareOrigin = origin;
        },
      );

  test('writes UTF-8 TXT and hands the file to the selected platform share flow', () async {
    final origin = const Rect.fromLTWH(1, 2, 30, 40);
    final file = await exporter().createAndShare(
      title: 'Notas / viaje',
      content: 'Hola, Costa Rica — café ☕',
      sharePositionOrigin: origin,
    );

    expect(file.path, endsWith('Notas_-_viaje.txt'));
    expect(await file.readAsString(), 'Hola, Costa Rica — café ☕');
    expect(sharedFile, file);
    expect(sharedTitle, 'Notas / viaje');
    expect(shareOrigin, origin);
  });

  test('rejects an empty title before creating a file', () async {
    await expectLater(
      exporter().createAndShare(title: '   ', content: 'contenido'),
      throwsArgumentError,
    );
    expect(sharedFile, isNull);
    expect(temporaryDirectory.listSync(), isEmpty);
  });

  testWidgets('documents screen prepares and exports the entered TXT', (tester) async {
    await tester.pumpWidget(MaterialApp(home: DocumentsScreen(exporter: exporter())));

    await tester.enterText(find.byKey(const ValueKey('document-title')), 'Apuntes');
    await tester.enterText(find.byKey(const ValueKey('document-content')), 'Primera línea');
    await tester.tap(find.byKey(const ValueKey('export-document-txt')));
    await tester.pumpAndSettle();

    expect(sharedFile, isNotNull);
    expect(sharedTitle, 'Apuntes');
    expect(await sharedFile!.readAsString(), 'Primera línea');
    expect(find.textContaining('Elige un destino'), findsOneWidget);
  });
}
