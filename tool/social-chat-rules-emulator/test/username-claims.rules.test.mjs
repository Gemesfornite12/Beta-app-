import { after, beforeEach, test } from 'node:test';
import { readFile } from 'node:fs/promises';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { ref, set, remove } from 'firebase/database';

const rules = await readFile(new URL('../database.rules.json', import.meta.url), 'utf8');
const env = await initializeTestEnvironment({ projectId: 'demo-omni-username-claims', database: { host: '127.0.0.1', port: 9000, rules } });
const db = (uid) => env.authenticatedContext(uid).database();
beforeEach(async () => {
  await env.clearDatabase();
  await env.withSecurityRulesDisabled(async (ctx) => {
    await set(ref(ctx.database(), 'social_test/profiles/user-a'), {uid:'user-a',username:'ana',usernameLower:'ana',displayName:'Ana',visibility:'public'});
    await set(ref(ctx.database(), 'social_test/usernameClaims/ana'), {uid:'user-a',usernameLower:'ana'});
    await set(ref(ctx.database(), 'social_test/directory/ana/user-a'), {uid:'user-a',username:'ana',usernameLower:'ana',displayName:'Ana',visibility:'public'});
  });
});
after(async () => env.cleanup());

test('another account cannot claim an already-used username', async () => {
  await assertFails(set(ref(db('user-b'), 'social_test/usernameClaims/ana'), {uid:'user-b',usernameLower:'ana'}));
});

test('new username may be reserved by its owner, and not impersonated', async () => {
  await assertSucceeds(set(ref(db('user-b'), 'social_test/usernameClaims/beto'), {uid:'user-b',usernameLower:'beto'}));
  await assertFails(set(ref(db('user-b'), 'social_test/usernameClaims/caro'), {uid:'user-a',usernameLower:'caro'}));
});

test('profile username change requires owned atomic claim and valid lowercase name', async () => {
  await assertFails(set(ref(db('user-a'), 'social_test/profiles/user-a'), {uid:'user-a',username:'beto',usernameLower:'beto',displayName:'Ana',visibility:'public'}));
  await assertSucceeds(set(ref(db('user-a'), 'social_test/usernameClaims/beto'), {uid:'user-a',usernameLower:'beto'}));
  await assertSucceeds(set(ref(db('user-a'), 'social_test/profiles/user-a'), {uid:'user-a',username:'beto',usernameLower:'beto',displayName:'Ana',visibility:'public'}));
  await assertSucceeds(set(ref(db('user-a'), 'social_test/directory/beto/user-a'), {uid:'user-a',username:'beto',usernameLower:'beto',displayName:'Ana',visibility:'public'}));
  await assertSucceeds(remove(ref(db('user-a'), 'social_test/directory/ana/user-a')));
  await assertSucceeds(remove(ref(db('user-a'), 'social_test/usernameClaims/ana')));
});

test('username format must be lowercase and 3 to 20 allowed characters', async () => {
  await assertFails(set(ref(db('user-a'), 'social_test/profiles/user-a'), {uid:'user-a',username:'An',usernameLower:'an',displayName:'Ana',visibility:'public'}));
  await assertFails(set(ref(db('user-a'), 'social_test/profiles/user-a'), {uid:'user-a',username:'Bad Name',usernameLower:'bad name',displayName:'Ana',visibility:'public'}));
});
