import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:omnistudio_flutter_prototype/notifications/notification_center_screen.dart';

void main() {
  const uid = 'notification-test-user';
  const inboxKey = 'omni_notification_inbox_$uid';

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows an empty state and permission entry point', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: NotificationCenterScreen(uid: uid)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Todavía no tienes notificaciones.'), findsOneWidget);
    expect(find.byKey(const ValueKey('request-notification-permission')), findsOneWidget);
  });

  testWidgets('opening a saved notification marks it as read', (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(inboxKey, jsonEncode([
      {
        'id': 'message-read-1',
        'title': 'Aviso pendiente',
        'body': 'Abre este aviso para marcarlo como leído.',
        'receivedAt': '2026-11-18T12:00:00.000Z',
        'read': false,
        'data': <String, dynamic>{},
      },
    ]));

    await tester.pumpWidget(
      const MaterialApp(home: NotificationCenterScreen(uid: uid)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Actividad · 1 sin leer'), findsOneWidget);
    await tester.tap(find.text('Aviso pendiente'));
    await tester.pumpAndSettle();

    expect(find.text('Aviso pendiente'), findsWidgets);
    expect(find.text('Actividad · 0 sin leer'), findsOneWidget);
    final saved = jsonDecode(preferences.getString(inboxKey)!) as List<dynamic>;
    expect(saved.single['read'], isTrue);
  });

  testWidgets('shows saved notifications and clears the inbox', (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(inboxKey, jsonEncode([
      {
        'id': 'message-1',
        'title': 'Nuevo mensaje',
        'body': 'Tienes un mensaje nuevo.',
        'receivedAt': '2026-11-18T12:00:00.000Z',
        'read': false,
        'data': <String, dynamic>{},
      },
    ]));

    await tester.pumpWidget(
      const MaterialApp(home: NotificationCenterScreen(uid: uid)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nuevo mensaje'), findsOneWidget);
    expect(find.text('Actividad · 1 sin leer'), findsOneWidget);

    await tester.tap(find.text('Borrar todo'));
    await tester.pumpAndSettle();

    expect(find.text('Todavía no tienes notificaciones.'), findsOneWidget);
    expect(preferences.getString(inboxKey), isNull);
  });
}
