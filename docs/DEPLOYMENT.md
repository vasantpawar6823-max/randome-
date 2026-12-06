# SAVEBOX Deployment & Production Hardening Guide

This guide covers deploying the FastAPI AI/Saving backend, verifying Supabase production RLS, and building release binaries for Android and iOS.

---

## 1. Security Checklist Before Go-Live

1. **Client Isolation**:
   - Flutter builds pass **only** `SAVEBOX_SUPABASE_URL`, `SAVEBOX_SUPABASE_ANON_KEY`, and `SAVEBOX_API_BASE_URL` via `--dart-define`.
   - Never pass `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_JWT_SECRET`, `GEMINI_API_KEY`, or `OPENAI_API_KEY` into Flutter `--dart-define`.
2. **Backend Production Mode (`APP_ENV=production`)**:
   - Set `APP_ENV=production` on the backend container.
   - Replace `CORS_ALLOW_ORIGINS=["*"]` with explicit origins (or mobile-only origin list); `/ready` returns HTTP `503` if `APP_ENV=production` is paired with wildcard `*` CORS or missing `SUPABASE_ANON_KEY`.
   - Keep `RATE_LIMIT_ENABLED=true` (`RATE_LIMIT_REQUESTS_PER_MINUTE=60`, `AI_RATE_LIMIT_REQUESTS_PER_MINUTE=15`).
3. **Supabase Verification**:
   - Run [`supabase/tests/rls_and_rpc_verification.sql`](../supabase/tests/rls_and_rpc_verification.sql) in a transaction (`BEGIN; ... ROLLBACK;`) in Supabase SQL Editor to verify cross-tenant isolation and `SECURITY INVOKER` vector RPCs.
   - Verify **Authentication → Providers → Email → Confirm email** is enabled for production.
   - Confirm the `thumbnails` bucket remains **Private** (`public = false`).

---

## 2. FastAPI Backend Deployment (`backend/Dockerfile`)

[`backend/Dockerfile`](../backend/Dockerfile) packages the API with a non-root `savebox` user, HTTP security headers (`X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, `Cache-Control: no-store`), `/health` liveness, and `/ready` readiness checks.

### Option A: Google Cloud Run

```bash
gcloud builds submit backend --tag gcr.io/<gcp-project>/savebox-backend:latest

gcloud run deploy savebox-backend \
  --image gcr.io/<gcp-project>/savebox-backend:latest \
  --region asia-south1 \
  --platform managed \
  --allow-unauthenticated \
  --set-env-vars "APP_ENV=production,AI_PROVIDER=auto,ENABLE_AUTO_AI_ON_INGEST=true,SUPABASE_URL=https://<ref>.supabase.co,SUPABASE_ANON_KEY=<anon-key>,CORS_ALLOW_ORIGINS=[\"https://savebox.app\"]" \
  --set-secrets "SUPABASE_SERVICE_ROLE_KEY=savebox-service-role:latest,GEMINI_API_KEY=savebox-gemini-key:latest"
```

### Option B: Render

1. Create a **Web Service** rooted at `backend/` with runtime **Docker**.
2. Set **Health Check Path** to `/ready`.
3. Configure `APP_ENV=production`, `CORS_ALLOW_ORIGINS`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, and `GEMINI_API_KEY` / `OPENAI_API_KEY` as secret environment variables.

### Option C: Fly.io

```bash
fly launch --no-deploy --dockerfile backend/Dockerfile
fly secrets set \
  APP_ENV=production \
  SUPABASE_URL=https://<ref>.supabase.co \
  SUPABASE_ANON_KEY=<anon-key> \
  SUPABASE_SERVICE_ROLE_KEY=<service-role-key> \
  GEMINI_API_KEY=<gemini-key> \
  CORS_ALLOW_ORIGINS='["https://savebox.app"]'
fly deploy backend
```

---

## 3. Android Release Build (APK / Play Store `.aab`)

1. Generate an upload keystore **outside the Git repository** (never commit `*.jks`, `*.keystore`, or `android/key.properties`):

   ```bash
   keytool -genkey -v -keystore ~/savebox-upload-keystore.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. Copy [`android/key.properties.example`](../android/key.properties.example) to `android/key.properties` and fill in your keystore path and passwords.
3. Verify codegen, static analysis, and build the signed App Bundle (or APK):

   ```bash
   flutter pub get
   dart run build_runner build --delete-conflicting-outputs
   flutter analyze
   flutter test

   SAVEBOX_REQUIRE_RELEASE_SIGNING=true flutter build appbundle --release \
     --dart-define=SAVEBOX_SUPABASE_URL=https://<ref>.supabase.co \
     --dart-define=SAVEBOX_SUPABASE_ANON_KEY=<anon-key> \
     --dart-define=SAVEBOX_API_BASE_URL=https://api.savebox.app
   ```

   For local testing without Play Store keys, omit `SAVEBOX_REQUIRE_RELEASE_SIGNING=true` and run `flutter build apk --release`. R8 shrinking and Drift/SQLite ProGuard rules ([`android/app/proguard-rules.pro`](../android/app/proguard-rules.pro)) are enabled automatically.

---

## 4. iOS Release & TestFlight Verification (macOS / Xcode)

1. Complete the [`docs/SHARING_SETUP.md`](SHARING_SETUP.md) Xcode checklist once (`ShareExtension` target, `receive-sharing-intent` Swift package link, matching App Group `CUSTOM_GROUP_ID`, and **Embed Foundation Extensions** phase ordering).
2. Build and archive on macOS:

   ```bash
   flutter build ipa --release \
     --dart-define=SAVEBOX_SUPABASE_URL=https://<ref>.supabase.co \
     --dart-define=SAVEBOX_SUPABASE_ANON_KEY=<anon-key> \
     --dart-define=SAVEBOX_API_BASE_URL=https://api.savebox.app
   ```

3. Upload the `.ipa` to App Store Connect via **Xcode Organizer** or `xcrun altool` / **Transporter** and verify share-sheet ingestion on a physical device via TestFlight.
