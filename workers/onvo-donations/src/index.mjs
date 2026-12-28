import { handleHostContactRequest } from "./host-contact.mjs";
import { handleDonationCheckoutRequest } from "./donation-route.mjs";
import { handleHostMarketplaceOnboardingRequest } from "./onboarding-route.mjs";
import { handleOnvoWebhookRoute } from "./webhook-route.mjs";
const json=(body,status=404)=>new Response(JSON.stringify(body),{status,headers:{"content-type":"application/json; charset=utf-8","cache-control":"no-store"}});
export default { async fetch(request,env) {
 const path=new URL(request.url).pathname;
 if(path==="/v1/host/contact")return handleHostContactRequest(request,env);
 if(path==="/v1/donations/checkout")return handleDonationCheckoutRequest(request,env);
 if(path==="/v1/marketplace/onboarding")return handleHostMarketplaceOnboardingRequest(request,env);
 if(path==="/v1/webhooks/onvo")return handleOnvoWebhookRoute(request,env);
 if(path==="/v1/donations/return"&&request.method==="GET")return new Response(JSON.stringify({status:"unverified",message:"El estado del pago se confirma únicamente mediante el webhook verificado."}),{status:200,headers:{"content-type":"application/json; charset=utf-8","cache-control":"no-store"}});
 return json({error:"not_found"});
}};