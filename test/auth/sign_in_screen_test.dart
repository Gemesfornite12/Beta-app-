import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/auth/sign_in_screen.dart';
import '../support/fake_auth_gateway.dart';

void main() {
  testWidgets('email sign-in sends entered credentials to gateway', (tester) async {
    final gateway = FakeAuthGateway();
    await tester.pumpWidget(MaterialApp(home: SignInScreen(authGateway: gateway)));
    await tester.enterText(find.byKey(const ValueKey('auth-email')), ' user@example.com ');
    await tester.enterText(find.byKey(const ValueKey('auth-password')), 'secret123');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('email-sign-in')));
    await tester.tap(find.byKey(const ValueKey('email-sign-in')));
    await tester.pumpAndSettle();
    expect(gateway.emailSignInCalls, 1);
    expect(gateway.lastEmail, 'user@example.com');
    expect(gateway.lastPassword, 'secret123');
    await gateway.dispose();
  });

  testWidgets('account creation requires name, email and password', (tester) async {
    final gateway = FakeAuthGateway();
    await tester.pumpWidget(MaterialApp(home: SignInScreen(authGateway: gateway)));
    await tester.tap(find.byKey(const ValueKey('auth-toggle-mode')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('auth-name')), ' Ana Pérez ');
    await tester.enterText(find.byKey(const ValueKey('auth-email')), 'ana@example.com');
    await tester.enterText(find.byKey(const ValueKey('auth-password')), 'strong123');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('email-create-account')));
    await tester.tap(find.byKey(const ValueKey('email-create-account')));
    await tester.pumpAndSettle();
    expect(gateway.createAccountCalls, 1);
    expect(gateway.lastDisplayName, 'Ana Pérez');
    expect(gateway.lastEmail, 'ana@example.com');
    await gateway.dispose();
  });

  testWidgets('password reset uses email field', (tester) async {
    final gateway = FakeAuthGateway();
    await tester.pumpWidget(MaterialApp(home: SignInScreen(authGateway: gateway)));
    await tester.enterText(find.byKey(const ValueKey('auth-email')), 'ana@example.com');
    await tester.tap(find.byKey(const ValueKey('auth-forgot-password')));
    await tester.pumpAndSettle();
    expect(gateway.passwordResetCalls, 1);
    expect(gateway.lastResetEmail, 'ana@example.com');
    expect(find.textContaining('recibirás instrucciones'), findsOneWidget);
    await gateway.dispose();
  });

  test('Google Android error 10 explains OAuth SHA setup', () {
    final message = authErrorMessage(PlatformException(code: 'sign_in_failed', message: 'ApiException: 10'), google: true);
    expect(message, contains('código 10'));
    expect(message, contains('SHA-1/SHA-256'));
  });

  test('Firebase duplicate email gives actionable message', () {
    expect(authErrorMessage(FirebaseAuthException(code: 'email-already-in-use')), contains('Ya existe una cuenta'));
  });
}
