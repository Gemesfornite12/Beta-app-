import test from 'node:test';
import assert from 'node:assert/strict';
import { buildOpenAmountPricePayload } from '../src/marketplace.mjs';
import { verifyOnvoWebhookSignature, validateOnvoWebhookEvent } from '../src/webhooks.mjs';
test('builds custom amount price with preset and bounds', () => {
  const value = buildOpenAmountPricePayload({productId:'prod_123', currency:'USD', preset:500, minimum:100, maximum:10000});
  assert.deepEqual(value.customUnitAmount, {preset:500, minimum:100, maximum:10000});
});
test('rejects preset outside min/max', () => {
  assert.throws(() => buildOpenAmountPricePayload({productId:'prod_123', currency:'USD', preset:50, minimum:100, maximum:10000}), /invalid_custom_amount_range/);
});
test('verifies ONVO raw-body signature and rejects changed body', async () => {
  const {createHmac} = await import('node:crypto');
  const raw = '{"id":"evt_123","object":"event","mode":"test"}';
  const secret = 'whsec_test_secret';
  const timestamp = Math.floor(Date.now()/1000);
  const signature = createHmac('sha256', secret).update(String(timestamp)+'.'+raw).digest('hex');
  assert.equal(await verifyOnvoWebhookSignature(raw, 't='+timestamp+',v1='+signature, secret), true);
  assert.equal(await verifyOnvoWebhookSignature(raw+' ', 't='+timestamp+',v1='+signature, secret), false);
});
test('accepts only matching TEST webhook envelope', () => {
  const event = {id:'evt_123', object:'event', mode:'test', accountId:'acct_primary', type:'payment_intent.succeeded', data:{object:{id:'pi_123'}}};
  assert.equal(validateOnvoWebhookEvent(event, {mode:'test', primaryAccountId:'acct_primary'}).ok, true);
  assert.equal(validateOnvoWebhookEvent({...event, mode:'live'}, {mode:'test', primaryAccountId:'acct_primary'}).ok, false);
});
import { createOnvoConnectedAccount, createOnvoOnboardingLink, startHostOnvoOnboarding } from '../src/marketplace.mjs';
import { handleOnvoWebhookRequest } from '../src/webhooks.mjs';

test('creates a TEST connected account without assuming or setting a 50% fee', async () => {
  let sent;
  const result = await createOnvoConnectedAccount({
    apiKey: 'onvo_test_secret_key_123456789012', businessName: 'Host Name',
    fetchImpl: async (url, init) => {
      sent = {url, init};
      return new Response(JSON.stringify({id:'acct_host_1',mode:'test',status:'pending_onboarding',businessName:'Host Name',marketplaceAppFee:0,onboardingUrl:'https://onvopay.com/setup/account_onboarding_test_123'}), {status:201});
    },
  });
  assert.equal(result.status, 'pending_onboarding');
  assert.equal(sent.url, 'https://api.onvopay.com/v1/connected-accounts');
  assert.deepEqual(JSON.parse(sent.init.body), {businessName:'Host Name'});
});

test('rejects LIVE keys before contacting ONVO', async () => {
  let called = false;
  await assert.rejects(() => createOnvoConnectedAccount({apiKey:'onvo_live_secret_key_123456789012',businessName:'Host Name',fetchImpl:async()=>{called=true;}}), /onvo_test_key_required/);
  assert.equal(called, false);
});

test('keeps host onboarding disabled until the commercial feature flag is explicitly enabled', async () => {
  let reserved = false;
  const result = await startHostOnvoOnboarding({hostUid:'host_1',hostContact:{businessName:'Host Name'},repository:{reserve:async()=>{reserved=true;return {created:true};},save:async()=>{}},apiKey:'onvo_test_secret_key_123456789012',env:{APP_ENV:'staging',ONVO_MODE:'test',ONVO_MARKETPLACE_ONBOARDING_ENABLED:'false'}});
  assert.equal(result.reason, 'marketplace_onboarding_not_enabled');
  assert.equal(reserved, false);
});

test('webhook handler does not persist an invalid signature', async () => {
  let persisted = false;
  const raw = JSON.stringify({id:'evt_123',object:'event',mode:'test',accountId:'acct_primary',type:'webhook_endpoint.test',data:{object:{}}});
  const request = new Request('https://worker.example/v1/webhooks/onvo', {method:'POST',headers:{'content-type':'application/json','x-onvo-signature':'t=1,v1=bad'},body:raw});
  const response = await handleOnvoWebhookRequest(request,{APP_ENV:'staging',ONVO_MODE:'test',ONVO_WEBHOOK_SECRET:'whsec_test_secret',ONVO_PRIMARY_ACCOUNT_ID:'acct_primary'},{persistEvent:async()=>{persisted=true;}});
  assert.equal(response.status,400);
  assert.equal(persisted,false);
});