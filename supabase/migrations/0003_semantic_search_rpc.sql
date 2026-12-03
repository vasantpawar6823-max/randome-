-- SAVEBOX Phase 4: pgvector semantic & hybrid search RPC functions
-- Migration: 0003_semantic_search_rpc.sql

CREATE OR REPLACE FUNCTION public.match_saved_items(
  query_embedding extensions.vector(1536),
  match_count int DEFAULT 20,
  filter_platform text DEFAULT NULL,
  filter_category text DEFAULT NULL,
  filter_collection_id uuid DEFAULT NULL,
  include_archived boolean DEFAULT false,
  similarity_threshold float8 DEFAULT 0.2
)
RETURNS TABLE (
  id uuid,
  user_id uuid,
  source_url text,
  canonical_url text,
  canonical_url_hash text,
  platform text,
  title text,
  description text,
  author_name text,
  author_handle text,
  category text,
  ai_category text,
  hashtags text[],
  user_notes text,
  ai_summary text,
  ai_status text,
  edited_fields jsonb,
  thumbnail_url text,
  thumbnail_storage_path text,
  is_favorite boolean,
  is_archived boolean,
  saved_at timestamptz,
  updated_at timestamptz,
  similarity float8
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public, extensions
AS $$
  SELECT
    si.id,
    si.user_id,
    si.source_url,
    si.canonical_url,
    si.canonical_url_hash,
    si.platform,
    si.title,
    si.description,
    si.author_name,
    si.author_handle,
    si.category,
    si.ai_category,
    si.hashtags,
    si.user_notes,
    si.ai_summary,
    si.ai_status,
    si.edited_fields,
    si.thumbnail_url,
    si.thumbnail_storage_path,
    si.is_favorite,
    si.is_archived,
    si.saved_at,
    si.updated_at,
    (1 - (si.embedding <=> query_embedding))::float8 AS similarity
  FROM public.saved_items si
  WHERE si.deleted_at IS NULL
    AND si.embedding IS NOT NULL
    AND (include_archived OR si.is_archived = false)
    AND (filter_platform IS NULL OR si.platform = filter_platform)
    AND (
      filter_category IS NULL
      OR lower(COALESCE(si.category, '')) = lower(filter_category)
      OR lower(COALESCE(si.ai_category, '')) = lower(filter_category)
    )
    AND (
      filter_collection_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.collection_items ci
        WHERE ci.item_id = si.id
          AND ci.collection_id = filter_collection_id
      )
    )
    AND (1 - (si.embedding <=> query_embedding)) >= similarity_threshold
  ORDER BY si.embedding <=> query_embedding ASC
  LIMIT LEAST(GREATEST(match_count, 1), 100);
$$;

REVOKE ALL ON FUNCTION public.match_saved_items(
  extensions.vector(1536),
  int,
  text,
  text,
  uuid,
  boolean,
  float8
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.match_saved_items(
  extensions.vector(1536),
  int,
  text,
  text,
  uuid,
  boolean,
  float8
) TO authenticated;

CREATE OR REPLACE FUNCTION public.hybrid_search_saved_items(
  query_text text,
  query_embedding extensions.vector(1536) DEFAULT NULL,
  match_count int DEFAULT 20,
  filter_platform text DEFAULT NULL,
  filter_category text DEFAULT NULL,
  filter_collection_id uuid DEFAULT NULL,
  include_archived boolean DEFAULT false
)
RETURNS TABLE (
  id uuid,
  user_id uuid,
  source_url text,
  canonical_url text,
  canonical_url_hash text,
  platform text,
  title text,
  description text,
  author_name text,
  author_handle text,
  category text,
  ai_category text,
  hashtags text[],
  user_notes text,
  ai_summary text,
  ai_status text,
  edited_fields jsonb,
  thumbnail_url text,
  thumbnail_storage_path text,
  is_favorite boolean,
  is_archived boolean,
  saved_at timestamptz,
  updated_at timestamptz,
  score float8
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public, extensions
AS $$
  WITH parsed AS (
    SELECT NULLIF(btrim(query_text), '') AS clean_query
  ),
  scored AS (
    SELECT
      si.*,
      CASE
        WHEN p.clean_query IS NOT NULL AND si.search_vector @@ websearch_to_tsquery('english', p.clean_query)
          THEN ts_rank_cd(si.search_vector, websearch_to_tsquery('english', p.clean_query))::float8
        ELSE 0.0
      END AS fts_score,
      CASE
        WHEN query_embedding IS NOT NULL AND si.embedding IS NOT NULL
          THEN GREATEST(0.0, (1 - (si.embedding <=> query_embedding))::float8)
        ELSE 0.0
      END AS vec_score
    FROM public.saved_items si
    CROSS JOIN parsed p
    WHERE si.deleted_at IS NULL
      AND (include_archived OR si.is_archived = false)
      AND (filter_platform IS NULL OR si.platform = filter_platform)
      AND (
        filter_category IS NULL
        OR lower(COALESCE(si.category, '')) = lower(filter_category)
        OR lower(COALESCE(si.ai_category, '')) = lower(filter_category)
      )
      AND (
        filter_collection_id IS NULL
        OR EXISTS (
          SELECT 1
          FROM public.collection_items ci
          WHERE ci.item_id = si.id
            AND ci.collection_id = filter_collection_id
        )
      )
  )
  SELECT
    s.id,
    s.user_id,
    s.source_url,
    s.canonical_url,
    s.canonical_url_hash,
    s.platform,
    s.title,
    s.description,
    s.author_name,
    s.author_handle,
    s.category,
    s.ai_category,
    s.hashtags,
    s.user_notes,
    s.ai_summary,
    s.ai_status,
    s.edited_fields,
    s.thumbnail_url,
    s.thumbnail_storage_path,
    s.is_favorite,
    s.is_archived,
    s.saved_at,
    s.updated_at,
    (LEAST(1.0, s.fts_score) * 0.35 + s.vec_score * 0.65)::float8 AS score
  FROM scored s
  WHERE s.fts_score > 0.0 OR s.vec_score >= 0.25
  ORDER BY score DESC, s.saved_at DESC
  LIMIT LEAST(GREATEST(match_count, 1), 100);
$$;

REVOKE ALL ON FUNCTION public.hybrid_search_saved_items(
  text,
  extensions.vector(1536),
  int,
  text,
  text,
  uuid,
  boolean
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.hybrid_search_saved_items(
  text,
  extensions.vector(1536),
  int,
  text,
  text,
  uuid,
  boolean
) TO authenticated;
