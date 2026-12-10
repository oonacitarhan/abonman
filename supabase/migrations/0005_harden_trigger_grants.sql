-- ============================================================================
-- 0005_harden_trigger_grants.sql
-- Revoke direct EXECUTE on trigger functions from PUBLIC, anon, and authenticated
-- (PostgreSQL triggers execute without requiring caller EXECUTE privileges)
-- ============================================================================

REVOKE ALL ON FUNCTION public.ensure_single_active_season() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.set_group_id_from_match() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_updated_at() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.normalize_profile_username() FROM PUBLIC, anon, authenticated;
