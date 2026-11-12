import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Device-persistent Gmail history cursor, isolated by Firebase user ID.
class GmailSyncCursor {
  const GmailSyncCursor({required this.historyId, required this.checkedAt});
  final String historyId;
  final DateTime checkedAt;
}

class GmailSyncCursorStore {
  GmailSyncCursorStore({Future<SharedPreferences> Function()? preferences})
      : _preferences = preferences ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _preferences;
  String _key(String uid) => 'sara.gmail.sync_cursor.$uid';

  Future<GmailSyncCursor?> read(String uid) async {
    final raw = (await _preferences()).getString(_key(uid));
    if (raw == null || raw.isEmpty) return null;
    try {
      final value = jsonDecode(raw);
      if (value is! Map ||
          value['historyId'] is! String ||
          (value['historyId'] as String).isEmpty ||
          value['checkedAt'] is! String) return null;
      final checkedAt = DateTime.tryParse(value['checkedAt'] as String);
      if (checkedAt == null) return null;
      return GmailSyncCursor(historyId: value['historyId'] as String, checkedAt: checkedAt);
    } on FormatException {
      return null;
    }
  }

  Future<void> write(String uid, {required String historyId, required DateTime checkedAt}) async {
    if (uid.isEmpty || historyId.isEmpty) throw ArgumentError('Se requiere usuario e historyId válidos.');
    await (await _preferences()).setString(_key(uid), jsonEncode({
      'historyId': historyId,
      'checkedAt': checkedAt.toUtc().toIso8601String(),
    }));
  }

  Future<void> clear(String uid) async {
    await (await _preferences()).remove(_key(uid));
  }
}
