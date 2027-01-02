-- 20270102210000_username_available: a metered "is this username free" check, and usernames stored in lowercase only.
-- Additive: no app build reads or writes differently because of it. Not a credit path.
-- Live on 2027-01-02: 59 profiles, 32 with a username, 0 with a capital, 0 duplicates ignoring capitals.
-- Rollback: dev/rollback_20270102210000.sql

-- 1. NULL (no username yet, Coach Max) passes a CHECK. Every app build already lowercases before it writes.
ALTER TABLE public.user_profiles
  ADD CONSTRAINT user_profiles_username_lowercase CHECK (username = lower(username));

-- 2. true = free or the caller's own, false = taken or too short, NULL = over the limit (the app says it could not check).
-- Shares search_usernames' meter and its 60 calls / 10 min on purpose: both answer "does this name exist".
CREATE FUNCTION public.is_username_available(p_username text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = public
AS $function$
DECLARE
  v_name     text := lower(btrim(p_username));
  v_caller   uuid := auth.uid();
  v_attempts int  := 0;
BEGIN
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'unauthenticated';
  END IF;
  IF v_name IS NULL OR length(v_name) < 3 THEN
    RETURN false;
  END IF;

  -- Same meter block as search_usernames. Over the cap it RETURNs: a RAISE would roll back the meter rows.
  BEGIN
    DELETE FROM username_search_attempts
     WHERE attempted_at < now() - interval '10 minutes';

    SELECT count(*) INTO v_attempts
      FROM username_search_attempts
     WHERE user_id = v_caller
       AND attempted_at >= now() - interval '10 minutes';

    IF v_attempts < 60 THEN
      INSERT INTO username_search_attempts (user_id) VALUES (v_caller);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_attempts := 0;   -- limiter unavailable: fail open
  END;

  IF v_attempts >= 60 THEN
    RETURN NULL;
  END IF;

  RETURN NOT EXISTS (SELECT 1 FROM user_profiles WHERE username = v_name AND id <> v_caller);
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.is_username_available(text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.is_username_available(text) TO authenticated;
