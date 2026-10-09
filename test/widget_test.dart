import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';
import 'package:omnistudio_flutter_prototype/main.dart';
import 'support/fake_auth_gateway.dart';

OmniStudioPrototypeApp authenticatedWidgetApp() => OmniStudioPrototypeApp(
      authGateway: FakeAuthGateway(
        initialUser: const AuthIdentity(uid: 'widget-user', email: 'test@example.test'),
      ),
    );

void main() {
  testWidgets('shows every major Beta section in the navigation menu', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();

    for (final section in BetaSection.values) {
      expect(find.byKey(ValueKey('drawer-item-${section.id}')), findsOneWidget);
      expect(find.text(section.label), findsWidgets);
    }
  });

  testWidgets('all unported menu destinations remain honest placeholders', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());

    for (final section in BetaSection.values.where((item) =>
        item != BetaSection.inicio && item != BetaSection.socialCamera)) {
      await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(ValueKey('drawer-item-${section.id}')));
      await tester.tap(find.byKey(ValueKey('drawer-item-${section.id}')));
      await tester.pumpAndSettle();

      expect(find.byKey(ValueKey('section-title-${section.id}')), findsOneWidget);
      expect(find.text('Siguiente fase · aún no conectado'), findsOneWidget);
    }
  });

  testWidgets('camera screen keeps capture and filter controls without claiming a device test',
      (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('drawer-item-social-camera')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Social/cámara'), findsOneWidget);
    expect(find.textContaining('No identifica ni guarda rostros'), findsOneWidget);
    expect(find.textContaining('Orejas'), findsOneWidget);
    expect(find.textContaining('Gafas'), findsOneWidget);
    expect(find.textContaining('Corona'), findsOneWidget);
    expect(find.byKey(const ValueKey('capture-photo')), findsOneWidget);
    expect(find.textContaining('Seguimiento local · busca un rostro'), findsOneWidget);

    await tester.tap(find.textContaining('Corona').last);
    await tester.pump();
    expect(find.textContaining('Corona'), findsOneWidget);
  });

  testWidgets('camera capture path is rendered as a local image preview', (tester) async {
    const path = '/private/cache/omnistudio_capture.jpg';
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CapturedPhotoPreview(path: path)),
    ));

    final preview = tester.widget<Image>(find.byKey(const ValueKey('captured-photo-preview')));
    expect((preview.image as FileImage).file.path, path);
    expect(preview.fit, BoxFit.contain);
  });

  testWidgets('home cards do not pretend pending sections are connected', (tester) async {
    await tester.pumpWidget(authenticatedWidgetApp());
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();

    expect(find.text('Siguiente fase · aún no conectado'), findsOneWidget);
    expect(find.text('Conversaciones y grupos de OmniStudio aparecerán aquí.'),
        findsOneWidget);
  });
}
