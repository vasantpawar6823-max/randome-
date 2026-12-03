# SAVEBOX — Detailed Implementation Plan

## Roadmap Phases

1. **Phase 1 — Project Setup & Foundation (Completed)**
   - Feature-based Clean Architecture under `lib/`
   - Validated dependencies (`flutter_riverpod: ^3.5.0`, `go_router: ^18.1.4`, `flutter_lints: ^6.0.0`)
   - Material 3 Design System (Light & Dark themes, platform tokens, spacing/radius/typography scales)
   - Stateful shell navigation across 5 routes (`/home`, `/library`, `/search`, `/collections`, `/settings`)
   - SAVEBOX Home Dashboard with honest empty/unconfigured state and test suite

2. **Phase 2 — Core UI Screens & Supabase Auth (Completed in this milestone)**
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

3. **Phase 3 — Saving Engine & FastAPI Backend (Planned)**
   - Android & iOS share intent integration (`receive_sharing_intent`)
   - FastAPI `/api/v1/saves/ingest` endpoint with platform detection, URL canonicalization, duplicate hashing, OpenGraph/oEmbed extraction, and Supabase Storage thumbnail uploads

4. **Phase 4 — AI Intelligence (Planned)**
   - Backend-only Gemini/OpenAI enrichment (categories, hashtags, summary, embeddings)
   - User-edit preservation (`edited_fields`) so AI updates never overwrite manual edits
   - Hybrid FTS (`tsvector`) + semantic (`pgvector`) search RPC/endpoint

5. **Phase 5 — Offline Storage & Cross-Device Sync (Planned)**
   - Drift SQLite local database, cached thumbnails, outbox queue, and delta sync

6. **Phase 6 — Testing, Security Hardening & Deployment (Planned)**
   - Android APK/AppBundle and iOS Share Extension verification, RLS/security audit, sync reliability tests
