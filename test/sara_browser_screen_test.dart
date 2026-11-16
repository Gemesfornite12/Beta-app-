import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/sara/sara_browser_screen.dart';

void main() {
  testWidgets('Gmail signup preset prepares a supervised registration task', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SaraBrowserScreen(
        uid: 'test-user',
        tokenProvider: () async => 'firebase-test-token',
      ),
    ));

    await tester.tap(find.text('Preparar registro de Gmail'));
    await tester.pump();

    final url = tester.widget<TextField>(
      find.byKey(const ValueKey('sara-browser-url')),
    );
    final scope = tester.widget<TextField>(
      find.byKey(const ValueKey('sara-browser-scope')),
    );
    expect(url.controller!.text, 'https://accounts.google.com/signup');
    expect(scope.controller!.text, contains('crear una cuenta de Google para Gmail'));
    expect(scope.controller!.text, contains('No introduzcas contraseñas ni códigos'));
    expect(scope.controller!.text, contains('autorización explícita'));
    expect(find.text('Hacerlo por mí'), findsOneWidget);
  });
}
