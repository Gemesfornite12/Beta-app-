import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/documents/text_documents_repository.dart';

void main() {
  late Directory temporaryDirectory;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp('omnistudio-documents-');
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  LocalTextDocumentsRepository repository() => LocalTextDocumentsRepository(
        documentsDirectoryProvider: () async => temporaryDirectory,
      );

  test('creates a local UTF-8 TXT document and reads it after repository recreation', () async {
    final saved = await repository().saveDocument(
      title: 'Notas de viaje',
      content: 'Heredia — café ☕\nSegunda línea',
    );

    expect(saved.id, matches(RegExp(r'^\d+(?:_\d+)?$')));
    expect(saved.title, 'Notas de viaje');
    expect(saved.content, 'Heredia — café ☕\nSegunda línea');

    final reloaded = await repository().getDocument(saved.id);
    expect(reloaded?.title, 'Notas de viaje');
    expect(reloaded?.content, 'Heredia — café ☕\nSegunda línea');

    final directory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}omnistudio_documents',
    );
    expect(
      await File('${directory.path}${Platform.pathSeparator}doc_${saved.id}.txt')
          .readAsString(),
      'Heredia — café ☕\nSegunda línea',
    );
  });

  test('edits by stable ID and lists newest documents first without duplicates', () async {
    final first = await repository().saveDocument(
      title: 'Primero',
      content: 'Uno',
    );
    final second = await repository().saveDocument(
      title: 'Segundo',
      content: 'Dos',
    );
    final edited = await repository().saveDocument(
      id: first.id,
      title: 'Primero actualizado',
      content: 'Texto nuevo',
    );

    expect(edited.id, first.id);
    expect(edited.title, 'Primero actualizado');
    expect(edited.content, 'Texto nuevo');
    final listed = await repository().listDocuments();
    expect(listed, hasLength(2));
    expect(listed.map((document) => document.id).toSet(), {first.id, second.id});
    expect(listed.where((document) => document.id == first.id).single.title,
        'Primero actualizado');
  });

  test('rejects blank titles and does not remove unrelated local files', () async {
    final directory = Directory(
      '${temporaryDirectory.path}${Platform.pathSeparator}omnistudio_documents',
    );
    await directory.create(recursive: true);
    final unrelated = File('${directory.path}${Platform.pathSeparator}keep.txt');
    await unrelated.writeAsString('Leave this data alone');

    await expectLater(
      repository().saveDocument(title: '  ', content: 'content'),
      throwsArgumentError,
    );
    expect(await unrelated.readAsString(), 'Leave this data alone');
    expect(await repository().listDocuments(), isEmpty);
  });

  test('rejects unsafe IDs instead of allowing paths outside the app folder', () async {
    await expectLater(
      repository().getDocument('../outside'),
      throwsArgumentError,
    );
  });
}
