import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/main.dart';

import 'support/fake_auth_gateway.dart';

void main() {
  testWidgets('shows loading then constructs auth gateway only after Firebase succeeds',
      (tester) async {
    final initialization = Completer<void>();
    var gatewayFactoryCalls = 0;
    final gateway = FakeAuthGateway();

    await tester.pumpWidget(FirebaseBootstrapApp(
      initializeFirebase: () => initialization.future,
      authGatewayFactory: () {
        gatewayFactoryCalls++;
        return gateway;
      },
    ));

    expect(find.text('Iniciando OmniStudio…'), findsOneWidget);
    expect(gatewayFactoryCalls, 0);

    initialization.complete();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(gatewayFactoryCalls, 1);
    expect(find.text('Iniciar sesión en OmniStudio'), findsOneWidget);
    await gateway.dispose();
  });

  testWidgets('shows only a safe Firebase code on failure and retries successfully',
      (tester) async {
    var initializationCalls = 0;
    var gatewayFactoryCalls = 0;
    final gateway = FakeAuthGateway();

    await tester.pumpWidget(FirebaseBootstrapApp(
      initializeFirebase: () async {
        initializationCalls++;
        if (initializationCalls == 1) {
          throw FirebaseException(
            plugin: 'firebase_core',
            code: 'no-app',
            message: 'private-key=DO_NOT_DISPLAY',
          );
        }
      },
      authGatewayFactory: () {
        gatewayFactoryCalls++;
        return gateway;
      },
    ));
    await tester.pump();

    expect(find.text('No se pudo iniciar OmniStudio'), findsOneWidget);
    expect(find.text('Diagnóstico: no-app'), findsOneWidget);
    expect(find.textContaining('DO_NOT_DISPLAY'), findsNothing);
    expect(gatewayFactoryCalls, 0);

    await tester.tap(find.byKey(const ValueKey('startup-retry')));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(initializationCalls, 2);
    expect(gatewayFactoryCalls, 1);
    expect(find.text('Iniciar sesión en OmniStudio'), findsOneWidget);
    await gateway.dispose();
  });

  testWidgets('shows only the safe platform code, never the platform message',
      (tester) async {
    await tester.pumpWidget(FirebaseBootstrapApp(
      initializeFirebase: () async => throw PlatformException(
        code: 'channel-error',
        message: 'apiKey=DO_NOT_DISPLAY',
        details: 'private device data',
      ),
      authGatewayFactory: FakeAuthGateway.new,
    ));
    await tester.pump();

    expect(find.text('Diagnóstico: platform_channel-error'), findsOneWidget);
    expect(find.textContaining('DO_NOT_DISPLAY'), findsNothing);
    expect(find.textContaining('private device data'), findsNothing);
  });

  testWidgets('identifies missing plugins without exposing exception text',
      (tester) async {
    await tester.pumpWidget(FirebaseBootstrapApp(
      initializeFirebase: () async => throw MissingPluginException(
        'secret detail that must not be shown',
      ),
      authGatewayFactory: FakeAuthGateway.new,
    ));
    await tester.pump();

    expect(find.text('Diagnóstico: missing_plugin'), findsOneWidget);
    expect(find.textContaining('secret detail'), findsNothing);
  });

  testWidgets('shows only the exception class for other bootstrap failures',
      (tester) async {
    await tester.pumpWidget(FirebaseBootstrapApp(
      initializeFirebase: () async => throw StateError('token=DO_NOT_DISPLAY'),
      authGatewayFactory: FakeAuthGateway.new,
    ));
    await tester.pump();

    expect(find.text('Diagnóstico: initialization_error_StateError'), findsOneWidget);
    expect(find.textContaining('DO_NOT_DISPLAY'), findsNothing);
  });

  testWidgets('shows timeout diagnostic and permits another initialization attempt',
      (tester) async {
    var initializationCalls = 0;
    final gateway = FakeAuthGateway();

    await tester.pumpWidget(FirebaseBootstrapApp(
      timeout: const Duration(seconds: 2),
      initializeFirebase: () {
        initializationCalls++;
        if (initializationCalls == 1) return Completer<void>().future;
        return Future<void>.value();
      },
      authGatewayFactory: () => gateway,
    ));
    expect(find.text('Iniciando OmniStudio…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Diagnóstico: timeout'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('startup-retry')));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(initializationCalls, 2);
    expect(find.text('Iniciar sesión en OmniStudio'), findsOneWidget);
    await gateway.dispose();
  });
}
