import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { get, ref, remove, set, update } from 'firebase/database';

const rules = await readFile(new URL('../database.rules.json', import.meta.url), 'utf8');
const env = await initializeTestEnvironment({
  projectId: 'demo-omni-social-rules',
  database: { host: '127.0.0.1', port: 9000, rules }
});

beforeEach(async () => {
  await env.clearDatabase();
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(context.database(), 'social_test/profiles/target'), { visibility: 'public' });
    await set(ref(context.database(), 'social_test/profiles/private-target'), { visibility: 'private' });
  });
});
after(async () => env.cleanup());

const requestData = (overrides = {}) => ({
  requesterUid: 'requester',
  targetUid: 'target',
  status: 'pending',
  createdAt: 1000,
  updatedAt: 1000,
  message: 'Hola',
  ...overrides
});
const requestRef = (uid, target = 'target') =>
  ref(env.authenticatedContext(uid).database(), `social_test/chatRequests/${target}/requester`);

const acceptedMeta = {
  participantA: 'requester',
  participantB: 'target',
  members: { requester: true, target: true },
  createdAt: 2000,
  updatedAt: 2000
};
const privateMetaRef = (uid, chatId = 'requester__target') =>
  ref(env.authenticatedContext(uid).database(), `privateChats/${chatId}/meta`);
const privateMessagesRef = (uid) =>
  ref(env.authenticatedContext(uid).database(), 'privateChats/requester__target/messages/message-1');
const privatePresenceRef = (uid, owner = uid) =>
  ref(env.authenticatedContext(uid).database(), `privateChats/requester__target/presence/${owner}`);
const privateTypingRef = (uid, owner = uid) =>
  ref(env.authenticatedContext(uid).database(), `privateChats/requester__target/typing/${owner}`);

async function seedAcceptedConversation() {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(context.database(), 'social_test/chatRequests/target/requester'),
      requestData({ status: 'accepted', updatedAt: 2000 }));
    await set(ref(context.database(), 'privateChats/requester__target/meta'), acceptedMeta);
  });
}

test('private conversation metadata can only be created after an accepted request', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(context.database(), 'social_test/chatRequests/target/requester'),
      requestData({ status: 'accepted', updatedAt: 2000 }));
  });
  await assertSucceeds(set(privateMetaRef('target'), acceptedMeta));
  await assertFails(get(privateMetaRef('outsider')));
  await assertSucceeds(get(privateMetaRef('requester')));
  await assertFails(set(privateMetaRef('requester', 'chat-with-outsider'), {
    ...acceptedMeta,
    members: { requester: true, target: true, outsider: true }
  }));
});

test('pending requests cannot create a private conversation', async () => {
  await assertFails(set(privateMetaRef('requester'), acceptedMeta));
});

test('only conversation members can read or send immutable private messages', async () => {
  await seedAcceptedConversation();
  const message = { senderUid: 'requester', text: 'Hola', timestamp: 3000 };
  await assertSucceeds(set(privateMessagesRef('requester'), message));
  await assertFails(set(privateMessagesRef('requester'), {
    senderUid: 'requester', text: '', timestamp: 3001
  }));
  await assertFails(get(privateMessagesRef('outsider')));
  await assertFails(set(privateMessagesRef('outsider'), {
    senderUid: 'outsider', text: 'Intrusión', timestamp: 3001
  }));
  await assertFails(set(privateMessagesRef('target'), {
    senderUid: 'requester', text: 'Suplantación', timestamp: 3002
  }));
});

test('only conversation participants can read presence and last-seen data', async () => {
  await seedAcceptedConversation();
  await assertSucceeds(set(privatePresenceRef('requester'), {
    online: true, lastSeen: 3000
  }));
  await assertSucceeds(get(privatePresenceRef('target', 'requester')));
  await assertFails(get(privatePresenceRef('outsider', 'requester')));
});

test('a participant can update only their own presence record', async () => {
  await seedAcceptedConversation();
  await assertSucceeds(set(privatePresenceRef('requester'), {
    online: false, lastSeen: 4000
  }));
  await assertFails(set(privatePresenceRef('requester', 'target'), {
    online: false, lastSeen: 4000
  }));
});

test('only conversation participants can read typing indicators', async () => {
  await seedAcceptedConversation();
  await assertSucceeds(set(privateTypingRef('requester'), {
    isTyping: true, updatedAt: 3000
  }));
  await assertSucceeds(get(privateTypingRef('target', 'requester')));
  await assertFails(get(privateTypingRef('outsider', 'requester')));
});

test('a participant cannot publish typing state for the other participant', async () => {
  await seedAcceptedConversation();
  await assertFails(set(privateTypingRef('requester', 'target'), {
    isTyping: true, updatedAt: 3000
  }));
});

test('outsiders cannot write presence or typing even with a known conversation ID', async () => {
  await seedAcceptedConversation();
  await assertFails(set(privatePresenceRef('outsider'), {
    online: true, lastSeen: 3000
  }));
  await assertFails(set(privateTypingRef('outsider'), {
    isTyping: true, updatedAt: 3000
  }));
});

test('requester can create pending request to a public profile', async () => {
  await assertSucceeds(set(requestRef('requester'), requestData()));
});

test('recipient can listen to inbox parent; requester and outsiders cannot read the whole inbox', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(context.database(), 'social_test/chatRequests/target/requester'), requestData());
  });
  const recipientInbox = ref(
    env.authenticatedContext('target').database(),
    'social_test/chatRequests/target'
  );
  const requesterInbox = ref(
    env.authenticatedContext('requester').database(),
    'social_test/chatRequests/target'
  );
  const outsiderInbox = ref(
    env.authenticatedContext('outsider').database(),
    'social_test/chatRequests/target'
  );
  await assertSucceeds(get(recipientInbox));
  await assertFails(get(requesterInbox));
  await assertFails(get(outsiderInbox));
  await assertSucceeds(get(requestRef('requester')));
});

test('third party cannot read request; requester and recipient can', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(context.database(), 'social_test/chatRequests/target/requester'), requestData());
  });
  await assertSucceeds(get(requestRef('requester')));
  await assertSucceeds(get(ref(env.authenticatedContext('target').database(), 'social_test/chatRequests/target/requester')));
  await assertFails(get(ref(env.authenticatedContext('outsider').database(), 'social_test/chatRequests/target/requester')));
});

test('requester cannot edit or accept own request', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(context.database(), 'social_test/chatRequests/target/requester'), requestData());
  });
  await assertFails(update(requestRef('requester'), { message: 'edited', updatedAt: 2000 }));
  await assertFails(update(requestRef('requester'), { status: 'accepted', updatedAt: 2000 }));
});

test('recipient may accept or reject once without changing immutable fields', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(context.database(), 'social_test/chatRequests/target/requester'), requestData());
  });
  const recipientRef = ref(env.authenticatedContext('target').database(), 'social_test/chatRequests/target/requester');
  await assertSucceeds(update(recipientRef, { status: 'accepted', updatedAt: 2000 }));
  await assertFails(update(recipientRef, { status: 'rejected', updatedAt: 3000 }));
});

test('recipient cannot alter message or creation timestamp', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(context.database(), 'social_test/chatRequests/target/requester'), requestData());
  });
  const recipientRef = ref(env.authenticatedContext('target').database(), 'social_test/chatRequests/target/requester');
  await assertFails(update(recipientRef, { status: 'accepted', message: 'changed', updatedAt: 2000 }));
  await assertFails(update(recipientRef, { status: 'accepted', createdAt: 2000, updatedAt: 2000 }));
});

test('rejects self requests, private targets, spoofed UIDs and extra fields', async () => {
  await assertFails(set(requestRef('requester', 'private-target'), requestData({ targetUid: 'private-target' })));
  await assertFails(set(ref(env.authenticatedContext('requester').database(), 'social_test/chatRequests/requester/requester'), requestData({ targetUid: 'requester' })));
  await assertFails(set(requestRef('requester'), requestData({ requesterUid: 'victim' })));
  await assertFails(set(requestRef('requester'), requestData({ unexpected: true })));
});

test('either participant may delete; outsider cannot delete', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(context.database(), 'social_test/chatRequests/target/requester'), requestData());
  });
  await assertFails(remove(ref(env.authenticatedContext('outsider').database(), 'social_test/chatRequests/target/requester')));
  await assertSucceeds(remove(ref(env.authenticatedContext('target').database(), 'social_test/chatRequests/target/requester')));
});
