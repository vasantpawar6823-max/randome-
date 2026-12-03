-- Hardens trigger function execution permissions and adds FK covering index.
-- Migration: 0002_harden_handle_new_user_and_indexes.sql

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM anon, authenticated;

CREATE INDEX IF NOT EXISTS idx_collection_items_item_id
  ON public.collection_items (item_id);
