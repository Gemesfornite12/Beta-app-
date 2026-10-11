import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/documents/documents_screen.dart';
import 'package:omnistudio_flutter_prototype/documents/text_document_export.dart';

void main() {
  late Directory temporaryDirectory;
  File? sharedFile;
  String? sharedTitle;
  Rect? shareOrigin;
  String? savedFilename;
  String? savedContent;
  String? screenShareTitle;
  String? screenShareContent;
  Rect? screenShareOrigin;
  String saveDestination = 'downloads';

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp('omnistudio-documents-');
    sharedFile = null;
    sharedTitle = null;
    shareOrigin = null;
    savedFilename = null;
    savedContent = null;
    screenShareTitle = null;
    screenShareContent = null;
    screenShareOrigin = null;
    saveDestination = 'downloads';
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
        saveAction: (filename, content) async {
          savedFilename = filename;
          savedContent = content;
          return <Object?, Object?>{
            'status': 'saved',
            'destination': saveDestination,
          };
        },
      );

  test('writes UTF-8 TXT and hands the file to the selected platform share flow', () async {
    const origin = Rect.fromLTWH(1, 2, 30, 40);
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

  test('sends sanitized UTF-8 document data to the native save action', () async {
    final outcome = await exporter().saveToDevice(
      title: 'Notas / viaje',
      content: 'Hola — café ☕',
    );

    expect(savedFilename, 'Notas_-_viaje.txt');
    expect(savedContent, 'Hola — café ☕');
    expect(outcome.saved, isTrue);
    expect(outcome.destination, 'downloads');
  });

  test('reports native save cancellation without claiming a file was saved', () async {
    final service = TextDocumentExportService(
      saveAction: (filename, content) async => <Object?, Object?>{
        'status': 'cancelled',
        'destination': 'selected_location',
      },
    );

    final outcome = await service.saveToDevice(title: 'Notas', content: 'Texto');

    expect(outcome.saved, isFalse);
    expect(outcome.destination, 'selected_location');
  });

  test('rejects an empty title before sharing or saving', () async {
    final service = exporter();
    await expectLater(
      service.createAndShare(title: '   ', content: 'contenido'),
      throwsArgumentError,
    );
    await expectLater(
      service.saveToDevice(title: '   ', content: 'contenido'),
      throwsArgumentError,
    );
    expect(sharedFile, isNull);
    expect(savedFilename, isNull);
    expect(temporaryDirectory.listSync(), isEmpty);
  });

  testWidgets('documents screen offers direct save and keeps the share option', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DocumentsScreen(
            exporter: exporter(),
            shareAction: ({
              required String title,
              required String content,
              required Rect? sharePositionOrigin,
            }) async {
              screenShareTitle = title;
              screenShareContent = content;
              screenShareOrigin = sharePositionOrigin;
            },
          ),
        ),
      ),
    );

    await tester.enterText(find.byKey(const ValueKey('document-title')), 'Apuntes');
    await tester.enterText(find.byKey(const ValueKey('document-content')), 'Primera línea');
    await tester.tap(find.byKey(const ValueKey('save-document-txt')));
    await tester.pumpAndSettle();

    expect(savedFilename, 'Apuntes.txt');
    expect(savedContent, 'Primera línea');
    expect(find.text('TXT guardado en Descargas.'), findsOneWidget);
    expect(find.byKey(const ValueKey('export-document-txt')), findsOneWidget);

    // Dismiss the save confirmation first so the share guidance is not queued
    // behind its still-visible snackbar.
    ScaffoldMessenger.of(tester.element(find.byType(DocumentsScreen)))
        .hideCurrentSnackBar();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('export-document-txt')));
    // The injected action completes synchronously; advance only through the
    // snackbar entrance animation instead of settling platform/file I/O.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(screenShareTitle, 'Apuntes');
    expect(screenShareContent, 'Primera línea');
    expect(screenShareOrigin, isNotNull);
    expect(find.textContaining('Elige un destino'), findsOneWidget);
  });

  testWidgets('Android legacy-picker outcome is not described as an automatic Downloads save',
      (tester) async {
    saveDestination = 'selected_location';
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: DocumentsScreen(exporter: exporter()))),
    );

    await tester.tap(find.byKey(const ValueKey('save-document-txt')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Elige Descargas si quieres guardarlo allí.'),
      findsOneWidget,
    );
  });
}

