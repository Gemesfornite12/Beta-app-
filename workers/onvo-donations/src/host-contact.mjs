const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const UID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;
const MAX_BODY_BYTES = 8 * 1024;
const FIREBASE_CERTS_URL = "https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com";
let certificateCache;
let certificateExpiry = 0;

export function validateHostContactInput(input) {
  if (!input || typeof input !== "object" || Array.isArray(input)) return { ok: false };
  const contactEmail = typeof input.contactEmail === "string" ? input.contactEmail.trim().toLowerCase() : "";
  const businessName = typeof input.businessName === "string" ? input.businessName.trim() : "";
  if (contactEmail.length > 254 || !EMAIL_PATTERN.test(contactEmail) ||
      businessName.length < 1 || businessName.length > 120 ||
      /[\u0000-\u001f\u007f]/.test(businessName)) return { ok: false };
  return { ok: true, contactEmail, businessName };
}

function readDerElement(bytes, offset) {
  if (offset >= bytes.length) throw new Error("invalid_der");
  const tag = bytes[offset];
  let length = bytes[offset + 1];
  let cursor = offset + 2;
  if (length & 0x80) {
    const count = length & 0x7f;
    if (count < 1 || count > 4 || cursor + count > bytes.length) throw new Error("invalid_der");
    length = 0;
    for (let i = 0; i < count; i += 1) length = length * 256 + bytes[cursor++];
  }
  const end = cursor + length;
  if (end > bytes.length) throw new Error("invalid_der");
  return { tag, start: offset, contentStart: cursor, end, next: end };
}

function extractSubjectPublicKeyInfo(certificatePem) {
  const base64 = certificatePem.replace(/-----BEGIN CERTIFICATE-----|-----END CERTIFICATE-----|\s/g, "");
  const der = Uint8Array.from(atob(base64), (char) => char.charCodeAt(0));
  const certificate = readDerElement(der, 0);
  const tbs = readDerElement(der, certificate.contentStart);
  const fields = [];
  let cursor = tbs.contentStart;
  while (cursor < tbs.end) {
    const field = readDerElement(der, cursor);
    fields.push(field);
    cursor = field.next;
  }
  let index = fields[0]?.tag === 0xa0 ? 1 : 0;
  index += 5;
  const spki = fields[index];
  if (!spki || spki.tag !== 0x30) throw new Error("firebase_certificate_invalid");
  return der.slice(spki.start, spki.end);
}

function decodeBase64Url(value) {
  const base64 = value.replace(/-/g, "+").replace(/_/g, "/");
  const padded = base64 + "=".repeat((4 - base64.length % 4) % 4);
  return Uint8Array.from(atob(padded), (char) => char.charCodeAt(0));
}

async function firebaseCertificates() {
  if (certificateCache && Date.now() < certificateExpiry) return certificateCache;
  const response = await fetch(FIREBASE_CERTS_URL, { headers: { accept: "application/json" } });
  if (!response.ok) throw new Error("firebase_certificates_unavailable");
  const parsed = await response.json();
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error("firebase_certificates_invalid");
  certificateCache = parsed;
  const maxAge = Number(response.headers.get("cache-control")?.match(/max-age=(\d+)/i)?.[1] ?? 3600);
  certificateExpiry = Date.now() + Math.max(60, Math.min(maxAge, 86400)) * 1000;
  return certificateCache;
}

export async function verifyFirebaseHostToken(token, projectId) {
  if (typeof token !== "string" || token.length > 10000 || !projectId) return null;
  try {
    const parts = token.split(".");
    if (parts.length !== 3) return null;
    const header = JSON.parse(new TextDecoder().decode(decodeBase64Url(parts[0])));
    const claims = JSON.parse(new TextDecoder().decode(decodeBase64Url(parts[1])));
    if (header.alg !== "RS256" || typeof header.kid !== "string" ||
        claims.aud !== projectId ||
        claims.iss !== `https://securetoken.google.com/${projectId}` ||
        typeof claims.sub !== "string" || !UID_PATTERN.test(claims.sub)) return null;
    const now = Math.floor(Date.now() / 1000);
    if (!Number.isSafeInteger(claims.exp) || claims.exp <= now ||
        !Number.isSafeInteger(claims.iat) || claims.iat > now + 5 ||
        !Number.isSafeInteger(claims.auth_time) || claims.auth_time > claims.iat) return null;
    let certs = await firebaseCertificates();
    let cert = certs[header.kid];
    if (!cert) {
      certificateCache = undefined;
      certs = await firebaseCertificates();
      cert = certs[header.kid];
    }
    if (typeof cert !== "string") return null;
    const key = await crypto.subtle.importKey(
      "spki", extractSubjectPublicKeyInfo(cert),
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"],
    );
    const signedData = new TextEncoder().encode(parts[0] + "." + parts[1]);
    const valid = await crypto.subtle.verify("RSASSA-PKCS1-v1_5", key, decodeBase64Url(parts[2]), signedData);
    return valid ? { uid: claims.sub } : null;
  } catch {
    return null;
  }
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", "x-content-type-options": "nosniff" },
  });
}

export async function handleHostContactRequest(request, env, {
  verifyToken = verifyFirebaseHostToken,
  now = () => Math.floor(Date.now() / 1000),
} = {}) {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (!(request.headers.get("content-type") ?? "").toLowerCase().startsWith("application/json")) {
    return json({ error: "json_required" }, 415);
  }
  const authorization = request.headers.get("authorization") ?? "";
  const token = authorization.startsWith("Bearer ") ? authorization.slice(7) : "";
  if (!token || !env.FIREBASE_PROJECT_ID) return json({ error: "unauthorized" }, 401);
  const user = await verifyToken(token, env.FIREBASE_PROJECT_ID);
  if (!user || typeof user.uid !== "string" || !UID_PATTERN.test(user.uid)) return json({ error: "unauthorized" }, 401);
  if (!env.DONATIONS_DB || typeof env.DONATIONS_DB.prepare !== "function") {
    return json({ error: "host_contact_store_unavailable" }, 503);
  }
  const contentLength = request.headers.get("content-length");
  if (contentLength && /^\d+$/.test(contentLength) && Number(contentLength) > MAX_BODY_BYTES) {
    return json({ error: "request_too_large" }, 413);
  }
  let raw;
  try {
    raw = await request.text();
    if (new TextEncoder().encode(raw).byteLength > MAX_BODY_BYTES) return json({ error: "request_too_large" }, 413);
  } catch {
    return json({ error: "invalid_body" }, 400);
  }
  let input;
  try { input = JSON.parse(raw); } catch { return json({ error: "invalid_json" }, 400); }
  const validated = validateHostContactInput(input);
  if (!validated.ok) return json({ error: "invalid_host_contact" }, 400);
  try {
    await env.DONATIONS_DB.prepare(`
      INSERT INTO onvo_host_contacts (host_uid, contact_email, business_name, updated_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(host_uid) DO UPDATE SET
        contact_email = excluded.contact_email,
        business_name = excluded.business_name,
        updated_at = excluded.updated_at
    `).bind(user.uid, validated.contactEmail, validated.businessName, now()).run();
    return json({ saved: true });
  } catch {
    return json({ error: "host_contact_save_failed" }, 503);
  }
}

export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname !== "/v1/host/contact") return json({ error: "not_found" }, 404);
    return handleHostContactRequest(request, env);
  },
};