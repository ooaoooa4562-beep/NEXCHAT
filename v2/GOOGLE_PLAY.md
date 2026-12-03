# NEXUS Premium — Google Play setup

Android package: `com.nexchat.nexchat`
Subscription ID: `nexus_premium`
Base plan ID: `monthly`
Type: auto-renewing monthly, target US price USD 0.99.

1. A verified adult developer/account owner must create the app in Play Console, set up merchant payments and configure Play App Signing. Upload a signed release AAB to internal testing. Do not use a debug APK as the production distribution.
2. Under Monetize > Products > Subscriptions create the product and one monthly base plan, set regional prices and activate it. The client intentionally requires exactly one returned product offer. Do not create additional offers before implementing explicit offer selection.
3. Enable Google Play Android Developer API in a Google Cloud project. Create a service account and grant it access to the application in Play Console, including the permissions needed to view orders and manage subscriptions. Keep access limited to this app.
4. In Render environment variables set GOOGLE_PLAY_SERVICE_ACCOUNT_JSON to the private service account JSON. Set GOOGLE_PLAY_TOKEN_KEY to a new Fernet key generated privately with `python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"`. Do not commit or share either secret. Back up the token encryption key securely; rotating it requires migrating encrypted tokens. Redeploy the current backend.
5. Apply migration 007_google_play.sql (already applied to the existing Neon database during development). Add license testers, install the internal test build from Google Play, and set GOOGLE_PLAY_ALLOW_TEST=true ONLY in a separate test backend/database. Production rejects test purchases by default.
6. Verify purchase, restore, wrong account, cancellation, renewal, refund, account hold, expired subscription, and pending payment. Ensure no secrets or purchase tokens are exposed in logs. Remove test mode for production.

The backend confirms account identifier, product, base plan, state and expiry via Google, acknowledges verified active purchases, stores encrypted tokens and periodically reconciles subscriptions. No endpoint grants Premium from an unverified client claim. Periodic checks are not real-time notifications: configure authenticated Google Pub/Sub RTDN and an always-running reconciliation worker before a public paid launch, particularly if the Render free service sleeps. Existing verification becomes stale after 24 hours. Google Play is the billing authority; prices shown during checkout come from the store. Windows uses the same account entitlement but does not initiate purchases.

No service account, Play listing, signing key, merchant profile or live transaction is created by this repository change.
