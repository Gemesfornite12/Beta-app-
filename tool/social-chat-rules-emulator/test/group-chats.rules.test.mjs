import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { get, ref, set, update, remove, onDisconnect } from 'firebase/database';

const rules = await readFile(new URL('../database.rules.json', import.meta.url), 'utf8');
const env = await initializeTestEnvironment({
  projectId: 'demo-omni-group-rules',
  database: { host: '127.0.0.1', port: 9000, rules }
});

const db = (uid) => env.authenticatedContext(uid).database();
const groupPath = 'groupChats/group-1';
const meta = {
  groupId: 'group-1',
  name: 'Equipo',
  creatorUid: 'owner',
  admins: { owner: true },
  members: { owner: true },
  createdAt: 1000,
  updatedAt: 1000
};
const invite = (uid, overrides = {}) => ({
  groupId: 'group-1',
  inviterUid: 'owner',
  inviteeUid: uid,
  status: 'pending',
  createdAt: 1100,
  updatedAt: 1100,
  ...overrides
});
const seedGroup = async () => env.withSecurityRulesDisabled(async (ctx) => {
  await set(ref(ctx.database(), groupPath + '/meta'), meta);
});
const seedMember = async () => env.withSecurityRulesDisabled(async (ctx) => {
  await set(ref(ctx.database(), groupPath + '/meta/members/member'), true);
});
const groupRef = (uid, path) => ref(db(uid), groupPath + '/' + path);

beforeEach(async () => {
  await env.clearDatabase();
  await seedGroup();
});
after(async () => env.cleanup());

test('creator can create a group with itself as sole initial member and admin', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await remove(ref(ctx.database(), groupPath));
  });
  await assertSucceeds(set(groupRef('owner', 'meta'), {
    groupId: 'group-1', name: 'Equipo', creatorUid: 'owner',
    admins: { owner: true }, members: { owner: true },
    createdAt: 1000, updatedAt: 1000
  }));
  await assertFails(set(groupRef('attacker', 'meta'), {
    groupId: 'group-1', name: 'Falso', creatorUid: 'owner',
    admins: { owner: true }, members: { owner: true, attacker: true },
    createdAt: 1000, updatedAt: 1000
  }));
  await env.withSecurityRulesDisabled(async (ctx) => {
    await remove(ref(ctx.database(), groupPath));
  });
  await assertFails(set(groupRef('owner', 'meta'), {
    groupId: 'group-1', name: 'Admin fantasma', creatorUid: 'owner',
    admins: { owner: true, attacker: true }, members: { owner: true },
    createdAt: 1000, updatedAt: 1000
  }));
});

test('only a group admin can invite another user and the invitee can read their invitation', async () => {
  await assertSucceeds(set(groupRef('owner', 'invitations/member'), invite('member')));
  await assertSucceeds(get(groupRef('member', 'invitations/member')));
  await assertFails(get(groupRef('outsider', 'invitations/member')));
  await assertFails(set(groupRef('member', 'invitations/outsider'), invite('outsider', { inviterUid: 'member' })));
});

test('invitee can accept an invitation and add only their own membership', async () => {
  await assertSucceeds(set(groupRef('owner', 'invitations/member'), invite('member')));
  await assertSucceeds(update(groupRef('member', 'invitations/member'), {
    status: 'accepted', updatedAt: 1200
  }));
  await assertSucceeds(set(groupRef('member', 'meta/members/member'), true));
  await assertFails(set(groupRef('outsider', 'meta/members/outsider'), true));
  await assertFails(set(groupRef('member', 'meta/members/outsider'), true));
});

test('only current members can read and send group messages', async () => {
  await seedMember();
  const message = { senderUid: 'member', text: 'Hola grupo', timestamp: 1300 };
  await assertSucceeds(set(groupRef('member', 'messages/m1'), message));
  await assertFails(get(groupRef('outsider', 'messages')));
  await assertFails(set(groupRef('outsider', 'messages/m2'), {
    senderUid: 'outsider', text: 'Intrusión', timestamp: 1301
  }));
  await assertFails(set(groupRef('member', 'messages/m3'), {
    senderUid: 'owner', text: 'Suplantación', timestamp: 1302
  }));
});

test('admin can remove a member and removed member immediately loses message access', async () => {
  await seedMember();
  await assertSucceeds(remove(groupRef('owner', 'meta/members/member')));
  await assertFails(get(groupRef('member', 'messages')));
  await assertFails(set(groupRef('member', 'messages/after-kick'), {
    senderUid: 'member', text: 'Aún puedo escribir', timestamp: 1400
  }));
  await assertSucceeds(get(groupRef('owner', 'meta')));
});

test('ordinary member cannot remove another member or promote itself to admin', async () => {
  await seedMember();
  await assertFails(remove(groupRef('member', 'meta/members/owner')));
  await assertFails(set(groupRef('member', 'meta/admins/member'), true));
});

test('creator cannot be removed from membership', async () => {
  await assertFails(remove(groupRef('owner', 'meta/members/owner')));
});

test('only current members can read and update their own presence and typing', async () => {
  await seedMember();
  await assertSucceeds(set(groupRef('member', 'presence/member'), { online: true, lastSeen: 1500 }));
  await assertSucceeds(set(groupRef('member', 'typing/member'), { isTyping: true, updatedAt: 1500 }));
  await assertFails(get(groupRef('outsider', 'presence/member')));
  await assertFails(set(groupRef('member', 'typing/owner'), { isTyping: true, updatedAt: 1500 }));
  await assertFails(set(groupRef('outsider', 'presence/outsider'), { online: true, lastSeen: 1500 }));
});

test('member can register onDisconnect to publish offline status and lastSeen', async () => {
  await seedMember();
  const presenceRef = groupRef('member', 'presence/member');
  await assertSucceeds(set(presenceRef, { online: true, lastSeen: 1500 }));
  await assertSucceeds(onDisconnect(presenceRef).set({ online: false, lastSeen: 1600 }));
  await assertSucceeds(set(presenceRef, { online: false, lastSeen: 1600 }));
  await assertSucceeds(get(presenceRef));
});

test('admin must remove own admin role before leaving; stale admin flag grants no privileges', async () => {
  await seedMember();
  await assertSucceeds(set(groupRef('owner', 'meta/admins/member'), true));
  await assertSucceeds(remove(groupRef('member', 'meta/admins/member')));
  await assertSucceeds(remove(groupRef('member', 'meta/members/member')));
  await assertFails(set(groupRef('member', 'invitations/outsider'), invite('outsider', { inviterUid: 'member' })));
  await assertFails(get(groupRef('member', 'invitations')));
  await assertFails(remove(groupRef('member', 'meta')));
});
