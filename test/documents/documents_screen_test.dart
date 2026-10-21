import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/documents/documents_screen.dart';
import 'package:omnistudio_flutter_prototype/documents/text_document_exporter.dart';
import 'package:omnistudio_flutter_prototype/documents/text_documents_repository.dart';

class FakeTextDocumentsRepository implements TextDocumentsRepository {
  final List<TextDocument> documents = [];
  int _nextId = 1;

  @override
  Future<TextDocument?> getDocument(String id) async {
    for (final document in documents) {
      if (document.id == id) return document;
    }
    return null;
  }

  @override
  Future<List<TextDocument>> listDocuments() async => List.unmodifiable(documents);

  @override
  Future<TextDocument> saveDocument({
    String? id,
    required String title,
    required String content,
  }) async {
    final saved = TextDocument(
      id: id ?? '${_nextId++}',
      title: title.trim(),
      content: content,
      updatedAt: DateTime(2026, 10, _nextId),
    );
    final index = documents.indexWhere((document) => document.id == saved.id);
    if (index == -1) {
      documents.add(saved);
    } else {
      documents[index] = saved;
    }
    return saved;
  }
}

class FakeTextDocumentExporter implements TextDocumentExporter {
  final List<({String title, String content, Rect? origin})> exports = [];

  @override
  Future<void> share({
    required String title,
    required String content,
    Rect? sharePositionOrigin,
  }) async {
    exports.add((title: title, content: content, origin: sharePositionOrigin));
  }
}

Widget testApp({
  required FakeTextDocumentsRepository repository,
  required FakeTextDocumentExporter exporter,
}) => MaterialApp(
      home: Scaffold(
        body: DocumentsScreen(repository: repository, exporter: exporter),
      ),
    );

void main() {
  testWidgets('creates and edits app-local TXT documents, then exports a saved document',
      (tester) async {
    final repository = FakeTextDocumentsRepository();
    final exporter = FakeTextDocumentExporter();
    await tester.pumpWidget(testApp(repository: repository, exporter: exporter));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('new-text-document')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('document-title')), 'Apuntes');
    await tester.enterText(find.byKey(const ValueKey('document-content')), 'Primera línea');
    await tester.tap(find.byKey(const ValueKey('save-document-txt')));
    await tester.pumpAndSettle();

    expect(repository.documents, hasLength(1));
    expect(repository.documents.single.title, 'Apuntes');
    expect(repository.documents.single.content, 'Primera línea');
    expect(find.byKey(const ValueKey('document-item-1')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('document-item-1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('document-title')), 'Apuntes editados');
    await tester.enterText(find.byKey(const ValueKey('document-content')), 'Texto actualizado');
    await tester.tap(find.byKey(const ValueKey('save-document-txt')));
    await tester.pumpAndSettle();

    expect(repository.documents, hasLength(1));
    expect(repository.documents.single.title, 'Apuntes editados');
    expect(repository.documents.single.content, 'Texto actualizado');

    await tester.tap(find.byKey(const ValueKey('export-document-1')));
    await tester.pumpAndSettle();
    expect(exporter.exports, hasLength(1));
    expect(exporter.exports.single.title, 'Apuntes editados');
    expect(exporter.exports.single.content, 'Texto actualizado');
    expect(exporter.exports.single.origin, isNotNull);
  });

  testWidgets('does not save a document without a title', (tester) async {
    final repository = FakeTextDocumentsRepository();
    await tester.pumpWidget(
      testApp(
        repository: repository,
        exporter: FakeTextDocumentExporter(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-text-document')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('document-content')), 'Some text');
    await tester.tap(find.byKey(const ValueKey('save-document-txt')));
    await tester.pumpAndSettle();

    expect(repository.documents, isEmpty);
    expect(find.text('Escribe un nombre para el documento.'), findsOneWidget);
  });
}
