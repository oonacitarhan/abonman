-- Existing paid entries were recorded by organizers. Only a player's own
-- report can be withdrawn by that player. Direct roster writes stay admin-only.
ALTER TABLE public.match_registrations
  ADD COLUMN fee_self_reported boolean NOT NULL DEFAULT false
  CHECK (NOT fee_self_reported OR fee_paid);

CREATE OR REPLACE FUNCTION public.rpc_toggle_fee_paid(
  p_match_id uuid,
  p_member_id uuid,
  p_paid boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_match public.matches%ROWTYPE;
  v_reg public.match_registrations%ROWTYPE;
  v_admin boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Giriş yapman gerekiyor.';
  END IF;
  IF p_paid IS NULL THEN
    RAISE EXCEPTION 'Ödeme durumunu belirt.';
  END IF;

  -- The selected membership and match must belong to the same group.
  -- Lock in the same order as registration and cancellation.
  SELECT m.* INTO v_match
  FROM public.matches m
  JOIN public.group_members gm ON gm.group_id = m.group_id AND gm.id = p_member_id
  WHERE m.id = p_match_id AND public.is_group_member(m.group_id)
  FOR UPDATE OF m;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Maç bulunamadı.';
  END IF;

  v_admin := public.is_group_admin(v_match.group_id);
  IF NOT v_admin THEN
    IF p_member_id IS DISTINCT FROM public.current_member_id(v_match.group_id) THEN
      RAISE EXCEPTION 'Yalnızca kendi ödemeni bildirebilirsin.';
    END IF;
    IF v_match.status = 'cancelled' OR NOT EXISTS (
      SELECT 1 FROM public.groups g
      WHERE g.id = v_match.group_id
        AND g.settings #> '{feature_toggles,fee_ledger}' = 'true'::jsonb
    ) THEN
      RAISE EXCEPTION 'Bu maçta saha hesabı kapalı.';
    END IF;
  END IF;

  SELECT * INTO v_reg FROM public.match_registrations
  WHERE group_id = v_match.group_id AND match_id = p_match_id AND member_id = p_member_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Oyuncunun bu maçta kaydı yok.';
  END IF;
  IF NOT v_admin THEN
    IF v_reg.status <> 'main' THEN
      RAISE EXCEPTION 'Ödeme bildirmek için asil kadroda olmalısın.';
    END IF;
    IF v_match.gk_fee_exempt AND v_reg.was_keeper THEN
      RAISE EXCEPTION 'Bu maçta kaleciler saha ücretinden muaf.';
    END IF;
    IF NOT p_paid AND v_reg.fee_paid AND NOT v_reg.fee_self_reported THEN
      RAISE EXCEPTION 'Yöneticinin kaydettiği ödemeyi yalnızca yönetici değiştirebilir.';
    END IF;
  END IF;

  -- A retry must not change the timestamp or take over an organizer's entry.
  IF v_reg.fee_paid <> p_paid THEN
    UPDATE public.match_registrations
    SET fee_paid = p_paid,
        fee_paid_at = CASE WHEN p_paid THEN now() END,
        fee_self_reported = p_paid AND NOT v_admin
    WHERE group_id = v_match.group_id AND match_id = p_match_id AND member_id = p_member_id
    RETURNING * INTO v_reg;
  END IF;

  RETURN jsonb_build_object(
    'match_id', p_match_id,
    'member_id', p_member_id,
    'fee_paid', v_reg.fee_paid,
    'fee_paid_at', v_reg.fee_paid_at,
    'fee_self_reported', v_reg.fee_self_reported
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_toggle_fee_paid(uuid, uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_toggle_fee_paid(uuid, uuid, boolean) TO authenticated;
