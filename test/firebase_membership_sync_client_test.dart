import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:omnistudio_flutter_prototype/chat/firebase_membership_sync_client.dart';

void main() {
  const operationId = '123e4567-e89b-42d3-a456-426614174000';
  final fixedTime = DateTime.utc(2026, 12, 23, 2, 0);

  test('sends membership events only to the exact Sara Staging Worker', () async {
    Uri? requestedUri;
    Map<String, String>? headers;
    Map<String, dynamic>? payload;
    final client = FirebaseMembershipSyncClient(
      currentUidProvider: () => 'invitee_uid',
      tokenProvider: () async => 'firebase-id-token',
      operationIdGenerator: () => operationId,
      clock: () => fixedTime,
      post: (uri, {headers: requestHeaders, body}) async {
        requestedUri = uri;
        headers = requestHeaders;
        payload = jsonDecode(body as String) as Map<String, dynamic>;
        return http.Response(jsonEncode({'ok': true, 'operation_id': operationId, 'revision': 3}), 200);
      },
    );

    final revision = await client.apply(
      uid: 'invitee_uid',
      groupId: 'group_1',
      memberUid: 'invitee_uid',
      eventType: 'membership_added',
    );

    expect(revision, 3);
    expect(requestedUri!.scheme, 'https');
    expect(requestedUri!.host, 'ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev');
    expect(requestedUri!.path, '/v1/stream-sync/membership-operation');
    expect(headers!['authorization'], 'Bearer firebase-id-token');
    expect(payload, {
      'operation_id': operationId,
      'group_id': 'group_1',
      'member_uid': 'invitee_uid',
      'event_type': 'membership_added',
      'occurred_at': fixedTime.toIso8601String(),
    });
  });

  test('reuses the same operation ID and timestamp after a retryable server failure', () async {
    final bodies = <Map<String, dynamic>>[];
    var attempts = 0;
    final client = FirebaseMembershipSyncClient(
      currentUidProvider: () => 'actor_uid',
      tokenProvider: () async => 'firebase-id-token',
      operationIdGenerator: () => operationId,
      clock: () => fixedTime,
      post: (uri, {headers, body}) async {
        bodies.add(jsonDecode(body as String) as Map<String, dynamic>);
        attempts += 1;
        if (attempts == 1) return http.Response('{"error":"membership_outbox_unavailable"}', 503);
        return http.Response('{"ok":true,"operation_id":"$operationId","revision":4}', 200);
      },
    );

    await expectLater(
      client.apply(uid: 'actor_uid', groupId: 'group_1', memberUid: 'target_uid', eventType: 'membership_removed'),
      throwsA(isA<StateError>()),
    );
    final revision = await client.apply(
      uid: 'actor_uid',
      groupId: 'group_1',
      memberUid: 'target_uid',
      eventType: 'membership_removed',
    );

    expect(revision, 4);
    expect(bodies, hasLength(2));
    expect(bodies[0], bodies[1]);
  });

  test('rejects a caller UID mismatch before sending any request', () async {
    var calls = 0;
    final client = FirebaseMembershipSyncClient(
      currentUidProvider: () => 'different_uid',
      tokenProvider: () async => 'firebase-id-token',
      operationIdGenerator: () => operationId,
      post: (uri, {headers, body}) async {
        calls += 1;
        return http.Response('{}', 200);
      },
    );
    await expectLater(
      client.apply(uid: 'actor_uid', groupId: 'group_1', memberUid: 'target_uid', eventType: 'membership_removed'),
      throwsA(isA<StateError>()),
    );
    expect(calls, 0);
  });

  test('does not allow membership additions for another UID or unsupported event types', () async {
    final client = FirebaseMembershipSyncClient(
      currentUidProvider: () => 'actor_uid',
      tokenProvider: () async => 'firebase-id-token',
      operationIdGenerator: () => operationId,
      post: (uri, {headers, body}) async => http.Response('{}', 200),
    );
    await expectLater(
      client.apply(uid: 'actor_uid', groupId: 'group_1', memberUid: 'other_uid', eventType: 'membership_added'),
      throwsA(isA<ArgumentError>()),
    );
    await expectLater(
      client.apply(uid: 'actor_uid', groupId: 'group_1', memberUid: 'other_uid', eventType: 'delete_channel'),
      throwsA(isA<ArgumentError>()),
    );
  });
}
