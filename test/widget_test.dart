import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/main.dart';

void main() {
  testWidgets('shows the OmniStudio proof-of-concept and manual filter choices',
      (tester) async {
    await tester.pumpWidget(const OmniStudioPrototypeApp());
    await tester.pump();

    expect(find.text('OmniStudio'), findsOneWidget);
    expect(find.text('PRUEBA'), findsOneWidget);
    expect(find.textContaining('no siguen el rostro'), findsOneWidget);
    expect(find.textContaining('Orejas'), findsOneWidget);
    expect(find.textContaining('Gafas'), findsOneWidget);
    expect(find.textContaining('Corona'), findsOneWidget);

    await tester.tap(find.textContaining('Corona'));
    await tester.pump();
    expect(find.textContaining('Corona'), findsOneWidget);
  });
}
