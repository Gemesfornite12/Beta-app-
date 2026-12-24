import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import '../chat/chat_repository.dart';

class SocialUser {
  const SocialUser({
    required this.uid,
    required this.username,
    required this.displayName,
    this.avatarUrl = '',
    required this.visibility,
  });

  final String uid;
  final String username;
  final String displayName;
  final String avatarUrl;
  final String visibility;

  factory SocialUser.fromDirectory(
    String handle,
    String key,
    Map<Object?, Object?> map,
  ) {
    final uid = _text(map['uid']).isEmpty ? key : _text(map['uid']);
    final username = _text(map['username']).isEmpty
        ? handle
        : _text(map['username']);
    return SocialUser(
      uid: uid,
      username: username,
      displayName: _text(map['displayName']).isEmpty
          ? username
          : _text(map['displayName']),
      avatarUrl: _text(map['avatarUrl']),
      visibility: _text(map['visibility']),
    );
  }
}

/// Searches only the authenticated user's visible directory entries.
/// Private profiles are excluded by the repository before this filter runs.
List<SocialUser> filterSocialUsers(
  Iterable<SocialUser> users,
  String query,
) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return const [];
  return users.where((user) {
    if (user.visibility != 'public') return false;
    return user.username.toLowerCase().contains(normalized) ||
        user.displayName.toLowerCase().contains(normalized);
  }).toList(growable: false);
}

class SocialPostMedia {
  const SocialPostMedia({
    required this.mediaPath,
    required this.mediaType,
    this.mimeType = '',
  });

  final String mediaPath;
  final String mediaType;
  final String mimeType;
}

class SocialPost {
  const SocialPost({
    required this.id,
    required this.ownerUid,
    required this.username,
    required this.displayName,
    required this.caption,
    required this.createdAt,
    this.avatarUrl = '',
    this.topics = const [],
    this.mediaPath = '',
    this.mediaType = 'text',
    this.mediaItems = const [],
  });

  final String id;
  final String ownerUid;
  final String username;
  final String displayName;
  final String avatarUrl;
  final String caption;
  final int createdAt;
  final List<String> topics;
  final String mediaPath;
  final String mediaType;
  final List<SocialPostMedia> mediaItems;

  factory SocialPost.fromMap(String key, Map<Object?, Object?> map) => SocialPost(
        id: _text(map['id']).isEmpty ? key : _text(map['id']),
        ownerUid: _text(map['ownerUid']),
        username: _text(map['username']),
        displayName: _text(map['displayName']).isEmpty
            ? 'Usuario'
            : _text(map['displayName']),
        avatarUrl: _text(map['avatarUrl']),
        caption: _text(map['caption']),
        createdAt: _number(map['createdAt']),
        topics: map['topics'] is Map
            ? (map['topics'] as Map).keys.map((key) => key.toString()).toList()
            : map['topics'] is List
                ? (map['topics'] as List).whereType<String>().toList()
                : const [],
        mediaPath: _text(map['mediaPath']),
        mediaType: _text(map['mediaType']).isEmpty
            ? 'text'
            : _text(map['mediaType']),
        mediaItems: _socialMediaItems(map['mediaItems']),
      );

  /// Matches Beta's existing SocialPost.toMap() wire schema for text posts.
  /// Empty mediaItems are intentionally omitted, as they are in Kotlin Beta.
  Map<String, Object?> toBetaMap() => <String, Object?>{
        'id': id,
        'ownerUid': ownerUid,
        'username': username,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'caption': caption,
        'createdAt': createdAt,
        'topics': <String, bool>{for (final topic in topics) topic: true},
        'mediaPath': mediaPath,
        'mediaType': mediaType,
      };
}

/// Builds the existing Beta RTDB path map; this pure helper performs no I/O.
Map<String, Object?> betaTextPostUpdates(
  SocialPost post, {
  required bool profileIsPublic,
}) {
  final updates = <String, Object?>{
    'postsByUser/${post.ownerUid}/${post.id}': post.toBetaMap(),
  };
  if (profileIsPublic) {
    updates['publicFeed/${post.ownerUid}_${post.id}'] = post.toBetaMap();
  }
  return updates;
}

/// Exact per-user like path used by Kotlin Beta under `social_test`.
String betaLikePath(SocialPost post, String uid) =>
    'likes/${post.ownerUid}/${post.id}/$uid';

/// Exact Beta preference path/payload stored alongside a like.
String betaLikedPostPreferencePath(SocialPost post, String uid) =>
    'preferences/$uid/likedPosts/${post.ownerUid}_${post.id}';

Map<String, Object?> betaLikedPostPreference(SocialPost post) => {
      'topics': <String, bool>{for (final topic in post.topics) topic: true},
    };

/// Adapter for Beta's existing `social_test` namespace. Feed reads preserve
/// the existing access model; profile bootstrap is owner-only and creates a
/// private profile only when the authenticated account has no profile.
abstract interface class SocialRepository {
  /// Creates a private Social profile for a signed-in account only when missing.
  Future<void> ensureMyProfile(String uid);
  Future<List<SocialUser>> searchUsers(String uid, String query);
  Future<String> loadMyUsername(String uid);
  Future<void> updateMyUsername(String uid, String username);
  Future<bool> loadMyProfileIsPublic(String uid);
  Future<void> setMyProfileVisibility(String uid, {required bool isPublic});
  Future<List<SocialPost>> loadFeed(String uid);
  Future<SocialPost> publishText(String uid, String caption);
  Future<bool> isLiked(String uid, SocialPost post);
  Future<void> setLiked(String uid, SocialPost post, bool liked);
}

class FirebaseSocialRepository implements SocialRepository {
  FirebaseSocialRepository({
    FirebaseAuth? auth,
    FirebaseDatabase? realtimeDatabase,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _database = realtimeDatabase ??
            FirebaseDatabase.instanceFor(
              app: FirebaseAuth.instance.app,
              databaseURL: omniRealtimeDatabaseUrl,
            );

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;

  String _requireUid(String uid) {
    final current = _auth.currentUser;
    if (current == null || current.uid != uid) {
      throw StateError('La sesión cambió; vuelve a abrir Social.');
    }
    return current.uid;
  }

  @override
  Future<void> ensureMyProfile(String uid) async {
    final currentUid = _requireUid(uid);
    final root = _database.ref('social_test');
    final profileRef = root.child('profiles/$currentUid');
    final existing = await profileRef.get();
    _requireUid(uid);
    if (existing.value is Map) {
      final profile = Map<Object?, Object?>.from(existing.value as Map);
      if (_text(profile['uid']) != currentUid) {
        throw StateError('El perfil Social existente no coincide con la sesión.');
      }
      return;
    }

    final user = _auth.currentUser;
    final displayName = (user?.displayName ?? '').trim().isNotEmpty
        ? user!.displayName!.trim()
        : ((user?.email ?? '').split('@').first.trim().isNotEmpty
            ? user!.email!.split('@').first.trim()
            : 'Usuario');
    final avatarUrl = user?.photoURL ?? '';
    // Reserve deterministic per-account candidates; longer suffixes handle
    // collisions without taking another user's name.
    for (final suffixLength in const [6, 8, 10, 12, 16]) {
      final handle = newSocialHandleCandidate(
        displayName,
        currentUid,
        suffixLength: suffixLength,
      );
      final claimRef = root.child('usernameClaims/$handle');
      final claim = await claimRef.runTransaction((current) {
        if (current == null) {
          return Transaction.success({'uid': currentUid, 'usernameLower': handle});
        }
        if (current is Map && _text(current['uid']) == currentUid) {
          return Transaction.success({'uid': currentUid, 'usernameLower': handle});
        }
        return Transaction.abort();
      }, applyLocally: false);
      if (!claim.committed) continue;

      final profile = <String, Object?>{
        'uid': currentUid,
        'username': handle,
        'usernameLower': handle,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'visibility': 'private',
      };
      try {
        _requireUid(uid);
        // Claim is committed first; these two paths are then written atomically
        // under the existing owner-only rules. No public feed entries are created.
        await root.update({
          'profiles/$currentUid': profile,
          'directory/$handle/$currentUid': profile,
        });
        _requireUid(uid);
        return;
      } catch (_) {
        try {
          final latest = (await claimRef.get()).value;
          if (latest is Map && _text(latest['uid']) == currentUid) {
            await claimRef.remove();
          }
        } catch (_) {}
        rethrow;
      }
    }
    throw StateError('No se pudo reservar un usuario único para el perfil Social.');
  }

  @override
  Future<String> loadMyUsername(String uid) async {
    final currentUid = _requireUid(uid);
    final snapshot = await _database.ref('social_test/profiles/$currentUid').get();
    _requireUid(uid);
    final value = snapshot.value;
    if (value is! Map) return '';
    final profile = Map<Object?, Object?>.from(value);
    if (_text(profile['uid']) != currentUid) return '';
    return _text(profile['username']).trim().toLowerCase();
  }

  @override
  Future<bool> loadMyProfileIsPublic(String uid) async {
    final currentUid = _requireUid(uid);
    final snapshot = await _database.ref('social_test/profiles/$currentUid').get();
    _requireUid(uid);
    final value = snapshot.value;
    if (value is! Map) throw StateError('No existe un perfil Social para esta cuenta.');
    final profile = Map<Object?, Object?>.from(value);
    if (_text(profile['uid']) != currentUid) {
      throw StateError('El perfil Social no coincide con la sesión.');
    }
    return _text(profile['visibility']) == 'public';
  }

  @override
  Future<void> setMyProfileVisibility(
    String uid, {
    required bool isPublic,
  }) async {
    final currentUid = _requireUid(uid);
    final root = _database.ref('social_test');
    final profileSnapshot = await root.child('profiles/$currentUid').get();
    _requireUid(uid);
    final value = profileSnapshot.value;
    if (value is! Map) throw StateError('No existe un perfil Social para esta cuenta.');
    final profile = Map<Object?, Object?>.from(value);
    if (_text(profile['uid']) != currentUid) {
      throw StateError('El perfil Social no coincide con la sesión.');
    }
    final username = _text(profile['username']).trim().toLowerCase();
    if (username.isEmpty) {
      throw StateError('Completa primero tu nombre de usuario en el perfil Social.');
    }

    // Read the owner's posts before changing visibility so the public index can
    // be reconciled without exposing private posts or deleting post records.
    final postsSnapshot = await root.child('postsByUser/$currentUid').get();
    _requireUid(uid);
    final visibility = isPublic ? 'public' : 'private';
    final profileAndDirectory = <String, Object?>{
      'profiles/$currentUid/visibility': visibility,
      'directory/$username/$currentUid': {
        'uid': currentUid,
        'username': username,
        'usernameLower': username,
        'displayName': _text(profile['displayName']),
        'avatarUrl': _text(profile['avatarUrl']),
        'visibility': visibility,
      },
    };
    final feedUpdates = <String, Object?>{};
    for (final child in postsSnapshot.children) {
      if (child.key == null || child.value is! Map) continue;
      final post = _post(child);
      if (post == null || post.ownerUid != currentUid) continue;
      feedUpdates['publicFeed/${currentUid}_${post.id}'] =
          isPublic ? post.toBetaMap() : null;
    }

    _requireUid(uid);
    if (isPublic) {
      // RTDB rules evaluate each path against the pre-write root. Make the
      // owner's public visibility authoritative before creating public-feed
      // entries, whose rule requires an already-public profile.
      await root.update(profileAndDirectory);
      _requireUid(uid);
      if (feedUpdates.isNotEmpty) await root.update(feedUpdates);
    } else {
      // Remove public indexes first while the rule still authorizes their
      // deletion; only then make the profile private.
      if (feedUpdates.isNotEmpty) await root.update(feedUpdates);
      _requireUid(uid);
      await root.update(profileAndDirectory);
    }
    _requireUid(uid);
  }

  @override
  Future<void> updateMyUsername(String uid, String username) async {
    final currentUid = _requireUid(uid);
    final normalized = normalizeSocialUsername(username);
    final root = _database.ref('social_test');
    final profileRef = root.child('profiles/$currentUid');
    final profileSnapshot = await profileRef.get();
    _requireUid(uid);
    final value = profileSnapshot.value;
    if (value is! Map) {
      throw StateError('No existe un perfil Social para esta cuenta.');
    }
    final profile = Map<Object?, Object?>.from(value);
    if (_text(profile['uid']) != currentUid) {
      throw StateError('El perfil Social no coincide con la sesión.');
    }
    final oldUsername = _text(profile['username']).trim().toLowerCase();
    if (oldUsername == normalized) return;

    final claimRef = root.child('usernameClaims/$normalized');
    final claim = await claimRef.runTransaction((current) {
      if (current == null) {
        return Transaction.success({'uid': currentUid, 'usernameLower': normalized});
      }
      if (current is Map && _text(current['uid']) == currentUid) {
        return Transaction.success({'uid': currentUid, 'usernameLower': normalized});
      }
      return Transaction.abort();
    }, applyLocally: false);
    if (!claim.committed) {
      throw StateError('Ese nombre de usuario ya está en uso. Prueba con otro.');
    }

    try {
      _requireUid(uid);
      final updates = <String, Object?>{
        'profiles/$currentUid/username': normalized,
        'profiles/$currentUid/usernameLower': normalized,
        'directory/$normalized/$currentUid': {
          'uid': currentUid,
          'username': normalized,
          'usernameLower': normalized,
          'displayName': _text(profile['displayName']),
          'avatarUrl': _text(profile['avatarUrl']),
          'visibility': _text(profile['visibility']),
        },
      };
      await root.update(updates);
      _requireUid(uid);
      if (oldUsername.isNotEmpty && oldUsername != normalized) {
        await root.child('directory/$oldUsername/$currentUid').remove();
        final oldClaimRef = root.child('usernameClaims/$oldUsername');
        final oldClaim = (await oldClaimRef.get()).value;
        if (oldClaim is Map && _text(oldClaim['uid']) == currentUid) {
          await oldClaimRef.remove();
        }
      }
    } catch (_) {
      // Release only a newly acquired reservation if the profile/index update failed.
      if (claim.committed) {
        try {
          final latest = (await claimRef.get()).value;
          if (latest is Map && _text(latest['uid']) == currentUid) {
            await claimRef.remove();
          }
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<List<SocialUser>> searchUsers(String uid, String query) async {
    final currentUid = _requireUid(uid);
    final normalized = query.trim();
    if (normalized.isEmpty) return const [];

    final directory = await _database.ref('social_test/directory').get();
    _requireUid(uid);
    final candidates = <String, SocialUser>{};
    for (final handle in directory.children) {
      final handleName = handle.key;
      if (handleName == null) continue;
      for (final entry in handle.children) {
        final key = entry.key;
        final value = entry.value;
        if (key == null || value is! Map) continue;
        final profile = Map<Object?, Object?>.from(value);
        final user = SocialUser.fromDirectory(handleName, key, profile);
        // Directory reads are broad. Require the authoritative profile record
        // to confirm public visibility before returning any identity.
        if (user.uid == currentUid || user.visibility != 'public') continue;
        if (filterSocialUsers([user], normalized).isNotEmpty) {
          candidates[user.uid] = user;
        }
      }
    }

    final verified = await Future.wait(candidates.values.map((user) async {
      try {
        final snapshot =
            await _database.ref('social_test/profiles/${user.uid}').get();
        final value = snapshot.value;
        if (value is! Map) return null;
        final profile = Map<Object?, Object?>.from(value);
        if (_text(profile['uid']) != user.uid ||
            _text(profile['visibility']) != 'public') {
          return null;
        }
        return user;
      } catch (_) {
        // Private profiles are unreadable under the deployed RTDB rules.
        return null;
      }
    }));
    _requireUid(uid);
    final results = verified.whereType<SocialUser>().toList()
      ..sort((a, b) => a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          ));
    return results.take(50).toList(growable: false);
  }

  @override
  Future<List<SocialPost>> loadFeed(String uid) async {
    final currentUid = _requireUid(uid);
    final root = _database.ref('social_test');
    final byId = <String, SocialPost>{};

    final publicSnapshot = await root
        .child('publicFeed')
        .orderByChild('createdAt')
        .limitToLast(60)
        .get();
    for (final child in publicSnapshot.children) {
      final post = _post(child);
      if (post != null && post.ownerUid.isNotEmpty) {
        byId['${post.ownerUid}:${post.id}'] = post;
      }
    }

    final following = await root.child('following/$currentUid').get();
    final authorUids = <String>{currentUid};
    for (final relation in following.children) {
      final status = relation.child('status').value;
      if (status == 'accepted' && relation.key != null) {
        authorUids.add(relation.key!);
      }
    }
    try {
      final directory = await root.child('directory').get();
      for (final handle in directory.children) {
        for (final profile in handle.children) {
          final visibility = profile.child('visibility').value;
          final profileUid = profile.child('uid').value ?? profile.key;
          if (visibility == 'public' && profileUid is String && profileUid.isNotEmpty) {
            authorUids.add(profileUid);
          }
        }
      }
    } catch (_) {
      // The publicFeed index and accepted follows remain usable without it.
    }
    for (final authorUid in authorUids) {
      final posts = await root
          .child('postsByUser/$authorUid')
          .orderByChild('createdAt')
          .limitToLast(30)
          .get();
      for (final child in posts.children) {
        final post = _post(child);
        if (post == null || post.ownerUid != authorUid) continue;
        // Beta's feed includes private posts from accepted follows.
        byId['${post.ownerUid}:${post.id}'] = post;
      }
    }

    final feed = byId.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return feed.take(60).toList();
  }

  @override
  Future<SocialPost> publishText(String uid, String caption) async {
    final currentUid = _requireUid(uid);
    final cleanCaption = caption.trim().length > 2200
        ? caption.trim().substring(0, 2200)
        : caption.trim();
    if (cleanCaption.isEmpty) {
      throw ArgumentError('Escribe algo antes de publicar.');
    }

    final root = _database.ref('social_test');
    final profileSnapshot = await root.child('profiles/$currentUid').get();
    final profileValue = profileSnapshot.value;
    if (profileValue is! Map) {
      throw StateError(
        'No se pudo cargar el perfil Social. Vuelve a abrir Social e inténtalo de nuevo.',
      );
    }
    final profile = Map<Object?, Object?>.from(profileValue);
    if (_text(profile['uid']) != currentUid) {
      throw StateError('El perfil Social existente no coincide con la sesión.');
    }
    final username = _text(profile['username']);
    final displayName = _text(profile['displayName']);
    if (username.trim().isEmpty || displayName.trim().isEmpty) {
      throw StateError(
        'El perfil Social existente no tiene nombre de usuario y nombre visible; '
        'no se creó ni modificó ningún perfil.',
      );
    }

    _requireUid(uid);
    final postRef = root.child('postsByUser/$currentUid').push();
    final postId = postRef.key;
    if (postId == null || postId.isEmpty) {
      throw StateError('Firebase no generó un identificador para la publicación.');
    }
    final post = SocialPost(
      id: postId,
      ownerUid: currentUid,
      username: username,
      displayName: displayName,
      avatarUrl: _text(profile['avatarUrl']),
      caption: cleanCaption,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      topics: _extractTopics(cleanCaption),
      mediaPath: '',
      mediaType: 'text',
    );

    // Multi-location update keeps Beta's per-user path and public index in the
    // same confirmed RTDB operation. Private profiles only write postsByUser.
    await root.update(betaTextPostUpdates(
      post,
      profileIsPublic: profile['visibility'] == 'public',
    ));
    return post;
  }

  @override
  Future<bool> isLiked(String uid, SocialPost post) async {
    final currentUid = _requireUid(uid);
    final value = await _database
        .ref('social_test/${betaLikePath(post, currentUid)}')
        .get();
    return value.value == true;
  }

  @override
  Future<void> setLiked(String uid, SocialPost post, bool liked) async {
    final currentUid = _requireUid(uid);
    final root = _database.ref('social_test');
    final likeRef = root.child(betaLikePath(post, currentUid));
    final preferenceRef =
        root.child(betaLikedPostPreferencePath(post, currentUid));

    if (liked) {
      await likeRef.set(true);
      await preferenceRef.set(betaLikedPostPreference(post));
      for (final topic in post.topics) {
        await _adjustTopicWeight(root, currentUid, topic, 1);
      }
    } else {
      await likeRef.remove();
      await preferenceRef.remove();
      for (final topic in post.topics) {
        await _adjustTopicWeight(root, currentUid, topic, -1);
      }
    }
  }

  Future<void> _adjustTopicWeight(
    DatabaseReference root,
    String uid,
    String topic,
    int delta,
  ) async {
    await root.child('preferences/$uid/topics/$topic').runTransaction(
      (currentData) {
        final current = currentData is num ? currentData.toInt() : 0;
        return Transaction.success((current + delta).clamp(0, 0x7fffffff));
      },
    );
  }

  SocialPost? _post(DataSnapshot snapshot) {
    final key = snapshot.key;
    final value = snapshot.value;
    if (key == null || value is! Map) return null;
    return SocialPost.fromMap(key, Map<Object?, Object?>.from(value));
  }
}

List<String> _extractTopics(String text) {
  final topics = <String>[];
  final matches = RegExp(r'#([\p{L}\p{N}_]{2,32})', unicode: true)
      .allMatches(text.toLowerCase());
  for (final match in matches) {
    final topic = match.group(1);
    if (topic != null && !topics.contains(topic)) topics.add(topic);
    if (topics.length == 12) break;
  }
  return topics;
}

List<SocialPostMedia> _socialMediaItems(Object? value) {
  final rawItems = value is List
      ? value
      : value is Map
          ? value.values.toList()
          : const <Object?>[];
  return rawItems.whereType<Map>().map((item) {
    final path = _text(item['mediaPath']);
    if (path.isEmpty) return null;
    return SocialPostMedia(
      mediaPath: path,
      mediaType: _text(item['mediaType']).isEmpty
          ? 'image'
          : _text(item['mediaType']),
      mimeType: _text(item['mimeType']),
    );
  }).whereType<SocialPostMedia>().toList();
}

String newSocialHandleCandidate(String displayName, String uid, {int suffixLength = 6}) {
  if (suffixLength < 1 || suffixLength > 16) {
    throw ArgumentError.value(suffixLength, 'suffixLength');
  }
  final base = displayName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
  final uidPart = uid.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (uidPart.isEmpty) throw ArgumentError.value(uid, 'uid');
  final suffix = uidPart.length >= suffixLength
      ? uidPart.substring(0, suffixLength)
      : uidPart;
  final room = 20 - suffix.length - 1;
  if (room < 1) throw ArgumentError.value(uid, 'uid');
  final stableBase = base.length >= 3 ? base : 'user';
  final baseLength = stableBase.length < room ? stableBase.length : room;
  return '${stableBase.substring(0, baseLength)}_$suffix';
}

String normalizeSocialUsername(String username) {
  final normalized = username.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
  if (!RegExp(r'^[a-z0-9._]{3,20}$').hasMatch(normalized)) {
    throw ArgumentError('Usa de 3 a 20 caracteres: letras, números, punto o guion bajo.');
  }
  return normalized;
}

String _text(Object? value) => value is String ? value : '';
int _number(Object? value) => value is num ? value.toInt() : 0;



