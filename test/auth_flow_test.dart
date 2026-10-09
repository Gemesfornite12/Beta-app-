import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/main.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  testWidgets('unauthenticated launch requires explicit sign-in and shows no demo account',
      (tester) async {
    final auth = FakeAuthGateway();
    await tester.pumpWidget(OmniStudioPrototypeApp(authGateway: auth));
    await tester.pumpAndSettle();

    expect(find.text('Iniciar sesión en OmniStudio'), findsOneWidget);
    expect(find.byKey(const ValueKey('email-sign-in')), findsOneWidget);
    expect(find.byKey(const ValueKey('google-sign-in')), findsOneWidget);
    expect(find.textContaining('demo'), findsNothing);
    expect(auth.emailSignInCalls, 0);
    expect(auth.googleSignInCalls, 0);
    await auth.dispose();
  });

  testWidgets('email/password sign-in opens the app using the mocked identity', (tester) async {
    final auth = FakeAuthGateway();
    await tester.pumpWidget(OmniStudioPrototypeApp(authGateway: auth));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('auth-email')), ' user@example.test ');
    await tester.enterText(find.byKey(const ValueKey('auth-password')), 'mock-password');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('email-sign-in')));
    await tester.tap(find.byKey(const ValueKey('email-sign-in')));
    await tester.pumpAndSettle();

    expect(auth.emailSignInCalls, 1);
    expect(auth.lastEmail, 'user@example.test');
    expect(auth.lastPassword, 'mock-password');
    expect(find.text('Tu espacio OmniStudio'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();
    expect(find.text('user@example.test'), findsOneWidget);
    await auth.dispose();
  });

  testWidgets('Google sign-in delegates to the gateway and never creates a local account',
      (tester) async {
    final auth = FakeAuthGateway();
    await tester.pumpWidget(OmniStudioPrototypeApp(authGateway: auth));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('google-sign-in')));
    await tester.tap(find.byKey(const ValueKey('google-sign-in')));
    await tester.pumpAndSettle();

    expect(auth.googleSignInCalls, 1);
    expect(find.text('Tu espacio OmniStudio'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();
    expect(find.text('mock@example.test'), findsOneWidget);
    await auth.dispose();
  });

  testWidgets('failed sign-in stays at the gate and sign-out returns there', (tester) async {
    final failedAuth = FakeAuthGateway()..rejectSignIn = true;
    await tester.pumpWidget(OmniStudioPrototypeApp(authGateway: failedAuth));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('auth-email')), 'user@example.test');
    await tester.enterText(find.byKey(const ValueKey('auth-password')), 'bad-password');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('email-sign-in')));
    await tester.tap(find.byKey(const ValueKey('email-sign-in')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('auth-error')), findsOneWidget);
    expect(find.text('Iniciar sesión en OmniStudio'), findsOneWidget);
    await failedAuth.dispose();

    final auth = FakeAuthGateway(
      initialUser: const AuthIdentity(uid: 'existing-uid', email: 'existing@example.test'),
    );
    await tester.pumpWidget(OmniStudioPrototypeApp(authGateway: auth));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('sign-out')));
    await tester.tap(find.byKey(const ValueKey('sign-out')));
    await tester.pumpAndSettle();

    expect(auth.signOutCalls, 1);
    expect(find.text('Iniciar sesión en OmniStudio'), findsOneWidget);
    await auth.dispose();
  });
}
