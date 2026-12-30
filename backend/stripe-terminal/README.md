# Backend Stripe Terminal Multi-Marchands (Stripe Connect) pour Kiosko

Ce Cloudflare Worker sécurisé gère l'onboarding **Stripe Connect Standard OAuth** et la génération de jetons `connection_token` isolés par marchand (`Stripe-Account: acct_...`) pour **Tap to Pay sur iPhone**.

Chaque artisan connecte **son propre compte Stripe** en 1 tap depuis *Kiosko → Réglages → Terminaux de paiement CB* et encaisse directement sur son propre compte.

## Déploiement sécurisé (plan gratuit Cloudflare Workers)

1. Dans **Stripe Dashboard → Connect → Paramètres → OAuth**, activez OAuth Standard, copiez votre **Client ID** (`ca_...`) et ajoutez l'URI de redirection :
   ```text
   https://<votre-worker>.workers.dev/connect/callback
   ```
2. Vérifiez que votre compte Apple Developer (`FH2G8F664H`) dispose bien de l'entitlement **Tap to Pay on iPhone** (`com.apple.developer.proximity-reader.payment.acceptance`), déjà déclaré dans `MarchePOS/Resources/MarchePOS.entitlements`.
3. Déployez le Worker et configurez les 3 secrets obligatoires :
   ```bash
   npx wrangler init --yes
   npx wrangler secret put STRIPE_SECRET_KEY       # sk_live_... (ou sk_test_...)
   npx wrangler secret put STRIPE_CLIENT_ID        # ca_...
   npx wrangler secret put SESSION_SIGNING_SECRET  # openssl rand -hex 32
   npx wrangler deploy
   ```
4. Copiez `Secrets.xcconfig.example` vers `Secrets.xcconfig` (ignoré par Git) et renseignez :
   ```xcconfig
   KIOSKO_SUMUP_AFFILIATE_KEY = sup_afk_...
   KIOSKO_STRIPE_BACKEND_URL = https:/$()/<votre-worker>.workers.dev
   ```
   *(Avec Stripe Connect, `KIOSKO_STRIPE_LOCATION_ID` est optionnel en production : le Worker crée/réutilise automatiquement une Location Terminal sur le compte Stripe de chaque artisan.)*

## Endpoints exposés
- `GET /health` — Vérifie l'état du service et la présence des secrets.
- `GET /connect/start` — Démarre le flux OAuth Stripe Connect avec `state` signé HMAC-SHA256.
- `GET /connect/callback` — Échange le code OAuth, provisionne la Location Terminal du marchand, signe le jeton de session marchand et redirige vers `kiosko://stripe-connect?...`.
- `POST /connection_token` — Exige `Authorization: Bearer <jeton_marchand>` vérifié en HMAC temps constant et émet le jeton Stripe Terminal scopé sur `Stripe-Account: acct_...`.
- `POST /disconnect` — Révoque l'autorisation OAuth du compte connecté.
