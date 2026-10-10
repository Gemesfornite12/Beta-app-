import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

const omniRealtimeDatabaseUrl =
    'https://omnistudio-caaf5-default-rtdb.firebaseio.com';

class ChatChannel {
  const ChatChannel({
    required this.id,
    required this.name,
    this.description = '',
    this.iconEmoji = '💬',
    this.isDirect = false,
    this.isGroup = false,
    this.lastMessage = '',
    this.lastMessageTimestamp = 0,
    String creatorEmail = '',
    List<Object?> members = const [],
  })  : _membershipCreatorEmail = creatorEmail,
        _membershipMembers = members;

  final String id;
  final String name;
  final String description;
  final String iconEmoji;
  final bool isDirect;
  final bool isGroup;
  final String lastMessage;
  final int lastMessageTimestamp;
  final String _membershipCreatorEmail;
  final List<Object?> _membershipMembers;

  factory ChatChannel.fromMap(String key, Map<Object?, Object?> map) =>
      ChatChannel.fromData(key, map);

  bool includesEmail(String email) {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) return false;
    return _membershipMembers.any((member) {
          if (member is Map) {
            return _string(member['email']).trim().toLowerCase() ==
                normalizedEmail;
          }
          return false;
        }) ||
        _membershipCreatorEmail.trim().toLowerCase() == normalizedEmail;
  }

  static ChatChannel fromData(String key, Map<Object?, Object?> map) =>
      ChatChannel(
        id: _string(map['id']).isEmpty ? key : _string(map['id']),
        name: _string(map['name']),
        description: _string(map['description']),
        iconEmoji: _string(map['iconEmoji']).isEmpty
            ? '💬'
            : _string(map['iconEmoji']),
        isDirect: map['isDirect'] == true,
        isGroup: map['isGroup'] == true,
        lastMessage: _string(map['lastMessage']),
        lastMessageTimestamp: _integer(map['lastMessageTimestamp']),
        creatorEmail: _string(map['creatorEmail']),
        members: _asMembers(map['members']),
      );
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.channelId,
    required this.senderName,
    required this.senderEmail,
    required this.text,
    required this.timestamp,
    this.mediaType = '',
    this.mediaUrl,
    this.mediaThumbnail,
    this.deliveryStatus = 'enviado',
    this.reactions = '',
  });

  final String id;
  final String channelId;
  final String senderName;
  final String senderEmail;
  final String text;
  final int timestamp;
  final String mediaType;
  final String? mediaUrl;
  final String? mediaThumbnail;
  final String deliveryStatus;
  final String reactions;

  factory ChatMessage.fromMap(
    String key,
    String channelId,
    Map<Object?, Object?> map,
  ) => ChatMessage(
        id: _string(map['firestoreId']).isEmpty
            ? key
            : _string(map['firestoreId']),
        channelId: _string(map['channelId']).isEmpty
            ? channelId
            : _string(map['channelId']),
        senderName: _string(map['senderName']).isEmpty
            ? 'Usuario'
            : _string(map['senderName']),
        senderEmail: _string(map['senderEmail']),
        text: _string(map['text']),
        timestamp: _integer(map['timestamp']),
        mediaType: _string(map['mediaType']),
        mediaUrl: _nullableString(map['mediaUrl']),
        mediaThumbnail: _nullableString(map['mediaThumbnail']),
        deliveryStatus: _string(map['deliveryStatus']).isEmpty
            ? 'enviado'
            : _string(map['deliveryStatus']),
        reactions: _string(map['reactions']),
      );
}

abstract interface class ChatRepository {
  Future<List<ChatChannel>> loadChannels(String uid);
  Future<List<ChatMessage>> loadMessages(String uid, String channelId);
}

/// Read-only adapter for the current Beta schema: RTDB is primary and
/// `chat_channels/{channelId}/messages` in Firestore is the compatibility
/// fallback. No writes, demo identities, or profile creation are performed.
class FirebaseChatRepository implements ChatRepository {
  FirebaseChatRepository({
    FirebaseAuth? auth,
    FirebaseDatabase? realtimeDatabase,
    FirebaseFirestore? firestore,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _realtimeDatabase = realtimeDatabase ??
            FirebaseDatabase.instanceFor(
              app: FirebaseAuth.instance.app,
              databaseURL: omniRealtimeDatabaseUrl,
            ),
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseDatabase _realtimeDatabase;
  final FirebaseFirestore _firestore;

  String _requireEmailForUid(String uid) {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw StateError('La sesión cambió; vuelve a abrir Chat.');
    }
    return user.email?.trim() ?? '';
  }

  @override
  Future<List<ChatChannel>> loadChannels(String uid) async {
    final email = _requireEmailForUid(uid);
    final byId = <String, ChatChannel>{};
    try {
      final snapshot = await _realtimeDatabase.ref('chats').get();
      for (final child in snapshot.children) {
        final value = child.value;
        if (child.key == null || value is! Map) continue;
        final channel = ChatChannel.fromData(
          child.key!,
          Map<Object?, Object?>.from(value),
        );
        if (channel.name.isNotEmpty && channel.includesEmail(email)) {
          byId[channel.id] = channel;
        }
      }
    } catch (_) {
      // Firestore fallback below follows the existing Beta compatibility path.
    }
    if (byId.isEmpty) {
      try {
        final snapshot = await _firestore.collection('chat_channels').get();
        for (final doc in snapshot.docs) {
          final channel = ChatChannel.fromData(
            doc.id,
            Map<Object?, Object?>.from(doc.data()),
          );
          if (channel.name.isNotEmpty && channel.includesEmail(email)) {
            byId[channel.id] = channel;
          }
        }
      } catch (_) {
        if (byId.isEmpty) rethrow;
      }
    }
    final channels = byId.values.toList()
      ..sort((a, b) => b.lastMessageTimestamp.compareTo(a.lastMessageTimestamp));
    return channels;
  }

  @override
  Future<List<ChatMessage>> loadMessages(String uid, String channelId) async {
    _requireEmailForUid(uid);
    try {
      final snapshot = await _realtimeDatabase
          .ref('chats/$channelId/messages')
          .get();
      final messages = snapshot.children
          .where((child) => child.key != null && child.value is Map)
          .map((child) => ChatMessage.fromMap(
                child.key!,
                channelId,
                Map<Object?, Object?>.from(child.value as Map),
              ))
          .toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      if (messages.isNotEmpty) return messages;
    } catch (_) {
      // Try the legacy Firestore collection when RTDB is unavailable.
    }
    final snapshot = await _firestore
        .collection('chat_channels')
        .doc(channelId)
        .collection('messages')
        .orderBy('timestamp')
        .get();
    return snapshot.docs
        .map((doc) => ChatMessage.fromMap(
              doc.id,
              channelId,
              Map<Object?, Object?>.from(doc.data()),
            ))
        .toList();
  }
}

String _string(Object? value) => value is String ? value : '';
String? _nullableString(Object? value) => value is String ? value : null;
int _integer(Object? value) => value is num ? value.toInt() : 0;
List<Object?> _asMembers(Object? value) =>
    value is List ? value.cast<Object?>() : const [];
