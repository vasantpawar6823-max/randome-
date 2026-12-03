# SAVEBOX

Universal social media saved-content manager for saving, organizing, searching, and syncing links from Instagram, YouTube, Facebook, Threads, Pinterest, X, and the web.

## Current Milestone: Phase 2 — Core UI Screens & Supabase Auth

Implemented across Phase 1 & Phase 2:
- Clean Architecture & feature-based modular folder structure under `lib/`
- Material 3 SAVEBOX Design System (`AppColors`, `AppTypography`, `AppSpacing`, `AppTheme`) with light/dark theme support and `SharedPreferences`-persisted `ThemeMode`
- Stateful multi-tab navigation via `go_router` (`StatefulShellRoute.indexedStack`) across `/home`, `/library`, `/search`, `/collections`, and `/settings`, plus `/auth` with conditional auth redirect when `AppConfig.isCloudConfigured` is `true`
- Safe nullable `SupabaseClient?` runtime bootstrap (`initializeSupabaseIfConfigured()` / `supabaseClientProvider`), `AuthScreen`, `AuthController`, and `SupabaseAuthRepository`
- SAVEBOX Home Dashboard (`HomeDashboardScreen`) backed by `SupabaseDashboardRepository` when cloud is configured and authenticated, with clean empty/unconfigured fallback
- Library (`LibraryScreen`) with platform, category, favorites, and archive filters, sort order, `url_launcher` link opening, and an edit-preserving `edited_fields` detail editor (`LibraryItemDetailSheet`) backed by `SupabaseLibraryRepository`
- Collections (`CollectionsScreen`) with create, rename, and delete CRUD plus collection detail view backed by `SupabaseCollectionsRepository`
- Search (`SearchScreen`) with PostgreSQL `tsvector` keyword full-text search (`SupabaseSearchRepository`) and an honest Phase 4 backend/`pgvector` notice for semantic search mode
- Settings (`SettingsScreen`) with persisted `ThemeMode` selector, live account sign-in/sign-out status slot, cloud/API environment status from `AppConfig`, and Phase 5 offline storage placeholder
- Supabase PostgreSQL schema migration ([supabase/migrations/0001_initial_schema.sql](supabase/migrations/0001_initial_schema.sql)) with `pgvector`, `tsvector` GIN FTS, HNSW vector index, `edited_fields` tracking, strict RLS policies, and private `thumbnails` Storage bucket
- Verification suite: `flutter analyze` with 0 issues and 67 passing unit and widget tests under `test/`

## Architecture & Setup

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md)
- [docs/SUPABASE_SETUP.md](docs/SUPABASE_SETUP.md)

## Running (Requires Flutter SDK)

If native `android/` and `ios/` runner folders have not been generated yet on this machine:

```bash
flutter create --platforms=android,ios .
flutter pub get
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
