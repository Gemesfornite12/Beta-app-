import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/main.dart';

void main() {
  testWidgets('shows every major Beta section in the navigation menu', (tester) async {
    await tester.pumpWidget(const OmniStudioPrototypeApp());
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();

    for (final section in BetaSection.values) {
      expect(find.byKey(ValueKey('drawer-item-${section.id}')), findsOneWidget);
      expect(find.text(section.label), findsWidgets);
    }
  });

  testWidgets('all unported menu destinations are honest placeholders', (tester) async {
    await tester.pumpWidget(const OmniStudioPrototypeApp());

    for (final section in BetaSection.values.where((item) =>
        item != BetaSection.inicio && item != BetaSection.socialCamera)) {
      await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('drawer-item-${section.id}')));
      await tester.pumpAndSettle();

      expect(find.byKey(ValueKey('section-title-${section.id}')), findsOneWidget);
      expect(find.text('Siguiente fase · aún no conectado'), findsOneWidget);
    }
  });

  testWidgets('Social/cámara keeps the working camera proof-of-concept UI', (tester) async {
    await tester.pumpWidget(const OmniStudioPrototypeApp());
    await tester.tap(find.byKey(const ValueKey('open-navigation-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('drawer-item-social-camera')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Social/cámara'), findsOneWidget);
    expect(find.textContaining('no siguen el rostro'), findsOneWidget);
    expect(find.textContaining('Orejas'), findsOneWidget);
    expect(find.textContaining('Gafas'), findsOneWidget);
    expect(find.textContaining('Corona'), findsOneWidget);

    await tester.tap(find.textContaining('Corona'));
    await tester.pump();
    expect(find.textContaining('Corona'), findsOneWidget);
  });

  testWidgets('home cards navigate without pretending pending sections are connected',
      (tester) async {
    await tester.pumpWidget(const OmniStudioPrototypeApp());
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();

    expect(find.text('Siguiente fase · aún no conectado'), findsOneWidget);
    expect(find.text('Conversaciones y grupos de OmniStudio aparecerán aquí.'),
        findsOneWidget);
  });
}
