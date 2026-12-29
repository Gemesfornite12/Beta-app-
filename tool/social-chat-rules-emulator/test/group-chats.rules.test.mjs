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
const privatePath = 'privateChats/private-1';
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
const groupRef = (uid, path) => ref(db(uid), groupPath + '/' + path);
const seedMember = async (uid = 'member') => env.withSecurityRulesDisabled(async (ctx) => {
  await set(ref(ctx.database(), groupPath + '/meta/members/' + uid), true);
});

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


test('private-chat members can read and write only their own presence and typing', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await set(ref(ctx.database(), 'privateChats/private-1/meta'), {
      participantA: 'member-a', participantB: 'member-b',
      members: { 'member-a': true, 'member-b': true }, createdAt: 10, updatedAt: 10
    });
  });
  await assertSucceeds(set(ref(db('member-a'), 'privateChats/private-1/presence/member-a'), { online: true, lastSeen: 20 }));
  await assertSucceeds(set(ref(db('member-a'), 'privateChats/private-1/typing/member-a'), { isTyping: true, updatedAt: 20 }));
  await assertSucceeds(get(ref(db('member-b'), 'privateChats/private-1/presence/member-a')));
  await assertSucceeds(get(ref(db('member-b'), 'privateChats/private-1/typing/member-a')));
  await assertFails(set(ref(db('member-a'), 'privateChats/private-1/presence/member-b'), { online: true, lastSeen: 20 }));
  await assertFails(set(ref(db('member-a'), 'privateChats/private-1/typing/member-b'), { isTyping: true, updatedAt: 20 }));
  await assertFails(get(ref(db('outsider'), 'privateChats/private-1/presence/member-a')));
  await assertFails(get(ref(db('outsider'), 'privateChats/private-1/typing/member-a')));
});


test('private chat members can read and write only their own presence and typing', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await set(ref(ctx.database(), privatePath + '/meta'), {
      participantA: 'member-a', participantB: 'member-b',
      members: { 'member-a': true, 'member-b': true }, createdAt: 10, updatedAt: 10
    });
  });
  await assertSucceeds(set(ref(db('member-a'), privatePath + '/presence/member-a'), { online: true, lastSeen: 20 }));
  await assertSucceeds(set(ref(db('member-a'), privatePath + '/typing/member-a'), { isTyping: true, updatedAt: 20 }));
  await assertSucceeds(get(ref(db('member-b'), privatePath + '/presence/member-a')));
  await assertSucceeds(get(ref(db('member-b'), privatePath + '/typing/member-a')));
  await assertFails(set(ref(db('member-a'), privatePath + '/presence/member-b'), { online: true, lastSeen: 20 }));
  await assertFails(set(ref(db('member-a'), privatePath + '/typing/member-b'), { isTyping: true, updatedAt: 20 }));
  await assertFails(get(ref(db('outsider'), privatePath + '/presence/member-a')));
  await assertFails(get(ref(db('outsider'), privatePath + '/typing/member-a')));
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

test('current group members can send attachment-only media with valid metadata', async () => {
  await seedMember();
  const cases = [
    ['image', 'photo.jpg'], ['video', 'clip.mp4'], ['gif', 'reaction.gif'],
    ['document', 'report.pdf'], ['audio', 'voice.ogg'],
  ];
  for (const [mediaType, fileName] of cases) {
    const payload = {
      senderUid: 'member', text: '', timestamp: 1300,
      mediaType, mediaUrl: `https://media.example/${fileName}`, fileName,
    };
    if (mediaType === 'video') payload.mediaThumbnail = 'https://media.example/clip.jpg';
    if (mediaType === 'image' || mediaType === 'gif') payload.mediaThumbnail = payload.mediaUrl;
    if (mediaType === 'audio') {
      payload.audioDurationMs = 2400;
      payload.audioWaveform = [0.1, 0.5, 0.9];
    }
    await assertSucceeds(set(groupRef('member', `messages/media-${mediaType}`), payload));
  }
});

test('group media requires HTTPS, a recognized type, valid actor, and no unknown fields', async () => {
  await seedMember();
  const base = {
    senderUid: 'member', text: '', timestamp: 1300,
    mediaType: 'image', mediaUrl: 'https://media.example/photo.jpg',
  };
  await assertSucceeds(set(groupRef('member', 'messages/media-caption'), {...base, text: 'Mira la foto'}));
  await assertFails(set(groupRef('member', 'messages/media-http'), {...base, mediaUrl: 'http://media.example/photo.jpg'}));
  await assertFails(set(groupRef('member', 'messages/media-unknown'), {...base, mediaType: 'executable'}));
  await assertFails(set(groupRef('member', 'messages/media-forged'), {...base, senderUid: 'owner'}));
  await assertFails(set(groupRef('member', 'messages/media-extra'), {...base, admin: true}));
  await assertFails(set(groupRef('outsider', 'messages/media-outsider'), {...base, senderUid: 'outsider'}));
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


test('owner can grant per-user permissions; ordinary members cannot grant or escalate permissions', async () => {
  await seedMember();
  const memberPerms = groupRef('owner', 'permissions/member');
  await assertSucceeds(set(memberPerms, { addUsers: true, removeMembers: false, managePermissions: false }));
  await assertFails(set(groupRef('member', 'permissions/member'), {
    addUsers: true, removeMembers: true, managePermissions: true
  }));
  await assertFails(set(groupRef('member', 'permissions/owner'), {
    addUsers: true, removeMembers: true, managePermissions: true
  }));
  await assertFails(set(groupRef('owner', 'permissions/member'), {
    addUsers: true, removeMembers: true, managePermissions: true, isOwner: true
  }));
});

test('delegated permissions are independent: addUsers cannot kick or manage permissions', async () => {
  await seedMember();
  await seedMember('other');
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), {
    addUsers: true, removeMembers: false, managePermissions: false
  }));
  await assertSucceeds(set(groupRef('member', 'invitations/new-user'), invite('new-user', { inviterUid: 'member' })));
  await assertFails(remove(groupRef('member', 'meta/members/other')));
  await assertFails(set(groupRef('member', 'permissions/other'), {
    addUsers: false, removeMembers: true, managePermissions: false
  }));
});

test('removeMembers permission permits removal but grants neither invitations nor permission changes', async () => {
  await seedMember();
  await seedMember('other');
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), {
    addUsers: false, removeMembers: true, managePermissions: false
  }));
  await assertSucceeds(remove(groupRef('member', 'meta/members/other')));
  await assertFails(set(groupRef('member', 'invitations/new-user'), invite('new-user', { inviterUid: 'member' })));
  await assertFails(set(groupRef('member', 'permissions/other'), {
    addUsers: false, removeMembers: false, managePermissions: true
  }));
});

test('managePermissions delegate may edit other members but cannot grant self or alter owner', async () => {
  await seedMember();
  await seedMember('other');
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), {
    addUsers: false, removeMembers: false, managePermissions: true
  }));
  await assertSucceeds(set(groupRef('member', 'permissions/other'), {
    addUsers: true, removeMembers: false, managePermissions: false
  }));
  await assertFails(set(groupRef('member', 'permissions/member'), {
    addUsers: true, removeMembers: true, managePermissions: true
  }));
  await assertFails(set(groupRef('member', 'permissions/owner'), {
    addUsers: false, removeMembers: false, managePermissions: false
  }));
});

test('member with permissions cannot leave until their delegated permissions are revoked', async () => {
  await seedMember();
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), {
    addUsers: true, removeMembers: false, managePermissions: false
  }));
  await assertFails(remove(groupRef('member', 'meta/members/member')));
  await assertSucceeds(remove(groupRef('owner', 'permissions/member')));
  await assertSucceeds(remove(groupRef('member', 'meta/members/member')));
});


test('owner delegates addUsers and removeMembers independently', async () => {
  await seedMember();
  await seedMember('other');
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), { addUsers: true, removeMembers: false, managePermissions: false }));
  await assertSucceeds(set(groupRef('member', 'invitations/new-user'), invite('new-user', { inviterUid: 'member' })));
  await assertFails(remove(groupRef('member', 'meta/members/other')));
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), { addUsers: false, removeMembers: true, managePermissions: false }));
  await assertSucceeds(remove(groupRef('member', 'meta/members/other')));
  await assertFails(set(groupRef('member', 'invitations/another-user'), invite('another-user', { inviterUid: 'member' })));
});

test('managePermissions delegates cannot change their own rights or the owner rights', async () => {
  await seedMember();
  await seedMember('other');
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), { addUsers: false, removeMembers: false, managePermissions: true }));
  await assertSucceeds(set(groupRef('member', 'permissions/other'), { addUsers: true, removeMembers: false, managePermissions: false }));
  await assertFails(set(groupRef('member', 'permissions/member'), { addUsers: true, removeMembers: true, managePermissions: true }));
  await assertFails(set(groupRef('member', 'permissions/owner'), { addUsers: false, removeMembers: false, managePermissions: false }));
});


test('owner delegates addUsers and removeMembers independently', async () => {
  await seedMember();
  await seedMember('other');
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), { addUsers: true, removeMembers: false, managePermissions: false }));
  await assertSucceeds(set(groupRef('member', 'invitations/new-user'), invite('new-user', { inviterUid: 'member' })));
  await assertFails(remove(groupRef('member', 'meta/members/other')));
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), { addUsers: false, removeMembers: true, managePermissions: false }));
  await assertSucceeds(remove(groupRef('member', 'meta/members/other')));
  await assertFails(set(groupRef('member', 'invitations/another-user'), invite('another-user', { inviterUid: 'member' })));
});

test('managePermissions delegates cannot change their own rights or the owner rights', async () => {
  await seedMember();
  await seedMember('other');
  await assertSucceeds(set(groupRef('owner', 'permissions/member'), { addUsers: false, removeMembers: false, managePermissions: true }));
  await assertSucceeds(set(groupRef('member', 'permissions/other'), { addUsers: true, removeMembers: false, managePermissions: false }));
  await assertFails(set(groupRef('member', 'permissions/member'), { addUsers: true, removeMembers: true, managePermissions: true }));
  await assertFails(set(groupRef('member', 'permissions/owner'), { addUsers: false, removeMembers: false, managePermissions: false }));
});

test('legacy admin flags do not grant group capabilities', async () => {
  await seedMember();
  await assertSucceeds(set(groupRef('owner', 'meta/admins/member'), true));
  await assertFails(set(groupRef('member', 'invitations/outsider'), invite('outsider', { inviterUid: 'member' })));
  await assertFails(remove(groupRef('member', 'meta/members/owner')));
});
