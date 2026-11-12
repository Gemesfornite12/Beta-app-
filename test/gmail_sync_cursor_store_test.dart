import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omnistudio_flutter_prototype/sara/gmail_sync_cursor_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('persists a Gmail history cursor across store instances', () async {
    final firstStore = GmailSyncCursorStore();
    final checkedAt = DateTime.utc(2026, 11, 12, 1, 0);
    await firstStore.write('firebase-user-a', historyId: 'history-123', checkedAt: checkedAt);

    final reopenedStore = GmailSyncCursorStore();
    final cursor = await reopenedStore.read('firebase-user-a');

    expect(cursor, isNotNull);
    expect(cursor!.historyId, 'history-123');
    expect(cursor.checkedAt.toUtc(), checkedAt);
  });

  test('keeps Gmail cursors isolated by Firebase user', () async {
    final store = GmailSyncCursorStore();
    await store.write('user-a', historyId: 'cursor-a', checkedAt: DateTime.utc(2026));
    await store.write('user-b', historyId: 'cursor-b', checkedAt: DateTime.utc(2026));

    expect((await store.read('user-a'))!.historyId, 'cursor-a');
    expect((await store.read('user-b'))!.historyId, 'cursor-b');
  });

  test('returns null for an absent or malformed cursor', () async {
    final store = GmailSyncCursorStore();
    expect(await store.read('missing-user'), isNull);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sara.gmail.sync_cursor.bad-user', '{invalid');
    expect(await store.read('bad-user'), isNull);
  });
}
