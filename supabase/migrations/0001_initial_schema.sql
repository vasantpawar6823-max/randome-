-- SAVEBOX Initial PostgreSQL & Supabase Schema
-- Migration: 0001_initial_schema.sql
--
-- Covers:
--   1. Extensions (pgvector)
--   2. Shared trigger helpers (updated_at, search_vector, auth profile provisioning)
--   3. Core tables: profiles, saved_items, collections, collection_items
--   4. Indexes: B-tree, unique deduplication, GIN (FTS & hashtags), HNSW (pgvector)
--   5. Strict Row-Level Security (RLS) on all public tables
--   6. Private Storage bucket ('thumbnails') and user-scoped storage.objects RLS policies

-- ============================================================================
-- 1. Extensions
-- ============================================================================

CREATE SCHEMA IF NOT EXISTS extensions;

CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA extensions;

-- ============================================================================
-- 2. Trigger Functions
-- ============================================================================

-- Automatically updates `updated_at` to the current UTC timestamp on row updates.
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.updated_at = timezone('utc', now());
  RETURN NEW;
END;
$$;

-- Automatically provisions a profile row whenever a new user signs up in auth.users.
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, email, display_name, avatar_url)
  VALUES (
    NEW.id,
    NEW.email,
    COALESCE(NEW.raw_user_meta_data ->> 'display_name', NEW.raw_user_meta_data ->> 'full_name'),
    NEW.raw_user_meta_data ->> 'avatar_url'
  )
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

-- Maintains weighted full-text search vector across title, category, ai_category,
-- hashtags, description, AI summary, user notes, and author fields.
CREATE OR REPLACE FUNCTION public.saved_items_update_search_vector()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.search_vector :=
    setweight(to_tsvector('english', COALESCE(NEW.title, '')), 'A')
    || setweight(
      to_tsvector('english', concat_ws(' ', NEW.category, NEW.ai_category)),
      'B'
    )
    || setweight(
      to_tsvector('english', array_to_string(COALESCE(NEW.hashtags, '{}'::text[]), ' ')),
      'B'
    )
    || setweight(
      to_tsvector(
        'english',
        concat_ws(' ', NEW.description, NEW.ai_summary, NEW.user_notes, NEW.author_name, NEW.author_handle)
      ),
      'C'
    );
  RETURN NEW;
END;
$$;

-- ============================================================================
-- 3. Tables
-- ============================================================================

-- User profiles linked 1:1 with Supabase auth.users.
CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email text,
  display_name text,
  avatar_url text,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now())
);

-- Saved social media and web links.
-- `edited_fields` tracks keys manually edited by the user (canonical jsonb object shape:
-- {"title": true, "category": true}; jsonb arrays are also tolerated) so server-side AI
-- enrichment never overwrites user-curated metadata.
CREATE TABLE IF NOT EXISTS public.saved_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  source_url text NOT NULL,
  canonical_url text NOT NULL,
  canonical_url_hash text NOT NULL,
  platform text NOT NULL DEFAULT 'website',
  title text NOT NULL DEFAULT '',
  description text,
  author_name text,
  author_handle text,
  category text,
  ai_category text,
  hashtags text[] NOT NULL DEFAULT '{}'::text[],
  user_notes text,
  ai_summary text,
  ai_status text NOT NULL DEFAULT 'pending',
  edited_fields jsonb NOT NULL DEFAULT '{}'::jsonb,
  thumbnail_url text,
  thumbnail_storage_path text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  is_favorite boolean NOT NULL DEFAULT false,
  is_archived boolean NOT NULL DEFAULT false,
  search_vector tsvector,
  embedding extensions.vector(1536),
  saved_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  deleted_at timestamptz,

  CONSTRAINT saved_items_user_canonical_hash_unique UNIQUE (user_id, canonical_url_hash),
  CONSTRAINT saved_items_platform_check CHECK (
    platform IN ('instagram', 'youtube', 'facebook', 'threads', 'pinterest', 'x', 'website')
  ),
  CONSTRAINT saved_items_ai_status_check CHECK (
    ai_status IN ('pending', 'processing', 'completed', 'failed', 'skipped')
  ),
  CONSTRAINT saved_items_edited_fields_valid CHECK (
    jsonb_typeof(edited_fields) IN ('object', 'array')
  ),
  CONSTRAINT saved_items_metadata_is_object CHECK (jsonb_typeof(metadata) = 'object')
);

-- User-defined collections / folders.
CREATE TABLE IF NOT EXISTS public.collections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name text NOT NULL,
  description text,
  color_hex text,
  icon_name text,
  created_at timestamptz NOT NULL DEFAULT timezone('utc', now()),
  updated_at timestamptz NOT NULL DEFAULT timezone('utc', now()),

  CONSTRAINT collections_name_not_blank CHECK (char_length(btrim(name)) > 0)
);

-- Many-to-many membership linking saved_items to collections.
CREATE TABLE IF NOT EXISTS public.collection_items (
  collection_id uuid NOT NULL REFERENCES public.collections(id) ON DELETE CASCADE,
  item_id uuid NOT NULL REFERENCES public.saved_items(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  added_at timestamptz NOT NULL DEFAULT timezone('utc', now()),

  PRIMARY KEY (collection_id, item_id)
);

-- ============================================================================
-- 4. Indexes
-- ============================================================================

CREATE INDEX IF NOT EXISTS idx_saved_items_user_saved_at
  ON public.saved_items (user_id, saved_at DESC)
  WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_saved_items_user_updated_at
  ON public.saved_items (user_id, updated_at DESC);

CREATE INDEX IF NOT EXISTS idx_saved_items_user_platform
  ON public.saved_items (user_id, platform)
  WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_saved_items_user_category
  ON public.saved_items (user_id, category)
  WHERE deleted_at IS NULL AND category IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_saved_items_search_vector
  ON public.saved_items USING GIN (search_vector);

CREATE INDEX IF NOT EXISTS idx_saved_items_hashtags
  ON public.saved_items USING GIN (hashtags);

CREATE INDEX IF NOT EXISTS idx_saved_items_embedding_hnsw
  ON public.saved_items USING hnsw (embedding extensions.vector_cosine_ops)
  WITH (m = 16, ef_construction = 64);

CREATE UNIQUE INDEX IF NOT EXISTS idx_collections_user_lower_name
  ON public.collections (user_id, lower(btrim(name)));

CREATE INDEX IF NOT EXISTS idx_collection_items_user_collection
  ON public.collection_items (user_id, collection_id);

CREATE INDEX IF NOT EXISTS idx_collection_items_user_item
  ON public.collection_items (user_id, item_id);

-- ============================================================================
-- 5. Triggers
-- ============================================================================

DROP TRIGGER IF EXISTS trg_profiles_updated_at ON public.profiles;
CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_saved_items_updated_at ON public.saved_items;
CREATE TRIGGER trg_saved_items_updated_at
  BEFORE UPDATE ON public.saved_items
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_saved_items_search_vector ON public.saved_items;
CREATE TRIGGER trg_saved_items_search_vector
  BEFORE INSERT OR UPDATE OF title, category, ai_category, hashtags, description, ai_summary, user_notes, author_name, author_handle
  ON public.saved_items
  FOR EACH ROW
  EXECUTE FUNCTION public.saved_items_update_search_vector();

DROP TRIGGER IF EXISTS trg_collections_updated_at ON public.collections;
CREATE TRIGGER trg_collections_updated_at
  BEFORE UPDATE ON public.collections
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();

-- ============================================================================
-- 6. Row-Level Security (RLS) — Public Tables
-- ============================================================================

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.saved_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collection_items ENABLE ROW LEVEL SECURITY;

-- profiles policies
DROP POLICY IF EXISTS "profiles_select_own" ON public.profiles;
CREATE POLICY "profiles_select_own"
  ON public.profiles
  FOR SELECT
  TO authenticated
  USING ((SELECT auth.uid()) = id);

DROP POLICY IF EXISTS "profiles_insert_own" ON public.profiles;
CREATE POLICY "profiles_insert_own"
  ON public.profiles
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT auth.uid()) = id);

DROP POLICY IF EXISTS "profiles_update_own" ON public.profiles;
CREATE POLICY "profiles_update_own"
  ON public.profiles
  FOR UPDATE
  TO authenticated
  USING ((SELECT auth.uid()) = id)
  WITH CHECK ((SELECT auth.uid()) = id);

DROP POLICY IF EXISTS "profiles_delete_own" ON public.profiles;
CREATE POLICY "profiles_delete_own"
  ON public.profiles
  FOR DELETE
  TO authenticated
  USING ((SELECT auth.uid()) = id);

-- saved_items policies
DROP POLICY IF EXISTS "saved_items_select_own" ON public.saved_items;
CREATE POLICY "saved_items_select_own"
  ON public.saved_items
  FOR SELECT
  TO authenticated
  USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "saved_items_insert_own" ON public.saved_items;
CREATE POLICY "saved_items_insert_own"
  ON public.saved_items
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "saved_items_update_own" ON public.saved_items;
CREATE POLICY "saved_items_update_own"
  ON public.saved_items
  FOR UPDATE
  TO authenticated
  USING ((SELECT auth.uid()) = user_id)
  WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "saved_items_delete_own" ON public.saved_items;
CREATE POLICY "saved_items_delete_own"
  ON public.saved_items
  FOR DELETE
  TO authenticated
  USING ((SELECT auth.uid()) = user_id);

-- collections policies
DROP POLICY IF EXISTS "collections_select_own" ON public.collections;
CREATE POLICY "collections_select_own"
  ON public.collections
  FOR SELECT
  TO authenticated
  USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "collections_insert_own" ON public.collections;
CREATE POLICY "collections_insert_own"
  ON public.collections
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "collections_update_own" ON public.collections;
CREATE POLICY "collections_update_own"
  ON public.collections
  FOR UPDATE
  TO authenticated
  USING ((SELECT auth.uid()) = user_id)
  WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "collections_delete_own" ON public.collections;
CREATE POLICY "collections_delete_own"
  ON public.collections
  FOR DELETE
  TO authenticated
  USING ((SELECT auth.uid()) = user_id);

-- collection_items policies (verify ownership of both collection and item)
DROP POLICY IF EXISTS "collection_items_select_own" ON public.collection_items;
CREATE POLICY "collection_items_select_own"
  ON public.collection_items
  FOR SELECT
  TO authenticated
  USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "collection_items_insert_own" ON public.collection_items;
CREATE POLICY "collection_items_insert_own"
  ON public.collection_items
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT auth.uid()) = user_id
    AND EXISTS (
      SELECT 1
      FROM public.collections c
      WHERE c.id = collection_id
        AND c.user_id = (SELECT auth.uid())
    )
    AND EXISTS (
      SELECT 1
      FROM public.saved_items si
      WHERE si.id = item_id
        AND si.user_id = (SELECT auth.uid())
    )
  );

DROP POLICY IF EXISTS "collection_items_update_own" ON public.collection_items;
CREATE POLICY "collection_items_update_own"
  ON public.collection_items
  FOR UPDATE
  TO authenticated
  USING ((SELECT auth.uid()) = user_id)
  WITH CHECK (
    (SELECT auth.uid()) = user_id
    AND EXISTS (
      SELECT 1
      FROM public.collections c
      WHERE c.id = collection_id
        AND c.user_id = (SELECT auth.uid())
    )
    AND EXISTS (
      SELECT 1
      FROM public.saved_items si
      WHERE si.id = item_id
        AND si.user_id = (SELECT auth.uid())
    )
  );

DROP POLICY IF EXISTS "collection_items_delete_own" ON public.collection_items;
CREATE POLICY "collection_items_delete_own"
  ON public.collection_items
  FOR DELETE
  TO authenticated
  USING ((SELECT auth.uid()) = user_id);

-- ============================================================================
-- 7. Supabase Storage — Private 'thumbnails' Bucket & RLS Policies
-- ============================================================================

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'thumbnails',
  'thumbnails',
  false,
  5242880,
  ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif']
)
ON CONFLICT (id) DO UPDATE
SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- Enforce object key convention: <user_id>/<item_id>.<ext>
DROP POLICY IF EXISTS "thumbnails_select_own" ON storage.objects;
CREATE POLICY "thumbnails_select_own"
  ON storage.objects
  FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'thumbnails'
    AND (SELECT auth.uid())::text = (storage.foldername(name))[1]
  );

DROP POLICY IF EXISTS "thumbnails_insert_own" ON storage.objects;
CREATE POLICY "thumbnails_insert_own"
  ON storage.objects
  FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'thumbnails'
    AND (SELECT auth.uid())::text = (storage.foldername(name))[1]
  );

DROP POLICY IF EXISTS "thumbnails_update_own" ON storage.objects;
CREATE POLICY "thumbnails_update_own"
  ON storage.objects
  FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'thumbnails'
    AND (SELECT auth.uid())::text = (storage.foldername(name))[1]
  )
  WITH CHECK (
    bucket_id = 'thumbnails'
    AND (SELECT auth.uid())::text = (storage.foldername(name))[1]
  );

DROP POLICY IF EXISTS "thumbnails_delete_own" ON storage.objects;
CREATE POLICY "thumbnails_delete_own"
  ON storage.objects
  FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'thumbnails'
    AND (SELECT auth.uid())::text = (storage.foldername(name))[1]
  );
