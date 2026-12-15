ALTER TABLE public.profiles ADD COLUMN positions text[];

UPDATE public.profiles SET positions = CASE
  WHEN secondary_position IS NULL OR secondary_position = primary_position
    THEN ARRAY[primary_position]
  ELSE ARRAY[primary_position, secondary_position]
END;

ALTER TABLE public.profiles ALTER COLUMN positions SET NOT NULL;

CREATE FUNCTION public.sync_profile_positions()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF (TG_OP = 'INSERT' AND NEW.positions IS NULL)
     OR (TG_OP = 'UPDATE' AND NEW.positions = OLD.positions
         AND (NEW.primary_position, NEW.secondary_position)
           IS DISTINCT FROM (OLD.primary_position, OLD.secondary_position)) THEN
    NEW.positions := ARRAY[NEW.primary_position];
    IF NEW.secondary_position IS NOT NULL AND NEW.secondary_position <> NEW.primary_position THEN
      NEW.positions := array_append(NEW.positions, NEW.secondary_position);
    END IF;
  END IF;

  IF NEW.positions IS NULL OR array_ndims(NEW.positions) IS DISTINCT FROM 1
     OR array_lower(NEW.positions, 1) IS DISTINCT FROM 1
     OR cardinality(NEW.positions) NOT BETWEEN 1 AND 4
     OR array_position(NEW.positions, NULL) IS NOT NULL
     OR NOT (NEW.positions <@ ARRAY['KL', 'DEF', 'ORT', 'FOR'])
     OR cardinality(NEW.positions) <> (SELECT count(DISTINCT p) FROM unnest(NEW.positions) AS p) THEN
    RAISE EXCEPTION 'Bir ile dört arasında farklı mevki seçin.';
  END IF;

  NEW.primary_position := NEW.positions[1];
  NEW.secondary_position := NEW.positions[2];
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_profiles_sync_positions
  BEFORE INSERT OR UPDATE OF positions, primary_position, secondary_position ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.sync_profile_positions();

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('player-avatars', 'player-avatars', true, 524288, ARRAY['image/jpeg']);

CREATE POLICY player_avatars_insert_own ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'player-avatars'
    AND (storage.foldername(name))[1] = (SELECT auth.uid())::text
    AND array_length(storage.foldername(name), 1) = 1);

CREATE POLICY player_avatars_select_own ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'player-avatars'
    AND (storage.foldername(name))[1] = (SELECT auth.uid())::text);

CREATE POLICY player_avatars_delete_own ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id = 'player-avatars'
    AND (storage.foldername(name))[1] = (SELECT auth.uid())::text);
