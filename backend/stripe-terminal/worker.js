/**
 * Kiosko — Minimal Stripe Terminal Backend (Cloudflare Worker, free tier)
 *
 * Provides the single `/connection_token` endpoint required by the Stripe Terminal iOS SDK
 * (Tap to Pay on iPhone + Bluetooth readers).
 *
 * Setup:
 *   1. `npx wrangler secret put STRIPE_SECRET_KEY` (sk_test_... or sk_live_...)
 *   2. `npx wrangler deploy`
 *   3. Paste the deployed Worker URL in Kiosko → Réglages → Terminaux → Stripe Terminal
 */
export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "POST" && url.pathname === "/connection_token") {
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
        headers: { "Content-Type": "application/json" },
      });
    }

    return new Response(JSON.stringify({ ok: true, service: "kiosko-stripe-terminal" }), {
      headers: { "Content-Type": "application/json" },
    });
  },
};
