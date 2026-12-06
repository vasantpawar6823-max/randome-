# SAVEBOX — Detailed Implementation Plan

## Roadmap Phases

1. **Phase 1 — Project Setup & Foundation (Completed)**
   - Feature-based Clean Architecture under `lib/`
   - Validated dependencies (`flutter_riverpod: ^3.5.0`, `go_router: ^18.1.4`, `flutter_lints: ^6.0.0`)
   - Material 3 Design System (Light & Dark themes, platform tokens, spacing/radius/typography scales)
   - Stateful shell navigation across 5 routes (`/home`, `/library`, `/search`, `/collections`, `/settings`)
   - SAVEBOX Home Dashboard with honest empty/unconfigured state and test suite

2. **Phase 2 — Core UI Screens & Supabase Auth (Completed)**
   - Supabase PostgreSQL schema (`supabase/migrations/0001_initial_schema.sql`) with `pgvector`, `profiles`, `saved_items` (`canonical_url_hash` deduplication, `ai_category`, `edited_fields` jsonb, `tsvector` + GIN, `vector(1536)` + HNSW), `collections`, `collection_items`, `updated_at` triggers, strict RLS policies, and private `thumbnails` Storage bucket
   - Setup & runtime `--dart-define` guide (`docs/SUPABASE_SETUP.md`)
   - Nullable `SupabaseClient?` provider (`lib/core/supabase/`) driven by `AppConfig.isCloudConfigured` (no hardcoded keys or fake mock data)
   - Supabase Auth feature (`AuthScreen`, `AuthController`, `SupabaseAuthRepository`) and `/auth` route with conditional auth redirect
   - Library feature (`SupabaseLibraryRepository`, `LibraryController`, `LibraryScreen`) with filters, sort menu, `url_launcher` link opening, and edit-preserving `edited_fields` detail editor (`LibraryItemDetailSheet`)
   - Dashboard live Supabase wiring (`SupabaseDashboardRepository`) with clean unconfigured/signed-out empty fallback
   - Collections feature (`SupabaseCollectionsRepository`, `CollectionsController`, `CollectionsScreen`) with CRUD and collection detail view
   - Search feature (`SupabaseSearchRepository`, `SearchController`, `SearchScreen`) with PostgreSQL `tsvector` keyword FTS and honest Phase 4 semantic search notice
   - Persisted `ThemeMode` via `SharedPreferences` (`theme_mode_provider.dart`) and `SettingsScreen` with environment status, offline placeholder, and live account status/actions
   - Verified with `flutter analyze` (0 issues) and 67 passing unit and widget tests

3. **Phase 3 — Saving Engine & FastAPI Backend (Completed)**
   - Python FastAPI service (`backend/`) with Supabase JWT authentication, SSRF URL validation, platform detection & SHA-256 URL canonicalization (`app/services/url_canonicalizer.py`), compliant OpenGraph/oEmbed metadata extraction (`app/services/metadata_extractor.py`), and `POST /api/v1/saves/ingest` + `GET /api/v1/saves/{item_id}/thumbnail-url` (`app/api/v1/saves.py`) with private Supabase Storage thumbnail uploads
   - Flutter Saving feature (`lib/features/saving/`): `UrlDetector`, `SaveIngestResult`, `SavingRepository`, `FastApiSavingRepository`, `SavingController`, `ShareIntentCoordinator` (`receive_sharing_intent`), and `QuickSaveSheet` (live `PlatformBadge` preview, optional notes, optional collection selector, honest unconfigured-backend banner, duplicate-save feedback) wired into `HomeDashboardScreen`, `LibraryScreen`, and `SaveboxApp`
   - Mobile OS Share integration: Android `AndroidManifest.xml` (`singleTask` + `ACTION_SEND` `text/*`), iOS `Runner/Info.plist`, `ios/ShareExtension/ShareViewController.swift`, `ios/ShareExtension/Info.plist`, and `docs/SHARING_SETUP.md`
   - Verified with `flutter analyze` (0 issues), 103 passing Flutter unit and widget tests (`test/`), and 34 passing `pytest` tests (`backend/tests/`)

4. **Phase 4 — AI Intelligence (Completed)**
   - Supabase RPC migration (`supabase/migrations/0003_semantic_search_rpc.sql`): `match_saved_items` (`pgvector` cosine similarity) and `hybrid_search_saved_items` (`tsvector` + `pgvector` weighted ranking) running as `SECURITY INVOKER` with RLS enforced for `authenticated`
   - Server-side Gemini / OpenAI enrichment (`backend/app/ai/enrichment_service.py`): structured JSON categorization, summaries, hashtag normalization, and 1536-dim embeddings (`gemini-embedding-001` / `text-embedding-3-small`), auto-invoked on `/api/v1/saves/ingest` when configured and via `POST /api/v1/ai/enrich/{item_id}`
   - Strict user-edit preservation (`apply_ai_enrichment_preserving_edits`): AI updates never overwrite `category`, `hashtags`, `title`, `description`, or `user_notes` marked in `edited_fields`
   - Hybrid & semantic search API (`POST /api/v1/search`) + Flutter wiring (`SupabaseSearchRepository` semantic backend calls, `FastApiAiEnrichmentRepository`, and `"Enrich with AI"` action in `LibraryItemDetailSheet`)
   - Verified with `flutter analyze` (0 issues), 108 passing Flutter unit and widget tests, and 39 passing `pytest` tests

5. **Phase 5 — Offline Storage & Cross-Device Sync (Completed)**
   - Drift SQLite schema & codegen (`lib/core/storage/savebox_database.dart`, `savebox_database.g.dart` via `dart run build_runner build`) with `LocalSavedItems`, `LocalCollections`, `LocalCollectionItems`, `SyncOutbox`, and `SyncCursors`, wired at app startup via `localDatabaseProvider` (`buildAppProviderOverrides` in `lib/main.dart`)
   - Local `ThumbnailCacheService` (`lib/core/storage/thumbnail_cache_service.dart`) storing cached HTTP(S) thumbnails under `<appSupportDir>/thumbnails/<itemId>.<ext>` with size/MIME bounds and deduplicated fetches
   - `SyncEngine` & `SyncController` (`lib/core/sync/sync_engine.dart`) replaying FIFO `SyncOutbox` mutations (`saved_item`, `collection`, `collection_item`), running incremental `updated_at` delta pulls from Supabase, preserving unpushed `syncDirty` local edits, and caching thumbnails
   - Offline-first repository wrappers (`OfflineFirstLibraryRepository`, `OfflineFirstCollectionsRepository`, `OfflineFirstDashboardRepository`, `OfflineFirstSearchRepository`) providing transparent SQLite reads/keyword search and optimistic offline mutations
   - Live sync status & manual sync triggers in `EnvironmentStatusCard` (`SettingsScreen`) and Dashboard/Library `SyncStatusPill` + `OfflineStatusBanner`
   - Verified with `flutter analyze` (0 issues), 113 passing Flutter unit and widget tests, and 39 passing `pytest` tests

6. **Phase 6 — Testing, Security Hardening & Deployment (Completed in this milestone)**
   - Backend security hardening: `APP_ENV` production readiness validation (`/ready`), per-user/IP sliding-window rate limiting (`backend/app/core/rate_limit.py`), HTTP security response headers, strict `uuid.UUID` validation on `item_id` & `collection_id`, RLS-enforced user-JWT persistence + `attach_to_collection` ownership check + sanitized upstream error messages (`backend/app/services/supabase_persistence.py`), and multi-stage non-root `backend/Dockerfile` + `.dockerignore`
   - Android release hardening: added `INTERNET` permission and `android:allowBackup="false"` in `AndroidManifest.xml`, updated `applicationId = "com.savebox.app"`, added `key.properties` signing support (`android/key.properties.example`), R8 shrinking (`isMinifyEnabled`, `isShrinkResources`), and Drift/SQLite `proguard-rules.pro`
   - Supabase multi-tenant verification script (`supabase/tests/rls_and_rpc_verification.sql`) + live `get_advisors` security audit (`0` lints)
   - Reliability & security regression tests: `test/core/sync/sync_conflict_and_retry_test.dart` (partial outbox retry & dirty-row pull conflict preservation) and `backend/tests/test_security_hardening.py` (headers, `/ready`, UUID validation, 429 quotas, collection ownership, sanitized errors)
   - CI/CD & release docs: `.github/workflows/ci.yml`, `docs/DEPLOYMENT.md`, updated `docs/SHARING_SETUP.md`
   - Verified with `flutter analyze` (0 issues), 115 passing Flutter unit and widget tests, and 43 passing `pytest` tests
