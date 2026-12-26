import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { ref, set, get } from 'firebase/database';

const rules = await readFile(new URL('../database.rules.json', import.meta.url), 'utf8');
const env = await initializeTestEnvironment({
  projectId: 'demo-omni-poll-rules',
  database: { host: '127.0.0.1', port: 9000, rules }
});
const db = (uid) => env.authenticatedContext(uid).database();
const poll = (pollId, messageId, createdBy = 'member') => ({
  pollId, messageId, createdBy, question: '¿Cuál prefieres?', createdAt: 1700000000000,
  options: { option_a: 'Opción A', option_b: 'Opción B' }
});
const seedMembership = async () => env.withSecurityRulesDisabled(async (ctx) => {
  await set(ref(ctx.database(), 'privateChats/private-1/meta'), {
    participantA: 'member', participantB: 'peer',
    members: { member: true, peer: true }, createdAt: 1, updatedAt: 1
  });
  await set(ref(ctx.database(), 'groupChats/group-1/meta'), {
    groupId: 'group-1', name: 'Equipo', creatorUid: 'member',
    admins: { member: true }, members: { member: true, peer: true },
    createdAt: 1, updatedAt: 1
  });
});
const pollRef = (uid, path) => ref(db(uid), path);
beforeEach(async () => { await env.clearDatabase(); await seedMembership(); });
after(async () => env.cleanup());

for (const [label, path] of [
  ['private', 'privateChats/private-1/polls'],
  ['group', 'groupChats/group-1/polls']
]) {
  test(`${label} members can create a poll with the expected schema`, async () => {
    await assertSucceeds(set(pollRef('member', `${path}/poll-1`), poll('poll-1', 'message-1')));
    const snapshot = await get(pollRef('peer', `${path}/poll-1`));
    assert.equal(snapshot.child('question').val(), '¿Cuál prefieres?');
  });

  test(`${label} non-members cannot read or create polls`, async () => {
    await assertFails(get(pollRef('outsider', path)));
    await assertFails(set(pollRef('outsider', `${path}/poll-2`), poll('poll-2', 'message-2', 'outsider')));
  });

  test(`${label} members can vote only for an existing option as themselves`, async () => {
    await assertSucceeds(set(pollRef('member', `${path}/poll-1`), poll('poll-1', 'message-1')));
    await assertSucceeds(set(pollRef('peer', `${path}/poll-1/votes/peer`), {
      optionId: 'option_b', votedAt: 1700000001000
    }));
    await assertFails(set(pollRef('peer', `${path}/poll-1/votes/peer`), {
      optionId: 'missing-option', votedAt: 1700000002000
    }));
    await assertFails(set(pollRef('peer', `${path}/poll-1/votes/member`), {
      optionId: 'option_a', votedAt: 1700000003000
    }));
    await assertFails(set(pollRef('outsider', `${path}/poll-1/votes/outsider`), {
      optionId: 'option_a', votedAt: 1700000004000
    }));
  });
}
