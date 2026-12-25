-- 0023: Let a player block another player.
--
-- App Store guideline 1.2 asks apps with user-generated content (names and
-- profile photos here) for a way to block abusive users. A block is personal:
-- the client hides the blocked player's name and photo for the blocker only.
-- It follows the account, so it applies in every shared group and survives
-- leaving and rejoining. Squads, the waitlist, teams and statistics do not
-- change, and the blocked player is not told.

CREATE TABLE abonman_private.user_blocks (
  blocker_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  blocked_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (blocker_id, blocked_id),
  CONSTRAINT user_blocks_not_self_chk CHECK (blocker_id <> blocked_id)
);
CREATE INDEX user_blocks_blocked_idx ON abonman_private.user_blocks (blocked_id);
REVOKE ALL ON abonman_private.user_blocks FROM PUBLIC, anon, authenticated;

-- The caller's own list. member_ids covers only groups the caller is in, and
-- includes former memberships because the match log still names them.
CREATE FUNCTION public.rpc_get_blocked_users()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'blocked_id', b.blocked_id,
    'blocked_name', p.display_name,
    'member_ids', (
      SELECT COALESCE(jsonb_agg(m.id ORDER BY m.id), '[]'::jsonb)
      FROM (
        SELECT gm.id, gm.group_id FROM public.group_members gm
         WHERE gm.user_id = b.blocked_id
        UNION
        SELECT d.member_id, d.group_id FROM abonman_private.departed_members d
         WHERE d.user_id = b.blocked_id
      ) m
      WHERE public.is_group_member(m.group_id)
    )
  ) ORDER BY b.created_at DESC, b.blocked_id), '[]'::jsonb)
  FROM abonman_private.user_blocks b
  JOIN public.profiles p ON p.id = b.blocked_id
  WHERE b.blocker_id = (SELECT auth.uid());
$$;

-- Both changes return the new list, so the client needs no second request.
CREATE FUNCTION public.rpc_block_member(p_member_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  uid uuid := auth.uid();
  target public.group_members%ROWTYPE;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;
  SELECT * INTO target FROM public.group_members
   WHERE id = p_member_id AND merged_into_member_id IS NULL;
  IF NOT FOUND OR NOT public.is_group_member(target.group_id) THEN
    RAISE EXCEPTION 'Bu oyuncu grubunda bulunamadı.';
  END IF;
  IF target.user_id IS NULL THEN
    RAISE EXCEPTION 'Yalnızca hesabı olan oyuncuları engelleyebilirsin.';
  END IF;
  IF target.user_id = uid THEN
    RAISE EXCEPTION 'Kendini engelleyemezsin.';
  END IF;

  INSERT INTO abonman_private.user_blocks (blocker_id, blocked_id)
    VALUES (uid, target.user_id)
    ON CONFLICT DO NOTHING;
  RETURN public.rpc_get_blocked_users();
END;
$$;

CREATE FUNCTION public.rpc_unblock_user(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;
  DELETE FROM abonman_private.user_blocks
   WHERE blocker_id = auth.uid() AND blocked_id = p_user_id;
  RETURN public.rpc_get_blocked_users();
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_get_blocked_users() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_block_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.rpc_unblock_user(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_get_blocked_users() TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_block_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rpc_unblock_user(uuid) TO authenticated;
