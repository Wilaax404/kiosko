/**
 * Kiosko — Multi-Merchant Stripe Terminal Backend (Cloudflare Worker, free tier)
 *
 * Security & Multi-Tenancy Architecture:
 *   1. Each artisan connects THEIR OWN Stripe account via Stripe Connect Standard OAuth
 *      (`GET /connect/start` -> Stripe OAuth -> `GET /connect/callback`).
 *   2. The Worker creates/reuses a Stripe Terminal Location on the artisan's connected
 *      account (`Stripe-Account: acct_...`) and issues an HMAC-SHA256 signed merchant
 *      session token returned to Kiosko via `kiosko://stripe-connect?...`.
 *   3. `POST /connection_token` REQUIRES a valid `Authorization: Bearer <token>` signed
 *      by this Worker and ALWAYS scopes the Stripe Terminal connection token to the
 *      artisan's `Stripe-Account` header — never to the developer's own Stripe balance.
 *
 * Required Cloudflare Secrets (`npx wrangler secret put <NAME>`):
 *   - STRIPE_SECRET_KEY       : Platform Stripe secret key (sk_live_... or sk_test_...)
 *   - STRIPE_CLIENT_ID        : Stripe Connect client ID (ca_...)
 *   - SESSION_SIGNING_SECRET  : Random >= 32-byte hex/base64 secret for HMAC-SHA256
 *
 * Optional Secrets (dev/sandbox testing only):
 *   - DEV_API_KEY             : If set AND `ALLOW_DEV_SINGLE_TENANT=true`, allows single-tenant
 *                               connection tokens ONLY when header `X-Kiosko-Dev-Key` matches.
 */

const TOKEN_PREFIX = "v1";
const STATE_TTL_SECONDS = 15 * 60; // 15 minutes for OAuth flow
const APP_CALLBACK_SCHEME = "kiosko://stripe-connect";

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "GET" && (url.pathname === "/" || url.pathname === "/health")) {
      return jsonResponse({
        ok: true,
        service: "kiosko-stripe-terminal",
        mode: "stripe-connect",
        configured: Boolean(env.STRIPE_SECRET_KEY && env.STRIPE_CLIENT_ID && env.SESSION_SIGNING_SECRET),
      });
    }

    if (request.method === "GET" && url.pathname === "/connect/start") {
      return handleConnectStart(url, env);
    }

    if (request.method === "GET" && url.pathname === "/connect/callback") {
      return handleConnectCallback(url, env);
    }

    if (request.method === "POST" && url.pathname === "/connection_token") {
      return handleConnectionToken(request, env);
    }

    if (request.method === "POST" && url.pathname === "/disconnect") {
      return handleDisconnect(request, env);
    }

    return jsonResponse({ error: "Not found" }, 404);
  },
};

// MARK: - Stripe Connect OAuth

async function handleConnectStart(url, env) {
  if (!env.STRIPE_CLIENT_ID || !env.SESSION_SIGNING_SECRET) {
    return jsonResponse({ error: "Stripe Connect backend is not configured" }, 503);
  }

  const displayName = (url.searchParams.get("display_name") || "Kiosko Stand").slice(0, 60);
  const country = normalizeCountry(url.searchParams.get("country") || "FR");
  const now = Math.floor(Date.now() / 1000);
  const state = await signPayload(
    {
      exp: now + STATE_TTL_SECONDS,
      nonce: crypto.randomUUID(),
      name: displayName,
      country,
    },
    env.SESSION_SIGNING_SECRET
  );

  const redirectUri = `${url.origin}/connect/callback`;
  const authorize = new URL("https://connect.stripe.com/oauth/authorize");
  authorize.searchParams.set("response_type", "code");
  authorize.searchParams.set("client_id", env.STRIPE_CLIENT_ID);
  authorize.searchParams.set("scope", "read_write");
  authorize.searchParams.set("redirect_uri", redirectUri);
  authorize.searchParams.set("state", state);

  return Response.redirect(authorize.toString(), 302);
}

async function handleConnectCallback(url, env) {
  if (!env.STRIPE_SECRET_KEY || !env.SESSION_SIGNING_SECRET) {
    return appRedirect({ error: "backend_not_configured" });
  }

  const oauthError = url.searchParams.get("error");
  if (oauthError) {
    const desc = url.searchParams.get("error_description") || oauthError;
    return appRedirect({ error: desc });
  }

  const code = url.searchParams.get("code");
  const state = url.searchParams.get("state");
  if (!code || !state) {
    return appRedirect({ error: "missing_oauth_parameters" });
  }

  const statePayload = await verifyPayload(state, env.SESSION_SIGNING_SECRET);
  if (!statePayload || typeof statePayload.exp !== "number" || statePayload.exp < Math.floor(Date.now() / 1000)) {
    return appRedirect({ error: "invalid_or_expired_state" });
  }

  // Exchange authorization code for connected account ID
  const tokenBody = new URLSearchParams({
    grant_type: "authorization_code",
    code,
  });

  const tokenResp = await fetch("https://connect.stripe.com/oauth/token", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${env.STRIPE_SECRET_KEY}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: tokenBody.toString(),
  });

  const tokenJson = await tokenResp.json().catch(() => ({}));
  if (!tokenResp.ok || !tokenJson.stripe_user_id) {
    const msg = tokenJson.error_description || tokenJson.error || "oauth_exchange_failed";
    return appRedirect({ error: msg });
  }

  const accountId = String(tokenJson.stripe_user_id);
  const locationId = await resolveOrCreateTerminalLocation(
    accountId,
    statePayload.name || "Kiosko Stand",
    statePayload.country || "FR",
    env.STRIPE_SECRET_KEY
  );

  if (!locationId) {
    return appRedirect({ error: "terminal_location_setup_failed" });
  }

  const merchantToken = await signPayload(
    {
      acct: accountId,
      loc: locationId,
      iat: Math.floor(Date.now() / 1000),
    },
    env.SESSION_SIGNING_SECRET
  );

  return appRedirect({
    token: merchantToken,
    account: accountId,
    location: locationId,
  });
}

async function resolveOrCreateTerminalLocation(accountId, displayName, country, secretKey) {
  // 1. Reuse existing Terminal Location on the merchant's Stripe account if available
  const listResp = await fetch("https://api.stripe.com/v1/terminal/locations?limit=1", {
    method: "GET",
    headers: {
      Authorization: `Bearer ${secretKey}`,
      "Stripe-Account": accountId,
    },
  });
  if (listResp.ok) {
    const listJson = await listResp.json().catch(() => ({}));
    if (Array.isArray(listJson.data) && listJson.data[0]?.id) {
      return String(listJson.data[0].id);
    }
  }

  // 2. Otherwise fetch account profile to build a compliant default Terminal Location
  let city = "Paris";
  let line1 = "Stand Kiosko";
  let postalCode = "75001";
  let resolvedCountry = country;

  const acctResp = await fetch(`https://api.stripe.com/v1/accounts/${encodeURIComponent(accountId)}`, {
    method: "GET",
    headers: {
      Authorization: `Bearer ${secretKey}`,
    },
  });
  if (acctResp.ok) {
    const acct = await acctResp.json().catch(() => ({}));
    if (typeof acct.country === "string" && acct.country.length === 2) {
      resolvedCountry = acct.country.toUpperCase();
    }
    const addr = acct.company?.address || acct.individual?.address;
    if (addr?.city) city = addr.city;
    if (addr?.line1) line1 = addr.line1;
    if (addr?.postal_code) postalCode = addr.postal_code;
  }

  const createBody = new URLSearchParams({
    display_name: displayName.slice(0, 60),
    "address[line1]": line1,
    "address[city]": city,
    "address[postal_code]": postalCode,
    "address[country]": resolvedCountry,
  });

  const createResp = await fetch("https://api.stripe.com/v1/terminal/locations", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${secretKey}`,
      "Stripe-Account": accountId,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: createBody.toString(),
  });

  if (!createResp.ok) {
    return null;
  }
  const created = await createResp.json().catch(() => ({}));
  return created.id ? String(created.id) : null;
}

// MARK: - Authenticated Connection Token Minting

async function handleConnectionToken(request, env) {
  if (!env.STRIPE_SECRET_KEY) {
    return jsonResponse({ error: "Stripe backend not configured" }, 503);
  }

  // Optional single-tenant developer test mode (disabled by default)
  const devKey = request.headers.get("X-Kiosko-Dev-Key");
  if (env.ALLOW_DEV_SINGLE_TENANT === "true" && env.DEV_API_KEY && devKey && timingSafeEqualStrings(devKey, env.DEV_API_KEY)) {
    const resp = await fetch("https://api.stripe.com/v1/terminal/connection_tokens", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.STRIPE_SECRET_KEY}`,
        "Content-Type": "application/x-www-form-urlencoded",
      },
    });
    const body = await resp.text();
    return new Response(body, {
      status: resp.status,
      headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
    });
  }

  if (!env.SESSION_SIGNING_SECRET) {
    return jsonResponse({ error: "Session signing secret missing" }, 503);
  }

  const session = await authenticateBearer(request, env.SESSION_SIGNING_SECRET);
  if (!session) {
    return jsonResponse({ error: "Unauthorized: valid Stripe Connect session required" }, 401);
  }

  const bodyParams = new URLSearchParams();
  if (session.loc && String(session.loc).startsWith("tml_")) {
    bodyParams.set("location", String(session.loc));
  }

  const resp = await fetch("https://api.stripe.com/v1/terminal/connection_tokens", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${env.STRIPE_SECRET_KEY}`,
      "Stripe-Account": String(session.acct),
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: bodyParams.toString(),
  });

  const body = await resp.text();
  return new Response(body, {
    status: resp.status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

async function handleDisconnect(request, env) {
  if (!env.STRIPE_SECRET_KEY || !env.STRIPE_CLIENT_ID || !env.SESSION_SIGNING_SECRET) {
    return jsonResponse({ error: "Backend not configured" }, 503);
  }

  const session = await authenticateBearer(request, env.SESSION_SIGNING_SECRET);
  if (!session) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  const body = new URLSearchParams({
    client_id: env.STRIPE_CLIENT_ID,
    stripe_user_id: String(session.acct),
  });

  await fetch("https://connect.stripe.com/oauth/deauthorize", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${env.STRIPE_SECRET_KEY}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: body.toString(),
  });

  return jsonResponse({ ok: true });
}

// MARK: - Crypto & Helpers

async function authenticateBearer(request, secret) {
  const auth = request.headers.get("Authorization") || "";
  if (!auth.startsWith("Bearer ")) return null;
  const token = auth.slice(7).trim();
  if (!token) return null;
  const payload = await verifyPayload(token, secret);
  if (!payload || typeof payload.acct !== "string" || !payload.acct.startsWith("acct_")) {
    return null;
  }
  return payload;
}

async function signPayload(payloadObj, secret) {
  const payloadBytes = new TextEncoder().encode(JSON.stringify(payloadObj));
  const payloadB64 = base64UrlEncode(payloadBytes);
  const key = await importHmacKey(secret);
  const sigBuf = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(payloadB64));
  const sigB64 = base64UrlEncode(new Uint8Array(sigBuf));
  return `${TOKEN_PREFIX}.${payloadB64}.${sigB64}`;
}

async function verifyPayload(token, secret) {
  const parts = token.split(".");
  if (parts.length !== 3 || parts[0] !== TOKEN_PREFIX) return null;
  const [, payloadB64, sigB64] = parts;
  const key = await importHmacKey(secret);
  const sigBytes = base64UrlDecode(sigB64);
  if (!sigBytes) return null;
  const valid = await crypto.subtle.verify(
    "HMAC",
    key,
    sigBytes,
    new TextEncoder().encode(payloadB64)
  );
  if (!valid) return null;
  const payloadBytes = base64UrlDecode(payloadB64);
  if (!payloadBytes) return null;
  try {
    return JSON.parse(new TextDecoder().decode(payloadBytes));
  } catch {
    return null;
  }
}

async function importHmacKey(secret) {
  return crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"]
  );
}

function base64UrlEncode(bytes) {
  let binary = "";
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function base64UrlDecode(str) {
  try {
    const padded = str.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((str.length + 3) % 4);
    const binary = atob(padded);
    const out = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) out[i] = binary.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

function timingSafeEqualStrings(a, b) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

function normalizeCountry(raw) {
  const code = String(raw || "FR").trim().toUpperCase();
  return /^[A-Z]{2}$/.test(code) ? code : "FR";
}

function appRedirect(params) {
  const query = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) {
    if (v != null && String(v).length > 0) query.set(k, String(v));
  }
  return Response.redirect(`${APP_CALLBACK_SCHEME}?${query.toString()}`, 302);
}

function jsonResponse(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}
