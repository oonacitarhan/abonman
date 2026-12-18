-- 0022: Let group admins remove a registered player from the group.
--
-- App Store guideline 1.2 asks apps with user-generated content (names and
-- profile photos here) to let people act on abusive users. Removal mirrors
-- rpc_leave_group: upcoming registrations are cancelled with FIFO promotion,
-- past results stay in the group, and the departed link lets a valid invitation
-- restore the history later. Admins can regenerate the invite code to keep a
-- removed player out.
--
-- Rules:
--   * Only owners and admins of the member's group can remove.
--   * Nobody removes themselves (use rpc_leave_group) or the owner.
--   * Only the owner removes another admin.
--   * Guests are deleted through the existing guest flow, not here.
--   * Removal is not a late cancellation for the removed player.

CREATE OR REPLACE FUNCTION public.rpc_remove_group_member(p_member_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  uid uuid := auth.uid();
  target public.group_members%ROWTYPE;
  actor public.group_members%ROWTYPE;
  v_last_pos text;
  fixture record;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'Giriş yapmanız gerekiyor.';
  END IF;

  SELECT * INTO target FROM public.group_members
   WHERE id = p_member_id AND merged_into_member_id IS NULL;
  IF NOT FOUND OR NOT public.is_group_admin(target.group_id) THEN
    RAISE EXCEPTION 'Bu oyuncuyu gruptan çıkarma yetkin yok.';
  END IF;

  -- Same lock order as rpc_leave_group: group, open matches, then the member.
  PERFORM 1 FROM public.groups WHERE id = target.group_id FOR NO KEY UPDATE;
  PERFORM 1 FROM public.matches
   WHERE group_id = target.group_id AND status NOT IN ('completed', 'cancelled')
   ORDER BY id FOR UPDATE;
  SELECT * INTO target FROM public.group_members
   WHERE id = p_member_id AND group_id = target.group_id AND merged_into_member_id IS NULL
   FOR UPDATE;
  SELECT * INTO actor FROM public.group_members
   WHERE group_id = target.group_id AND user_id = uid AND merged_into_member_id IS NULL;

  IF target.user_id IS NULL THEN
    RAISE EXCEPTION 'Bu oyuncu artık grupta değil.';
  END IF;
  IF target.user_id = uid THEN
    RAISE EXCEPTION 'Kendini çıkaramazsın. Gruptan ayrılmayı kullan.';
  END IF;
  IF target.role = 'owner' THEN
    RAISE EXCEPTION 'Grubun kurucusu gruptan çıkarılamaz.';
  END IF;
  IF target.role = 'admin' AND actor.role <> 'owner' THEN
    RAISE EXCEPTION 'Bir yöneticiyi yalnızca kurucu çıkarabilir.';
  END IF;

  FOR fixture IN
    SELECT m.id FROM public.matches m
    JOIN public.match_registrations r ON r.match_id = m.id AND r.group_id = m.group_id
     WHERE m.group_id = target.group_id AND r.member_id = target.id
       AND r.status IN ('main', 'waitlist') AND m.status NOT IN ('completed', 'cancelled')
     ORDER BY m.id
  LOOP
    PERFORM public.rpc_cancel_registration(fixture.id, target.id);
    UPDATE public.match_registrations
       SET is_late_cancel = false
     WHERE group_id = target.group_id AND match_id = fixture.id AND member_id = target.id;
  END LOOP;

  SELECT p.primary_position INTO v_last_pos FROM public.profiles p WHERE p.id = target.user_id;

  INSERT INTO abonman_private.departed_members(group_id, user_id, member_id)
    VALUES (target.group_id, target.user_id, target.id);
  UPDATE public.group_members
     SET user_id = NULL, role = 'member', last_position = COALESCE(v_last_pos, last_position)
   WHERE group_id = target.group_id AND id = target.id;
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_remove_group_member(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_remove_group_member(uuid) TO authenticated;
