CREATE FUNCTION public.rpc_validate_password_registration_key(p_lookup_key text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM abonman_private.login_credentials
    WHERE name = 'username_lookup'
      AND length(p_lookup_key) = 64
      AND key_digest = pg_catalog.sha256(pg_catalog.convert_to(p_lookup_key, 'UTF8'))
  );
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_validate_password_registration_key(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_validate_password_registration_key(text) TO service_role;
