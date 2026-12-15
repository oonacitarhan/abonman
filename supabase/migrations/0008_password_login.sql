CREATE SCHEMA IF NOT EXISTS abonman_private;
REVOKE ALL ON SCHEMA abonman_private FROM PUBLIC, anon, authenticated;

CREATE TABLE abonman_private.login_credentials (
  name text PRIMARY KEY,
  key_digest bytea NOT NULL CHECK (octet_length(key_digest) = 32)
);

REVOKE ALL ON TABLE abonman_private.login_credentials FROM PUBLIC, anon, authenticated;

-- The application can resolve usernames without a full service-role key.
CREATE FUNCTION public.rpc_lookup_password_login(p_username text, p_lookup_key text)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_username IS NULL OR p_username !~ '^[a-z0-9._-]{3,32}$'
     OR p_lookup_key IS NULL OR length(p_lookup_key) <> 64
     OR NOT EXISTS (
       SELECT 1 FROM abonman_private.login_credentials
       WHERE name = 'username_lookup'
         AND key_digest = pg_catalog.sha256(pg_catalog.convert_to(p_lookup_key, 'UTF8'))
     ) THEN
    RETURN NULL;
  END IF;

  RETURN public.rpc_resolve_login_email(p_username);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.rpc_lookup_password_login(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rpc_lookup_password_login(text, text) TO anon, authenticated;
