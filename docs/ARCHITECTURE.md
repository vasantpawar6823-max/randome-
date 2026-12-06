# SAVEBOX Architecture Guide

## Layering & Dependency Direction

`Presentation -> Application (Controllers / Use Cases) -> Domain (Entities & Repository Contracts) <- Data (Repositories & Data Sources)`

1. **Presentation (`lib/features/*/presentation`, `lib/core/theme`, `lib/core/router`, `lib/core/widgets`)**
   - Stateless/Consumer widgets, screens, and Material 3 theme tokens (`package:material_ui/material_ui.dart`), with `SharedPreferences`-persisted `ThemeMode`.
   - `go_router` stateful shell across `/home`, `/library`, `/search`, `/collections`, and `/settings`, plus `/auth` with conditional redirect when `AppConfig.isCloudConfigured` is `true`.
   - Communicates exclusively with Riverpod controllers/providers.
2. **Business Logic (`lib/features/*/domain`, `lib/features/*/application`)**
   - Pure Dart domain entities (`SavedItem` with `editedFields` tracking, `SavedItemPatch`, `UserCollection`, `SearchQuery`, `SearchResult`, `AuthUser`, `SettingsAccountStatus`), enums (`SocialPlatform`, `SearchMode`), abstract repository interfaces, and Riverpod `Notifier` / `AsyncNotifier` controllers.
3. **Data & Cloud Client (`lib/core/supabase/`, `lib/features/*/data`)**
   - `supabaseClientProvider` safely returns `SupabaseClient?` (`null` when `SAVEBOX_SUPABASE_URL` / `SAVEBOX_SUPABASE_ANON_KEY` are not supplied via `--dart-define`).
   - Implements domain repository contracts (`SupabaseAuthRepository`, `SupabaseDashboardRepository`, `SupabaseLibraryRepository`, `SupabaseCollectionsRepository`, `SupabaseSearchRepository`, `FastApiSavingRepository`) with honest unconfigured/signed-out states and zero fake mock data.
   - `SupabaseLibraryRepository` preserves and merges `edited_fields` jsonb on user metadata edits; `SupabaseSearchRepository` executes PostgreSQL `tsvector` keyword FTS and surfaces an honest Phase 4 unavailability notice for semantic search; `FastApiSavingRepository` posts share payloads with Supabase Bearer JWTs to `POST /api/v1/saves/ingest`.
4. **Supabase Database & Storage (`supabase/migrations/0001_initial_schema.sql`, `docs/SUPABASE_SETUP.md`)**
   - PostgreSQL schema with `pgvector`, `profiles`, `saved_items` (`canonical_url_hash` unique per user, `ai_category`, `edited_fields` jsonb, `tsvector` + GIN, `vector(1536)` + HNSW), `collections`, `collection_items`, `updated_at` triggers, strict RLS policies, and private `thumbnails` Storage bucket.
5. **Backend Services (`backend/` — Phases 3–6)**
   - Python FastAPI service validating Supabase JWTs and public HTTP(S) URLs against SSRF, enforcing per-user/IP rate limits (`app/core/rate_limit.py`), HTTP security headers, strict UUID validation, and RLS-enforced caller JWT persistence (`app/services/supabase_persistence.py`), plus canonicalizing URLs, extracting compliant oEmbed/OpenGraph metadata, uploading thumbnails to private Supabase Storage, and serving semantic/hybrid search (`GET /health`, `GET /ready`, `POST /api/v1/saves/ingest`, `POST /api/v1/ai/enrich/{item_id}`, `POST /api/v1/search`, `GET /api/v1/saves/{item_id}/thumbnail-url`).
6. **AI Processing (`backend/app/ai/` — Phase 4)**
   - Server-side Gemini/OpenAI categorization, hashtag normalization, concise summaries, and 1536-dim `pgvector` embeddings. User-edited fields (`edited_fields`) are strictly preserved via `apply_ai_enrichment_preserving_edits`.
7. **Local Storage & Sync (`lib/core/storage/`, `lib/core/sync/` — Phase 5)**
   - Drift SQLite database (`SaveboxDatabase` + `localDatabaseProvider`) caching `LocalSavedItems`, `LocalCollections`, `LocalCollectionItems`, FIFO `SyncOutbox`, and `SyncCursors`, plus local disk thumbnail caching via `ThumbnailCacheService`.
   - `OfflineFirstLibraryRepository`, `OfflineFirstCollectionsRepository`, `OfflineFirstDashboardRepository`, and `OfflineFirstSearchRepository` wrap remote repositories for offline SQLite fallback and optimistic mutations, coordinated by `SyncEngine` & `SyncController` with `edited_fields` / `syncDirty` preservation.
8. **CI/CD & Deployment (`.github/workflows/ci.yml`, `backend/Dockerfile`, `docs/DEPLOYMENT.md` — Phase 6)**
   - Containerized non-root FastAPI packaging, R8/ProGuard Android release signing setup, Supabase transactional RLS verification script (`supabase/tests/rls_and_rpc_verification.sql`), and automated GitHub Actions verification.
