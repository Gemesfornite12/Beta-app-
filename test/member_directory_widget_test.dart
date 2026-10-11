import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/member_directory.dart';

void main() {
  testWidgets('registration remains disabled until explicit consent is checked', (tester) async {
    // This screen is normally rendered in the shell's Scaffold body. Keep the
    // widget test's layout/auth boundary equivalent while injecting a no-op
    // store so it never initializes or contacts Firebase.
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MemberDirectoryScreen(
          service: MemberDirectoryService(_WidgetTestDirectoryStore()),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('member-directory-handle')), findsOneWidget);
    expect(find.byKey(const ValueKey('member-directory-lookup')), findsOneWidget);
    expect(find.byKey(const ValueKey('member-directory-register')), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(const ValueKey('member-directory-register'))).onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey('member-directory-consent')));
    await tester.pump();

    expect(
      tester.widget<FilledButton>(find.byKey(const ValueKey('member-directory-register'))).onPressed,
      isNotNull,
    );
  });
}


class _WidgetTestDirectoryStore implements MemberDirectoryStore {
  @override
  String? get currentUid => 'widget-user';

  @override
  Future<bool> hasOwnedProfile(String uid) async => true;

  @override
  Future<bool> readOptIn(String uid) async => false;

  @override
  Future<void> writeOptIn(String uid, bool enabled) async {}

  @override
  Future<String?> readReservation(String uid) async => null;

  @override
  Future<void> createReservation(String uid, String handle) async {}

  @override
  Future<void> deleteReservation(String uid) async {}

  @override
  Future<MemberDirectoryEntry?> readExact(String handle) async => null;

  @override
  Future<void> createEntry(String handle, String uid) async {}

  @override
  Future<void> deleteEntry(String handle) async {}
}
