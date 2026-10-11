import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/member_directory.dart';

void main() {
  group('normalizeMemberHandle', () {
    test('trims and lowercases an ASCII exact handle', () {
      expect(normalizeMemberHandle('  Cris_99 '), 'cris_99');
    });

    test('rejects unsupported characters and invalid lengths', () {
      for (final value in ['ab', List.filled(21, 'a').join(), 'álex', 'Kris', 'a.b', 'two words']) {
        expect(() => normalizeMemberHandle(value), throwsA(isA<MemberDirectoryException>()));
      }
    });
  });

  group('MemberDirectoryService', () {
    late _FakeMemberDirectoryStore store;
    late MemberDirectoryService service;

    setUp(() {
      store = _FakeMemberDirectoryStore()..profiles.add('self');
      service = MemberDirectoryService(store);
    });

    test('consent is mandatory and blocks writes', () async {
      await expectLater(
        service.register('cris_99', consentConfirmed: false),
        throwsA(isA<MemberDirectoryException>()),
      );
      expect(store.optIns, isEmpty);
      expect(store.reservations, isEmpty);
      expect(store.entries, isEmpty);
      expect(store.writes, isEmpty);
    });

    test('registers with current Firebase UID and retries idempotently', () async {
      await service.register(' Cris_99 ', consentConfirmed: true);
      await service.register('cris_99', consentConfirmed: true);

      expect(store.reservations['self'], 'cris_99');
      expect(store.entries['cris_99']?.uid, 'self');
      expect(store.optIns['self'], isTrue);
      expect(store.readHandles, containsAll(['cris_99']));
      expect(store.readHandles, everyElement(isNot('')));
    });

    test('lookup reads one normalized exact handle and returns only that match', () async {
      store.entries['exact_name'] = const MemberDirectoryEntry(uid: 'other', handle: 'exact_name');

      final found = await service.lookup(' Exact_Name ');
      final missing = await service.lookup('exact');

      expect(found?.handle, 'exact_name');
      expect(found?.uid, 'other');
      expect(missing, isNull);
      expect(store.readHandles, ['exact_name', 'exact']);
    });

    test('duplicate handle is denied without replacing the owner', () async {
      store.entries['shared'] = const MemberDirectoryEntry(uid: 'other', handle: 'shared');

      await expectLater(
        service.register('shared', consentConfirmed: true),
        throwsA(isA<MemberDirectoryException>()),
      );

      expect(store.entries['shared']?.uid, 'other');
      expect(store.reservations, isEmpty);
      expect(store.optIns['self'], isFalse);
    });

    test('recovers an orphaned private reservation before registering', () async {
      store.reservations['self'] = 'old_handle';

      await service.register('new_handle', consentConfirmed: true);

      expect(store.reservations['self'], 'new_handle');
      expect(store.entries['old_handle'], isNull);
      expect(store.entries['new_handle']?.uid, 'self');
    });

    test('revoke removes the public mapping before the private reservation and preference', () async {
      store.optIns['self'] = true;
      store.reservations['self'] = 'my_handle';
      store.entries['my_handle'] = const MemberDirectoryEntry(uid: 'self', handle: 'my_handle');

      await service.revoke();

      expect(store.entries, isEmpty);
      expect(store.reservations, isEmpty);
      expect(store.optIns['self'], isFalse);
      expect(store.writes, ['deleteEntry:my_handle', 'deleteReservation:my_handle', 'optIn:false']);
    });

    test('rejects another handle while an existing owned mapping is active', () async {
      store.reservations['self'] = 'first_name';
      store.entries['first_name'] = const MemberDirectoryEntry(uid: 'self', handle: 'first_name');
      store.optIns['self'] = true;

      await expectLater(
        service.register('second_name', consentConfirmed: true),
        throwsA(isA<MemberDirectoryException>()),
      );

      expect(store.reservations['self'], 'first_name');
      expect(store.entries['first_name']?.uid, 'self');
      expect(store.optIns['self'], isTrue);
    });
  });
}

class _FakeMemberDirectoryStore implements MemberDirectoryStore {
  @override
  String? currentUid = 'self';
  final Set<String> profiles = {};
  final Map<String, bool> optIns = {};
  final Map<String, String> reservations = {};
  final Map<String, MemberDirectoryEntry> entries = {};
  final List<String> readHandles = [];
  final List<String> writes = [];

  @override
  Future<bool> hasOwnedProfile(String uid) async => profiles.contains(uid);

  @override
  Future<bool> readOptIn(String uid) async => optIns[uid] == true;

  @override
  Future<void> writeOptIn(String uid, bool enabled) async {
    _checkOwner(uid);
    writes.add('optIn:$enabled');
    optIns[uid] = enabled;
  }

  @override
  Future<String?> readReservation(String uid) async {
    _checkOwner(uid);
    return reservations[uid];
  }

  @override
  Future<void> createReservation(String uid, String handle) async {
    _checkOwner(uid);
    if (reservations.containsKey(uid) || entries.containsKey(handle)) {
      throw StateError('candidate rule rejected reservation');
    }
    reservations[uid] = handle;
    writes.add('reserve:$handle');
  }

  @override
  Future<void> deleteReservation(String uid) async {
    _checkOwner(uid);
    final handle = reservations[uid];
    final publicOwner = handle == null ? null : entries[handle]?.uid;
    if (handle == null || publicOwner == uid) {
      throw StateError('candidate rule rejected reservation deletion');
    }
    reservations.remove(uid);
    writes.add('deleteReservation:$handle');
  }

  @override
  Future<MemberDirectoryEntry?> readExact(String handle) async {
    readHandles.add(handle);
    return entries[handle];
  }

  @override
  Future<void> createEntry(String handle, String uid) async {
    _checkOwner(uid);
    if (entries.containsKey(handle) || reservations[uid] != handle) {
      throw StateError('candidate rule rejected public mapping');
    }
    entries[handle] = MemberDirectoryEntry(uid: uid, handle: handle);
    writes.add('publish:$handle');
  }

  @override
  Future<void> deleteEntry(String handle) async {
    final uid = currentUid;
    if (uid == null || entries[handle]?.uid != uid) {
      throw StateError('candidate rule rejected public deletion');
    }
    entries.remove(handle);
    writes.add('deleteEntry:$handle');
  }

  void _checkOwner(String uid) {
    if (uid != currentUid) throw StateError('UID is not current session');
  }
}
