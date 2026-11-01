import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/ai/ai_chat_screen.dart';

void main() {
  testWidgets('Sara is default and Ultimate remains unavailable', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: AiModeSelector()),
    ));

    final sara = tester.widget<ChoiceChip>(find.byKey(const ValueKey('ai-mode-sara')));
    final ultimate = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('ai-mode-ultimate')),
    );
    expect(sara.selected, isTrue);
    expect(sara.onSelected, isNull);
    expect(ultimate.selected, isFalse);
    expect(ultimate.onSelected, isNull);
    expect(find.text('Ultimate · experimental'), findsOneWidget);
    expect(find.textContaining('Cloudflare Workers AI'), findsOneWidget);
    expect(find.textContaining('herramientas siguen en desarrollo'), findsOneWidget);
  });
}
