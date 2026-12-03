# SAVEBOX — Supabase Setup Guide

This guide explains how to provision a Supabase project for SAVEBOX, apply the initial database schema migration, verify Storage bucket policies, and run the Flutter app with runtime `--dart-define` configuration without committing secrets.

---

## 1. Create a Supabase Project

1. Sign in to [Supabase](https://supabase.com/dashboard) and click **New project**.
2. Choose your organization, project name (e.g., `savebox`), database password, and region.
3. Wait for the database and services to finish provisioning.
4. Go to **Project Settings → API** (or **Data API / API Keys**) and note:
   - **Project URL** (e.g., `https://<project-ref>.supabase.co`)
   - **Publishable / `anon` key** (safe for client `--dart-define` with RLS enabled)

> **Security Warning:** Never place the `service_role` secret key or AI provider keys (Gemini / OpenAI) in the Flutter client or commit them to Git. Those keys belong exclusively in the backend environment.

---

## 2. Configure Authentication

1. In the Supabase Dashboard, open **Authentication → Providers**.
2. Ensure **Email** is enabled.
   - For local development/testing, you may optionally toggle **Confirm email** off under **Authentication → Providers → Email** so test accounts sign in immediately; keep email confirmation enabled for production.
3. Under **Authentication → URL Configuration**, add any deep-link / redirect URLs you use for mobile auth callbacks (optional for standard email/password sign-in).

---

## 3. Run the Initial Schema Migration

The database schema lives in [`supabase/migrations/0001_initial_schema.sql`](../supabase/migrations/0001_initial_schema.sql). It provisions:

- `extensions.vector` (`pgvector`) for semantic embeddings (`vector(1536)`)
- `public.profiles` (auto-populated via `on_auth_user_created` trigger)
- `public.saved_items` with:
  - `UNIQUE (user_id, canonical_url_hash)` for per-user deduplication
  - `category` and `ai_category` columns (matching `SavedItem.category` and `SavedItem.aiCategory`)
  - `edited_fields jsonb` (canonical object format `{"title": true, "category": true}`; JSON arrays are also permitted) to preserve user-edited fields over AI metadata updates
  - `search_vector tsvector` + GIN index (`idx_saved_items_search_vector`) for weighted full-text search
  - `embedding extensions.vector(1536)` + HNSW cosine index (`idx_saved_items_embedding_hnsw`)
- `public.collections` and `public.collection_items`
- `updated_at` triggers (`public.set_updated_at()`) on `profiles`, `saved_items`, and `collections`
- Strict Row-Level Security (RLS) policies on all tables and on `storage.objects`

### Option A: Using Supabase CLI (Recommended)

1. Install the [Supabase CLI](https://supabase.com/docs/guides/cli).
2. Log in and link your project from the repository root:

   ```bash
   supabase login
   supabase link --project-ref <your-project-ref>
   ```

3. Push migrations to your remote Supabase database:

   ```bash
   supabase db push
   ```

### Option B: Using the Supabase SQL Editor

1. Open **SQL Editor → New query** in the Supabase Dashboard.
2. Copy the full contents of [`supabase/migrations/0001_initial_schema.sql`](../supabase/migrations/0001_initial_schema.sql) and paste it into the editor.
3. Click **Run** and verify it completes with no errors.

---

## 4. Verify the `thumbnails` Storage Bucket & Policies

The migration creates a **private** Storage bucket named `thumbnails` (`public = false`, `5 MiB` max file size, allowing `image/jpeg`, `image/png`, `image/webp`, and `image/gif`) along with strict `storage.objects` RLS policies.

1. Open **Storage** in the Supabase Dashboard and confirm the **`thumbnails`** bucket exists and is marked **Private** (not Public).
2. Open **Storage → Policies** (or **Authentication → Policies** filtering `storage.objects`) and verify these four policies exist for `authenticated`:
   - `thumbnails_select_own`
   - `thumbnails_insert_own`
   - `thumbnails_update_own`
   - `thumbnails_delete_own`
3. Object paths must follow the user-scoped prefix convention:

   ```text
   <user_id>/<item_id>.<ext>
   ```

   Because the bucket is private, clients should fetch thumbnails via Supabase signed URLs (`createSignedUrl`) or authenticated downloads rather than public URLs.

---

## 5. Verify Tables, Indexes, and RLS

In the Supabase Dashboard:

1. Open **Database → Extensions** and confirm `vector` (`pgvector`) is enabled in the `extensions` schema.
2. Open **Table Editor** / **Authentication → Policies** and verify RLS is **Enabled** on:
   - `public.profiles`
   - `public.saved_items`
   - `public.collections`
   - `public.collection_items`
3. Quick verification query in **SQL Editor**:

   ```sql
   SELECT tablename, rowsecurity
   FROM pg_tables
   WHERE schemaname = 'public'
     AND tablename IN ('profiles', 'saved_items', 'collections', 'collection_items')
   ORDER BY tablename;
   ```

   All four tables should return `rowsecurity = true`.

---

## 6. Pass Runtime Configuration to Flutter Without Committing Secrets

`AppConfig` in [`lib/core/config/app_config.dart`](../lib/core/config/app_config.dart) reads configuration at compile/run time via `--dart-define`:

- `SAVEBOX_SUPABASE_URL`
- `SAVEBOX_SUPABASE_ANON_KEY`
- `SAVEBOX_API_BASE_URL` (optional until Phase 3 FastAPI backend is running)

When `SAVEBOX_SUPABASE_URL` or `SAVEBOX_SUPABASE_ANON_KEY` is omitted, `AppConfig.isCloudConfigured` evaluates to `false` and the app runs cleanly in unconfigured/local mode.

### Option A: Pass flags directly on the command line

```bash
flutter run \
  --dart-define=SAVEBOX_SUPABASE_URL=https://<your-project-ref>.supabase.co \
  --dart-define=SAVEBOX_SUPABASE_ANON_KEY=<your-anon-key>
```

For release builds:

```bash
flutter build apk --release \
  --dart-define=SAVEBOX_SUPABASE_URL=https://<your-project-ref>.supabase.co \
  --dart-define=SAVEBOX_SUPABASE_ANON_KEY=<your-anon-key>
```

### Option B: Use a local ignored `.env` file with `--dart-define-from-file`

1. Copy [`.env.example`](../.env.example) to `.env`:

   ```bash
   cp .env.example .env
   ```

   *(PowerShell: `Copy-Item .env.example .env`)*

2. Fill in your `SAVEBOX_SUPABASE_URL` and `SAVEBOX_SUPABASE_ANON_KEY` values in `.env`.
3. Run Flutter using `--dart-define-from-file`:

   ```bash
   flutter run --dart-define-from-file=.env
   ```

4. Confirm `.env` is ignored before committing (`.gitignore` already excludes `.env` and `.env.*` while keeping `.env.example`):

   ```bash
   git status
   ```
