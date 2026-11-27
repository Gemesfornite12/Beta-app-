import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnistudio_flutter_prototype/social/social_repository.dart';
import 'package:omnistudio_flutter_prototype/social/social_screen.dart';
import 'support/fake_content_repositories.dart';

const reactionPost = SocialPost(
  id: 'post-9',
  ownerUid: 'author-4',
  username: 'ana',
  displayName: 'Ana',
  caption: 'Pura vida #CostaRica #amistad',
  createdAt: 456,
  topics: ['costarica', 'amistad'],
);

Widget reactionApp(FakeSocialRepository repository) => MaterialApp(
      home: Scaffold(
        body: SocialScreen(
          uid: 'signed-in-uid',
          repository: repository,
          cameraBuilder: (_) => const SizedBox.shrink(),
        ),
      ),
    );

void main() {
  test('like paths and preference payload preserve Kotlin Beta schema', () {
    expect(betaLikePath(reactionPost, 'signed-in-uid'),
        'likes/author-4/post-9/signed-in-uid');
    expect(betaLikedPostPreferencePath(reactionPost, 'signed-in-uid'),
        'preferences/signed-in-uid/likedPosts/author-4_post-9');
    expect(betaLikedPostPreference(reactionPost), {
      'topics': {'costarica': true, 'amistad': true},
    });
  });

  testWidgets('reaction appears only after the fake Firebase write confirms',
      (tester) async {
    final gate = Completer<void>();
    final repository = FakeSocialRepository(
      posts: const [reactionPost],
      likeGate: gate.future,
    );
    await tester.pumpWidget(reactionApp(repository));
    await tester.pumpAndSettle();

    expect(repository.likedReads, [
      (uid: 'signed-in-uid', ownerUid: 'author-4', postId: 'post-9'),
    ]);
    expect(find.text('Me gusta'), findsOneWidget);
    expect(find.text('Te gusta'), findsNothing);

    await tester.ensureVisible(find.byKey(const ValueKey('social-like-post-9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('social-like-post-9')));
    await tester.pump();
    expect(repository.likeWrites, [
      (uid: 'signed-in-uid', ownerUid: 'author-4', postId: 'post-9', liked: true),
    ]);
    expect(find.text('Guardando…'), findsOneWidget);
    expect(find.text('Te gusta'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(repository.likedPostKeys, {'author-4:post-9'});
    expect(find.text('Te gusta'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('social-like-post-9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('social-like-post-9')));
    await tester.pumpAndSettle();
    expect(repository.likeWrites.last.liked, isFalse);
    expect(repository.likedPostKeys, isEmpty);
    expect(find.text('Me gusta'), findsOneWidget);
  });

  testWidgets('existing reaction is read for the authenticated UID',
      (tester) async {
    final repository = FakeSocialRepository(
      posts: const [reactionPost],
      initiallyLikedPostKeys: {'author-4:post-9'},
    );
    await tester.pumpWidget(reactionApp(repository));
    await tester.pumpAndSettle();

    expect(find.text('Te gusta'), findsOneWidget);
    expect(repository.likedReads.single.uid, 'signed-in-uid');
  });

  testWidgets('reaction failures show the actual error without a false like',
      (tester) async {
    final repository = FakeSocialRepository(
      posts: const [reactionPost],
      likeError: StateError('PERMISSION_DENIED: like rejected'),
    );
    await tester.pumpWidget(reactionApp(repository));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('social-like-post-9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('social-like-post-9')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('social-like-error-post-9')));
    await tester.pumpAndSettle();
    expect(find.textContaining('PERMISSION_DENIED: like rejected'), findsOneWidget);
    expect(find.text('Te gusta'), findsNothing);
    expect(repository.likedPostKeys, isEmpty);
  });
}
