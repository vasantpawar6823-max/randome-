# SAVEBOX

Universal social media saved-content manager for saving, organizing, searching, and syncing links from Instagram, YouTube, Facebook, Threads, Pinterest, X, and the web.

## Current Milestone: Phase 6 — Testing, Security Hardening & Deployment

Implemented across Phase 1 – Phase 6:
- Clean Architecture & feature-based modular folder structure under `lib/` and FastAPI backend under `backend/`
- Material 3 SAVEBOX Design System (`AppColors`, `AppTypography`, `AppSpacing`, `AppTheme`) with light/dark theme support and `SharedPreferences`-persisted `ThemeMode`
- Stateful multi-tab navigation via `go_router` (`StatefulShellRoute.indexedStack`) across `/home`, `/library`, `/search`, `/collections`, and `/settings`, plus `/auth` with conditional auth redirect when `AppConfig.isCloudConfigured` is `true`
- Safe nullable `SupabaseClient?` runtime bootstrap (`initializeSupabaseIfConfigured()` / `supabaseClientProvider`), `AuthScreen`, `AuthController`, and `SupabaseAuthRepository`
- Saving Engine (`lib/features/saving/`): `UrlDetector` (platform detection, tracking-parameter stripping, URL canonicalization, and SHA-256 `canonicalUrlHash` parity with `backend/app/services/url_canonicalizer.py`), `FastApiSavingRepository`, `SavingController`, `ShareIntentCoordinator` (`receive_sharing_intent`), and `QuickSaveSheet` wired into `HomeDashboardScreen`, `LibraryScreen`, and `SaveboxApp`
- Android (`AndroidManifest.xml` `INTERNET`, `allowBackup="false"`, `singleTask`, `ACTION_SEND` `text/*`, `key.properties` signing + R8 ProGuard) and iOS (`Runner/Info.plist`, `ios/ShareExtension/ShareViewController.swift`, `ios/ShareExtension/Info.plist`) OS share-sheet & release configuration ([docs/SHARING_SETUP.md](docs/SHARING_SETUP.md), [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md))
- FastAPI Saving & AI Backend (`backend/`): Supabase JWT verification (`app/core/security.py`), SSRF URL guards, per-user/IP sliding-window rate limiting (`app/core/rate_limit.py`), HTTP security headers (`X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, `Cache-Control: no-store`), strict UUID route/payload validation, RLS-enforced user JWT persistence & sanitized error handling (`app/services/supabase_persistence.py`), URL canonicalization, compliant OpenGraph/oEmbed metadata extraction, server-side Gemini/OpenAI enrichment preserving `edited_fields`, `GET /health`, `GET /ready`, `POST /api/v1/saves/ingest`, `POST /api/v1/ai/enrich/{item_id}`, `POST /api/v1/search`, and `GET /api/v1/saves/{item_id}/thumbnail-url`, packaged via [backend/Dockerfile](backend/Dockerfile)
- Offline-First Storage & Sync (`lib/core/storage/`, `lib/core/sync/`): Drift SQLite cache (`SaveboxDatabase` storing `LocalSavedItems`, `LocalCollections`, `LocalCollectionItems`, `SyncOutbox`, and `SyncCursors`), local `ThumbnailCacheService` (`<appSupportDir>/thumbnails/<itemId>.<ext>`), FIFO `SyncOutbox` mutation replay and incremental `updated_at` delta sync (`SyncEngine` / `SyncController`), and offline-first repositories preserving `syncDirty` & `edited_fields`
- SAVEBOX Home Dashboard (`HomeDashboardScreen` with live `SyncStatusPill` & `OfflineStatusBanner`), Library (`LibraryScreen` + `LibraryItemDetailSheet` with `"Enrich with AI"` and `edited_fields` preservation), Collections CRUD (`CollectionsScreen`), Keyword FTS & AI Semantic Search (`SearchScreen`), and Settings (`SettingsScreen` with Drift status & `"Sync"` trigger)
- Supabase PostgreSQL schema migrations ([0001_initial_schema.sql](supabase/migrations/0001_initial_schema.sql), [0002_harden_handle_new_user_and_indexes.sql](supabase/migrations/0002_harden_handle_new_user_and_indexes.sql), [0003_semantic_search_rpc.sql](supabase/migrations/0003_semantic_search_rpc.sql)) with `pgvector`, `tsvector` GIN FTS, HNSW vector index, `match_saved_items` / `hybrid_search_saved_items` RLS-enforced RPCs, strict RLS policies, private `thumbnails` Storage bucket, and transactional RLS SQL test script ([supabase/tests/rls_and_rpc_verification.sql](supabase/tests/rls_and_rpc_verification.sql))
- Verification & CI suite: GitHub Actions workflow ([.github/workflows/ci.yml](.github/workflows/ci.yml)), `flutter analyze` with 0 issues, 115 passing Flutter unit and widget tests under `test/`, and 43 passing `pytest` tests under `backend/tests/`

## Architecture & Setup

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md)
- [docs/SUPABASE_SETUP.md](docs/SUPABASE_SETUP.md)
- [docs/SHARING_SETUP.md](docs/SHARING_SETUP.md)
- [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md)

## Running (Requires Flutter SDK)

If native `android/` and `ios/` runner folders have not been generated yet on this machine (or to regenerate Drift `*.g.dart` outputs):

```bash
flutter create --platforms=android,ios .
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
```

Pass runtime environment values via `--dart-define` (never commit secrets — see [docs/SUPABASE_SETUP.md](docs/SUPABASE_SETUP.md)):

```bash
flutter run \
  --dart-define=SAVEBOX_SUPABASE_URL=https://your-project.supabase.co \
  --dart-define=SAVEBOX_SUPABASE_ANON_KEY=your-anon-key \
  --dart-define=SAVEBOX_API_BASE_URL=https://your-backend.example.com
```
