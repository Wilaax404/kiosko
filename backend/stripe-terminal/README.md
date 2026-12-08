# Backend Stripe Terminal pour Kiosko (Tap to Pay sur iPhone)

Le SDK **Stripe Terminal** intégré dans Kiosko a besoin d'un unique endpoint `POST /connection_token` pour générer un jeton de session sécurisé.

Ce Cloudflare Worker tient en 30 lignes et tourne **gratuitement** (100 000 requêtes/jour sur le plan Free).

## Déploiement en 3 minutes

1. Créez un compte Stripe + créez un **Location** dans *Stripe Dashboard → Terminal → Locations* (vous obtenez un `tml_...`).
2. Demandez l'entitlement Apple **Tap to Pay on iPhone** dans votre compte Apple Developer (`com.apple.developer.proximity-reader.payment.acceptance`).
3. Déployez `worker.js` avec Wrangler :
   ```bash
   npx wrangler init --yes
   npx wrangler secret put STRIPE_SECRET_KEY
   npx wrangler deploy
   ```
4. Dans **Kiosko → Réglages → Terminaux de paiement CB → Stripe Terminal** :
   - Collez l'URL du Worker (`https://kiosko-stripe.<votre-compte>.workers.dev`)
   - Collez votre `Location ID` (`tml_...`)
   - Touchez **Connecter le terminal**.

> Pour des marchands tiers en production sur l'App Store, activez **Stripe Connect** (Standard/Express) et transmettez l'en-tête `Stripe-Account: acct_...` du marchand connecté dans le Worker.
