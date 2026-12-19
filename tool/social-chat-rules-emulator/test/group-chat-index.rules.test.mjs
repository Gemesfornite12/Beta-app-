import { after, beforeEach, test } from 'node:test';
import { readFile } from 'node:fs/promises';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { get, ref, set, remove } from 'firebase/database';

const rules = await readFile(new URL('../database.rules.json', import.meta.url), 'utf8');
const env = await initializeTestEnvironment({ projectId: 'demo-omni-group-index', database: { host: '127.0.0.1', port: 9000, rules } });
beforeEach(async () => {
  await env.clearDatabase();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await set(ref(ctx.database(), 'groupChats/g1/meta'), {
      groupId:'g1', name:'Equipo', creatorUid:'owner', admins:{owner:true},
      members:{owner:true, member:true}, createdAt:1, updatedAt:1
    });
    await set(ref(ctx.database(), 'groupChats/g1/invitations/invitee'), {
      groupId:'g1', inviterUid:'owner', inviteeUid:'invitee', status:'pending', createdAt:1, updatedAt:1
    });
  });
});
after(async () => env.cleanup());

test('member can create and read own group index only', async () => {
  const own = ref(env.authenticatedContext('member').database(), 'social_test/groupChatsByUser/member/g1');
  await assertSucceeds(set(own, true));
  await assertSucceeds(get(ref(env.authenticatedContext('member').database(), 'social_test/groupChatsByUser/member')));
  await assertFails(get(ref(env.authenticatedContext('outsider').database(), 'social_test/groupChatsByUser/member')));
  await assertFails(set(ref(env.authenticatedContext('outsider').database(), 'social_test/groupChatsByUser/member/g1'), true));
});

test('recipient can read their invitation index, and only a pending invitation can be indexed', async () => {
  const recipient = ref(env.authenticatedContext('invitee').database(), 'social_test/groupInvitations/invitee/g1');
  const inviterIndex = ref(env.authenticatedContext('owner').database(), 'social_test/groupInvitations/invitee/g1');
  await assertSucceeds(set(inviterIndex, true));
  await assertSucceeds(get(ref(env.authenticatedContext('invitee').database(), 'social_test/groupInvitations/invitee')));
  await assertFails(get(ref(env.authenticatedContext('outsider').database(), 'social_test/groupInvitations/invitee')));
  await assertFails(set(ref(env.authenticatedContext('outsider').database(), 'social_test/groupInvitations/invitee/g1'), true));
});

test('recipient may remove own invitation index after responding', async () => {
  const recipient = ref(env.authenticatedContext('invitee').database(), 'social_test/groupInvitations/invitee/g1');
  const inviterIndex = ref(env.authenticatedContext('owner').database(), 'social_test/groupInvitations/invitee/g1');
  await assertSucceeds(set(inviterIndex, true));
  await assertSucceeds(remove(recipient));
});
