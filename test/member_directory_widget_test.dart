import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/member_directory.dart';

void main() {
  testWidgets('registration remains disabled until explicit consent is checked', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MemberDirectoryScreen()));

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
