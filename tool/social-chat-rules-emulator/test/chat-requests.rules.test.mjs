import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { get, getDatabase, ref, remove, set, update } from 'firebase/database';

const rules = await readFile(new URL('../database.rules.json', import.meta.url), 'utf8');
const env = await initializeTestEnvironment({
  projectId: 'demo-omni-social-rules',
  database: { host: '127.0.0.1', port: 9000, rules }
});

beforeEach(async () => {
  await env.clearDatabase();
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(getDatabase(context), 'social_test/profiles/target'), { visibility: 'public' });
    await set(ref(getDatabase(context), 'social_test/profiles/private-target'), { visibility: 'private' });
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
  ref(getDatabase(env.authenticatedContext(uid)), `social_test/chatRequests/${target}/requester`);

test('requester can create pending request to a public profile', async () => {
  await assertSucceeds(set(requestRef('requester'), requestData()));
});

test('third party cannot read request; requester and recipient can', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(getDatabase(context), 'social_test/chatRequests/target/requester'), requestData());
  });
  await assertSucceeds(get(requestRef('requester')));
  await assertSucceeds(get(ref(getDatabase(env.authenticatedContext('target')), 'social_test/chatRequests/target/requester')));
  await assertFails(get(ref(getDatabase(env.authenticatedContext('outsider')), 'social_test/chatRequests/target/requester')));
});

test('requester cannot edit or accept own request', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(getDatabase(context), 'social_test/chatRequests/target/requester'), requestData());
  });
  await assertFails(update(requestRef('requester'), { message: 'edited', updatedAt: 2000 }));
  await assertFails(update(requestRef('requester'), { status: 'accepted', updatedAt: 2000 }));
});

test('recipient may accept or reject once without changing immutable fields', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(getDatabase(context), 'social_test/chatRequests/target/requester'), requestData());
  });
  const recipientRef = ref(getDatabase(env.authenticatedContext('target')), 'social_test/chatRequests/target/requester');
  await assertSucceeds(update(recipientRef, { status: 'accepted', updatedAt: 2000 }));
  await assertFails(update(recipientRef, { status: 'rejected', updatedAt: 3000 }));
});

test('recipient cannot alter message or creation timestamp', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(getDatabase(context), 'social_test/chatRequests/target/requester'), requestData());
  });
  const recipientRef = ref(getDatabase(env.authenticatedContext('target')), 'social_test/chatRequests/target/requester');
  await assertFails(update(recipientRef, { status: 'accepted', message: 'changed', updatedAt: 2000 }));
  await assertFails(update(recipientRef, { status: 'accepted', createdAt: 2000, updatedAt: 2000 }));
});

test('rejects self requests, private targets, spoofed UIDs and extra fields', async () => {
  await assertFails(set(requestRef('requester', 'private-target'), requestData({ targetUid: 'private-target' })));
  await assertFails(set(ref(getDatabase(env.authenticatedContext('requester')), 'social_test/chatRequests/requester/requester'), requestData({ targetUid: 'requester' })));
  await assertFails(set(requestRef('requester'), requestData({ requesterUid: 'victim' })));
  await assertFails(set(requestRef('requester'), requestData({ unexpected: true })));
});

test('either participant may delete; outsider cannot delete', async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await set(ref(getDatabase(context), 'social_test/chatRequests/target/requester'), requestData());
  });
  await assertFails(remove(ref(getDatabase(env.authenticatedContext('outsider')), 'social_test/chatRequests/target/requester')));
  await assertSucceeds(remove(ref(getDatabase(env.authenticatedContext('target')), 'social_test/chatRequests/target/requester')));
});
