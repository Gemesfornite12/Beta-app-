const SARA_STAGING_BASE = "https://ai-agent-ultimate-sara-staging.gonzalez24029.workers.dev";
const STREAM_VIDEO_BASE = "https://video.stream-io-api.com";
const CALL_ID_PATTERN = /^live-\d+-[a-z0-9]{6,12}$/;
const USER_ID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;
const MAX_JSON_BYTES = 64 * 1024;
const REQUEST_TIMEOUT_MS = 8_000;

async function readBoundedText(response, limit) {
  const contentLength = response.headers.get("content-length");
  if (contentLength && /^\d+$/.test(contentLength) && Number(contentLength) > limit) {
    await response.body?.cancel().catch(() => undefined);
    return null;
  }
  if (!response.body) return "";
  const reader = response.body.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const {done, value} = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > limit) {
        await reader.cancel().catch(() => undefined);
        return null;
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder().decode(bytes);
}

async function requestJson(fetchImpl, url, init) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS);
  try {
    const response = await fetchImpl(url, {
      ...init,
      redirect: "manual",
      signal: controller.signal,
    });
    if (!response.ok || (response.status >= 300 && response.status < 400)) {
      await response.body?.cancel().catch(() => undefined);
      return null;
    }
    const text = await readBoundedText(response, MAX_JSON_BYTES);
    if (text === null || !text.trim()) return null;
    try {
      const value = JSON.parse(text);
      return value && typeof value === "object" && !Array.isArray(value) ? value : null;
    } catch {
      return null;
    }
  } catch {
    return null;
  } finally {
    clearTimeout(timeout);
  }
}

/**
 * Resolve a live Stream Video host using only the caller's Firebase ID token.
 *
 * Sara verifies the Firebase token and returns a short-lived Stream user JWT.
 * That user JWT is then used with Stream's documented GET Call endpoint.
 * The host UID comes from call.created_by.id and must also have the host
 * role in GetCallResponse.members. No client-provided hostUid is read.
 */
export async function resolveLivestreamHost({
  firebaseIdToken,
  livestreamId,
  fetchImpl = fetch,
} = {}) {
  if (typeof firebaseIdToken !== "string" || firebaseIdToken.length < 16 ||
      firebaseIdToken.length > 10_000 ||
      typeof livestreamId !== "string" || !CALL_ID_PATTERN.test(livestreamId) ||
      typeof fetchImpl !== "function") {
    return {ok: false, reason: "invalid_input"};
  }

  const session = await requestJson(
    fetchImpl,
    SARA_STAGING_BASE + "/v1/stream/token",
    {
      method: "POST",
      headers: {
        accept: "application/json",
        authorization: "Bearer " + firebaseIdToken,
      },
    },
  );

  const apiKey = session?.api_key;
  const streamToken = session?.token;
  const authenticatedUid = session?.user?.id;
  const expiresAt = session?.expiresAt;
  if (typeof apiKey !== "string" || apiKey.length < 1 || apiKey.length > 128 ||
      typeof streamToken !== "string" || streamToken.length < 20 || streamToken.length > 8192 ||
      typeof authenticatedUid !== "string" || !USER_ID_PATTERN.test(authenticatedUid) ||
      !Number.isSafeInteger(expiresAt) || expiresAt <= Date.now() + 15_000) {
    return {ok: false, reason: "stream_session_unavailable"};
  }

  const callUrl = STREAM_VIDEO_BASE + "/api/v2/video/call/livestream/" +
    encodeURIComponent(livestreamId) + "?api_key=" + encodeURIComponent(apiKey);
  const callResponse = await requestJson(fetchImpl, callUrl, {
    method: "GET",
    headers: {
      accept: "application/json",
      authorization: streamToken,
      "stream-auth-type": "jwt",
    },
  });

  const call = callResponse?.call;
  const creatorUid = call?.created_by?.id;
  const members = callResponse?.members;
  if (call?.id !== livestreamId || call?.type !== "livestream" ||
      call?.backstage !== false || (call?.ended_at !== null && call?.ended_at !== undefined) ||
      typeof creatorUid !== "string" || !USER_ID_PATTERN.test(creatorUid) ||
      !Array.isArray(members) ||
      !members.some((member) => member?.user_id === creatorUid && member?.role === "host")) {
    return {ok: false, reason: "livestream_host_unverified"};
  }

  return {ok: true, hostUid: creatorUid, livestreamId};
}