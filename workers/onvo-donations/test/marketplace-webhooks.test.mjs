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