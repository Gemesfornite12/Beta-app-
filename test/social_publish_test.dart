import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/social_repository.dart';
import 'package:omnistudio_flutter_prototype/social/social_screen.dart';
import 'support/fake_content_repositories.dart';

void main() {
  test('new Social usernames are stable, valid and private-safe', () {
    expect(newSocialHandleCandidate('Alex Rivera', 'ABC123456789'), 'alexrivera_abc123');
    expect(newSocialHandleCandidate('A!', '987654321'), 'user_987654');
    expect(newSocialHandleCandidate('Alex Rivera', 'ABC123456789', suffixLength: 8),
        'alexrivera_abc12345');
  });

  test('text post serialization and paths match Beta, with public-only index', () {
    const post = SocialPost(
      id: 'post-1',
      ownerUid: 'uid-7',
      username: 'cris',
      displayName: 'Cristopher',
      avatarUrl: 'avatar.png',
      caption: 'Hola #CostaRica',
      createdAt: 1234,
      topics: ['costarica'],
    );

    expect(post.toBetaMap(), {
      'id': 'post-1',
      'ownerUid': 'uid-7',
      'username': 'cris',
      'displayName': 'Cristopher',
      'avatarUrl': 'avatar.png',
      'caption': 'Hola #CostaRica',
      'createdAt': 1234,
      'topics': {'costarica': true},
      'mediaPath': '',
      'mediaType': 'text',
    });
    expect(
      betaTextPostUpdates(post, profileIsPublic: false).keys.toSet(),
      {'postsByUser/uid-7/post-1'},
    );
    expect(
      betaTextPostUpdates(post, profileIsPublic: true).keys.toSet(),
      {'postsByUser/uid-7/post-1', 'publicFeed/uid-7_post-1'},
    );
  });

  testWidgets('people search shows public directory users only after search',
      (tester) async {
    final repository = FakeSocialRepository(users: const [
      SocialUser(
        uid: 'uid-public',
        username: 'ana',
        displayName: 'Ana María',
        visibility: 'public',
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SocialScreen(
          uid: 'uid-current',
          repository: repository,
          cameraBuilder: (_) => const SizedBox.shrink(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(repository.ensuredProfileUids, ['uid-current']);
    await tester.tap(find.text('Personas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('social-people-search')), 'ana');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('social-people-search-button')));
    await tester.pumpAndSettle();

    expect(find.text('Ana María'), findsOneWidget);
    expect(find.text('@ana'), findsOneWidget);
  });

  testWidgets('profile is private by default and public requires confirmation',
      (tester) async {
    final repository = FakeSocialRepository();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SocialScreen(
          uid: 'uid-7',
          repository: repository,
          cameraBuilder: (_) => const SizedBox.shrink(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final profileSwitch = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('social-profile-visibility-switch')),
    );
    expect(profileSwitch.value, isFalse);
    expect(repository.visibilityWrites, isEmpty);

    await tester.tap(find.byKey(const ValueKey('social-profile-visibility-switch')));
    await tester.pumpAndSettle();
    expect(find.text('¿Hacer público tu perfil?'), findsOneWidget);
    expect(repository.visibilityWrites, isEmpty);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(repository.visibilityWrites, isEmpty);

    await tester.tap(find.byKey(const ValueKey('social-profile-visibility-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('social-confirm-public-profile')));
    await tester.pumpAndSettle();
    expect(repository.visibilityWrites, [(uid: 'uid-7', isPublic: true)]);
    expect(find.text('Tu perfil ahora es público.'), findsOneWidget);
  });

  testWidgets('profile can be switched back to private without public confirmation',
      (tester) async {
    final repository = FakeSocialRepository()..profileIsPublic = true;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SocialScreen(
          uid: 'uid-7',
          repository: repository,
          cameraBuilder: (_) => const SizedBox.shrink(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('social-profile-visibility-switch')));
    await tester.pumpAndSettle();
    expect(find.text('¿Hacer público tu perfil?'), findsNothing);
    expect(repository.visibilityWrites, [(uid: 'uid-7', isPublic: false)]);
  });

  testWidgets('publishing requires an explicit tap and Firebase confirmation',
      (tester) async {
    final gate = Completer<void>();
    final repository = FakeSocialRepository(publishGate: gate.future);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SocialScreen(
          uid: 'uid-7',
          repository: repository,
          cameraBuilder: (_) => const SizedBox.shrink(),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(repository.publishedTexts, isEmpty);
    expect(find.textContaining('Pendiente:'), findsOneWidget);
    expect(find.textContaining('Me gusta/quitar Me gusta'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('social-text-composer')), 'Hola Beta');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('social-publish-button')));
    await tester.pump();

    expect(repository.publishedTexts, [(uid: 'uid-7', caption: 'Hola Beta')]);
    expect(find.byKey(const ValueKey('social-feed-list')), findsNothing,
        reason: 'The post is not inserted into the feed before confirmation.');
    expect(find.text('Test User'), findsNothing);

    gate.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Hola Beta'), findsOneWidget);
    expect(find.text('Test User'), findsOneWidget);
  });

  testWidgets('shows the real repository error and keeps the draft',
      (tester) async {
    final repository = FakeSocialRepository(
      publishError: StateError('PERMISSION_DENIED: write blocked'),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SocialScreen(
          uid: 'uid-7',
          repository: repository,
          cameraBuilder: (_) => const SizedBox.shrink(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('social-text-composer')), 'No se publicó');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('social-publish-button')));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.textContaining('PERMISSION_DENIED: write blocked'), findsOneWidget);
    expect(find.text('No se publicó'), findsOneWidget);
    expect(find.text('Test User'), findsNothing);
  });
}


