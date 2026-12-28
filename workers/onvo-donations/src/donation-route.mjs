import { verifyFirebaseHostToken } from "./host-contact.mjs";
import { resolveLivestreamHost } from "./stream-host.mjs";
import { buildOnvoCheckoutSessionPayload, validateOnvoCheckoutSessionResponse } from "./checkout.mjs";
import { reserveDonation, markDonationPending, markDonationUnknown } from "./donation-store.mjs";
import { isOnvoTestSecret } from "./security.mjs";
const ENDPOINT = "https://api.onvopay.com/v1/checkout/sessions/one-time-link";
const ID = /^[A-Za-z0-9_-]{16,128}$/;
const json = (body, status=200) => new Response(JSON.stringify(body), {status, headers:{"content-type":"application/json; charset=utf-8","cache-control":"no-store","x-content-type-options":"nosniff"}});
const minimum = value => typeof value==="string" && /^\d{1,9}$/.test(value) && Number(value)>=1 ? Number(value) : null;
async function readJson(response) {
 const len=response.headers.get("content-length");
 if(len && /^\d+$/.test(len) && Number(len)>32768){await response.body?.cancel().catch(()=>{});return null;}
 const raw=await response.text(); if(raw.length>32768)return null;
 try {const parsed=JSON.parse(raw);return parsed&&typeof parsed==="object"&&!Array.isArray(parsed)?parsed:null;} catch{return null;}
}
export async function handleDonationCheckoutRequest(request,env,{verifyToken=verifyFirebaseHostToken,resolveHost=resolveLivestreamHost,fetchImpl=fetch,now=()=>Date.now()}={}) {
 if(request.method!=="POST")return json({error:"method_not_allowed"},405);
 if(!(request.headers.get("content-type")??"").toLowerCase().startsWith("application/json"))return json({error:"json_required"},415);
 const auth=request.headers.get("authorization")??"", firebaseToken=auth.startsWith("Bearer ")?auth.slice(7):"";
 if(!firebaseToken||!env.FIREBASE_PROJECT_ID)return json({error:"unauthorized"},401);
 const user=await verifyToken(firebaseToken,env.FIREBASE_PROJECT_ID);
 if(!user||typeof user.uid!=="string"||!/^[A-Za-z0-9_-]{1,128}$/.test(user.uid))return json({error:"unauthorized"},401);
 const len=request.headers.get("content-length");
 if(len&&/^\d+$/.test(len)&&Number(len)>8192)return json({error:"request_too_large"},413);
 let raw,input;
 try{raw=await request.text();if(new TextEncoder().encode(raw).byteLength>8192)return json({error:"request_too_large"},413);input=JSON.parse(raw);}catch{return json({error:"invalid_json"},400);}
 if(!input||typeof input!=="object"||Array.isArray(input)||!Number.isSafeInteger(input.amountMinor)||input.amountMinor<100||input.amountMinor>1000000||!["CRC","USD"].includes(input.currency)||typeof input.livestreamId!=="string"||!/^live-\d+-[a-z0-9]{6,12}$/.test(input.livestreamId)||!ID.test(input.idempotencyKey??""))return json({error:"invalid_donation_request"},400);
 const onvoTestSecret=env.ONVO_TEST_SECRET_KEY??env.ONVO_secret;
 if(env.APP_ENV!=="staging"||env.ONVO_MODE!=="test"||!isOnvoTestSecret(onvoTestSecret))return json({error:"onvo_test_checkout_not_configured"},503);
 const min=minimum(input.currency==="USD"?env.ONVO_MINIMUM_USD_MINOR:env.ONVO_MINIMUM_CRC_MINOR);
 if(min===null)return json({error:"provider_minimum_not_configured"},503);
 if(input.amountMinor<min)return json({error:"amount_below_provider_minimum"},400);
 if(!env.DONATIONS_DB||typeof env.DONATIONS_DB.prepare!=="function")return json({error:"donation_store_unavailable"},503);
 if(typeof env.ONVO_SUCCESS_URL!=="string"||typeof env.ONVO_CANCEL_URL!=="string")return json({error:"checkout_return_urls_not_configured"},503);
 const host=await resolveHost({firebaseIdToken:firebaseToken,livestreamId:input.livestreamId,fetchImpl});
 if(!host?.ok||typeof host.hostUid!=="string")return json({error:"livestream_host_unverified"},403);
 let account;
 try{account=await env.DONATIONS_DB.prepare("SELECT connected_account_id, environment, status FROM onvo_host_connected_accounts WHERE host_uid = ? LIMIT 1").bind(host.hostUid).first();}catch{return json({error:"marketplace_mapping_unavailable"},503);}
 if(!account||account.environment!=="test"||account.status!=="active"||typeof account.connected_account_id!=="string"||!/^[A-Za-z0-9_-]{1,128}$/.test(account.connected_account_id))return json({error:"host_marketplace_account_not_configured"},409);
 let reservation;
 try{reservation=await reserveDonation(env.DONATIONS_DB,{donorUid:user.uid,trustedHostUid:host.hostUid,livestreamId:input.livestreamId,amountMinor:input.amountMinor,currency:input.currency,idempotencyKey:input.idempotencyKey},now());}catch{return json({error:"donation_reservation_failed"},503);}
 if(reservation.kind==="conflict")return json({error:"idempotency_key_conflict"},409);
 if(reservation.kind==="replay"){const old=reservation.donation;if(old.status==="pending"&&old.checkout_url)return json({mode:"test",status:"pending",donationId:old.id,checkoutUrl:old.checkout_url});return json({error:"donation_request_already_processing",status:old.status},409);}
 let payload;
 try{payload=buildOnvoCheckoutSessionPayload({donation:reservation.donation,hostConnectedAccountId:account.connected_account_id,redirectUrl:env.ONVO_SUCCESS_URL,cancelUrl:env.ONVO_CANCEL_URL,minimumAmountMinor:min});}catch{await markDonationUnknown(env.DONATIONS_DB,reservation.donation.id,now());return json({error:"checkout_payload_rejected"},400);}
 const controller=new AbortController(), timer=setTimeout(()=>controller.abort(),12000);
 let session;
 try{
  const provider=await fetchImpl(ENDPOINT,{method:"POST",redirect:"manual",signal:controller.signal,headers:{accept:"application/json","content-type":"application/json",authorization:"Bearer "+onvoTestSecret},body:JSON.stringify(payload)});
  if(!provider.ok||(provider.status>=300&&provider.status<400)){await provider.body?.cancel().catch(()=>{});await markDonationUnknown(env.DONATIONS_DB,reservation.donation.id,now());return json({error:"onvo_checkout_creation_unconfirmed"},502);}
  session=await readJson(provider);
 }catch{await markDonationUnknown(env.DONATIONS_DB,reservation.donation.id,now());return json({error:"onvo_checkout_creation_unconfirmed"},502);}finally{clearTimeout(timer);}
 const validated=validateOnvoCheckoutSessionResponse(session,account.connected_account_id);
 if(!validated.ok){await markDonationUnknown(env.DONATIONS_DB,reservation.donation.id,now());return json({error:"onvo_checkout_response_rejected"},502);}
 const saved=await markDonationPending(env.DONATIONS_DB,{donationId:reservation.donation.id,providerIntentId:validated.paymentIntentId,checkoutUrl:validated.checkoutUrl},now());
 if(!saved){await markDonationUnknown(env.DONATIONS_DB,reservation.donation.id,now());return json({error:"checkout_persistence_unconfirmed"},503);}
 return json({mode:"test",status:"pending",donationId:reservation.donation.id,checkoutUrl:validated.checkoutUrl},201);
}