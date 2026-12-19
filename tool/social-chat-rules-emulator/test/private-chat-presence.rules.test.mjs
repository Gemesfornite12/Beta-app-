import { after, beforeEach, test } from 'node:test';
import { readFile } from 'node:fs/promises';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { get, ref, set } from 'firebase/database';

const rules = await readFile(new URL('../database.rules.json', import.meta.url), 'utf8');
const env = await initializeTestEnvironment({
  projectId: 'demo-omni-private-presence-rules',
  database: { host: '127.0.0.1', port: 9000, rules }
});
const db = (uid) => env.authenticatedContext(uid).database();
const path = 'privateChats/private-1';
const seedConversation = async () => env.withSecurityRulesDisabled(async (ctx) => {
  await set(ref(ctx.database(), `${path}/meta`), {
    participantA: 'member-a', participantB: 'member-b',
    members: { 'member-a': true, 'member-b': true }, createdAt: 100, updatedAt: 100
  });
});
beforeEach(async () => { await env.clearDatabase(); await seedConversation(); });
after(async () => env.cleanup());

for (const area of ['presence', 'typing']) {
  const ownValue = area === 'presence'
    ? { online: true, lastSeen: 200 }
    : { isTyping: true, updatedAt: 200 };
  test(`private chat member can publish and read ${area}; outsider cannot`, async () => {
    const own = ref(db('member-a'), `${path}/${area}/member-a`);
    await assertSucceeds(set(own, ownValue));
    await assertSucceeds(get(ref(db('member-b'), `${path}/${area}/member-a`)));
    await assertFails(set(ref(db('member-a'), `${path}/${area}/member-b`), ownValue));
    await assertFails(get(ref(db('outsider'), `${path}/${area}/member-a`)));
    await assertFails(set(ref(db('outsider'), `${path}/${area}/outsider`), ownValue));
  });
}
