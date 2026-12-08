# Kiosko — Caisse & Suivi des Marchés (iOS / iPadOS)

Application native **SwiftUI + SwiftData + CloudKit** conçue pour les artisans, créateurs, pâtissiers et producteurs vendant sur les marchés, salons et pop-ups.

## Fonctionnalités clés
- **100 % hors-ligne + iCloud** : zéro compte obligatoire, synchro automatique iPhone ↔ iPad.
- **Caisse rapide** (adaptative iPhone & iPad split-screen) : grille visuelle, catégories, articles ponctuels, **lots automatiques** (*4 pour 10 €*), remises, **calculateur de rendu monnaie**, paiements **Espèces / CB / Chèque / Virement / Mixte**, reçu PDF.
- **Sessions de marché & vrai bénéfice net** : frais de stand, frais annexes, fond de caisse, **seuil de rentabilité & objectif du jour** avec confettis, **Live Activity** (Dynamic Island + Écran verrouillé).
- **Stock emporté & Assistant prépa** : suivi en direct dans la caisse, alertes épuisé, checklist départ et conseils de production basés sur les derniers marchés.
- **Exports & Marketing** : **Story Bilan 9:16** partageable (Instagram/TikTok), bilan PDF complet, **Livre de recettes CSV** (URSSAF / micro-entrepreneur).
- **Multi-terminaux CB** : mode Universel (tous TPE) + SDKs natifs **SumUp (`v7.3.0`)** & **Stripe Terminal (`v6.1.0` Tap to Pay)** + adaptateurs prêts pour **Zettle** & **Square**.
- **Monétisation StoreKit 2** + **Bilingue FR & EN**.

## Démarrer
```bash
cp Secrets.xcconfig.example Secrets.xcconfig   # optionnel : colle ta clé SumUp iOS
xcodegen generate
open Kiosko.xcodeproj
```

## Publication App Store & GitHub Pages
- Pages légales prêtes dans `docs/` (`index.html`, `privacy.html`, `support.html`) → activer **GitHub Pages** sur `/docs`.
- Fiche App Store Connect complète (FR + EN) dans [`docs/app-store-metadata.md`](docs/app-store-metadata.md).
- Captures marketing 6.9" prêtes dans `docs/appstore-screenshots/`.
