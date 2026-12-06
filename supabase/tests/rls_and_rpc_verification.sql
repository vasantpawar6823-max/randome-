-- SAVEBOX Phase 6: Row-Level Security & RPC Isolation Verification Script
-- Runs inside a rolled-back transaction so zero test data persists in Supabase.
-- Execute in Supabase SQL Editor or CI via psql / supabase_mcp execute_sql.

BEGIN;

DO $$
DECLARE
  user_a uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1';
  user_b uuid := 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2';
  item_a uuid := '11111111-1111-4111-8111-111111111111';
  item_b uuid := '22222222-2222-4222-8222-222222222222';
  col_a  uuid := '33333333-3333-4333-8333-333333333333';
  col_b  uuid := '44444444-4444-4444-8444-444444444444';
  vec_a  extensions.vector(1536);
  cnt    int;
  updated_cnt int;
  cross_link_blocked boolean := false;
BEGIN
  -- Build a unit-like 1536-dim test vector using array_fill
  SELECT (array_fill(0.1::float4, ARRAY[1536]))::extensions.vector(1536) INTO vec_a;

  -- Seed two synthetic auth.users rows cleanly (trigger creates public.profiles)
  INSERT INTO auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  VALUES
    (user_a, 'authenticated', 'authenticated', 'rls-a@savebox.test', '{"display_name":"User A"}', now(), now()),
    (user_b, 'authenticated', 'authenticated', 'rls-b@savebox.test', '{"display_name":"User B"}', now(), now())
  ON CONFLICT (id) DO NOTHING;

  -- Seed saved_items & collections owned by User A and User B as superuser/owner
  INSERT INTO public.saved_items (id, user_id, source_url, canonical_url, canonical_url_hash, platform, title, ai_summary, embedding)
  VALUES
    (item_a, user_a, 'https://example.com/a', 'https://example.com/a', 'hash_a', 'website', 'Alpha Flutter Architecture', 'User A summary', vec_a),
    (item_b, user_b, 'https://example.com/b', 'https://example.com/b', 'hash_b', 'youtube', 'Beta Flutter Architecture', 'User B secret summary', vec_a);

  INSERT INTO public.collections (id, user_id, name)
  VALUES
    (col_a, user_a, 'A Folder'),
    (col_b, user_b, 'B Secret Folder');

  INSERT INTO public.collection_items (collection_id, item_id, user_id)
  VALUES
    (col_b, item_b, user_b);

  -- Switch execution context to authenticated User A
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', user_a::text, 'role', 'authenticated')::text,
    true
  );

  -- 1. User A sees ONLY User A's profile, saved_items, and collections
  SELECT count(*) INTO cnt FROM public.profiles WHERE id IN (user_a, user_b);
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'RLS failure on profiles: expected 1 row for User A, got %', cnt;
  END IF;

  SELECT count(*) INTO cnt FROM public.saved_items WHERE id IN (item_a, item_b);
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'RLS failure on saved_items SELECT: expected 1 row, got %', cnt;
  END IF;

  SELECT count(*) INTO cnt FROM public.collections WHERE id IN (col_a, col_b);
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'RLS failure on collections SELECT: expected 1 row, got %', cnt;
  END IF;

  -- 2. User A cannot UPDATE or DELETE User B's saved_item
  UPDATE public.saved_items SET title = 'Hijacked' WHERE id = item_b;
  GET DIAGNOSTICS updated_cnt = ROW_COUNT;
  IF updated_cnt <> 0 THEN
    RAISE EXCEPTION 'RLS failure on saved_items UPDATE: User A modified User B row';
  END IF;

  DELETE FROM public.saved_items WHERE id = item_b;
  GET DIAGNOSTICS updated_cnt = ROW_COUNT;
  IF updated_cnt <> 0 THEN
    RAISE EXCEPTION 'RLS failure on saved_items DELETE: User A deleted User B row';
  END IF;

  -- 3. User A cannot insert User B's collection_id into collection_items
  BEGIN
    INSERT INTO public.collection_items (collection_id, item_id, user_id)
    VALUES (col_b, item_a, user_a);
  EXCEPTION WHEN insufficient_privilege THEN
    cross_link_blocked := true;
  END;
  IF NOT cross_link_blocked THEN
    RAISE EXCEPTION 'RLS failure: User A was allowed to attach item to User B collection';
  END IF;

  -- 4. SECURITY INVOKER pgvector & hybrid RPCs return ONLY User A rows
  SELECT count(*) INTO cnt
  FROM public.match_saved_items(vec_a, 10, NULL, NULL, NULL, false, 0.0)
  WHERE id IN (item_a, item_b);
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'RPC failure on match_saved_items: expected 1 row for User A, got %', cnt;
  END IF;

  SELECT count(*) INTO cnt
  FROM public.hybrid_search_saved_items('Flutter Architecture', vec_a, 10, NULL, NULL, NULL, false, 0.7, 0.3)
  WHERE id IN (item_a, item_b);
  IF cnt <> 1 THEN
    RAISE EXCEPTION 'RPC failure on hybrid_search_saved_items: expected 1 row for User A, got %', cnt;
  END IF;

  RESET ROLE;
END $$;

ROLLBACK;
