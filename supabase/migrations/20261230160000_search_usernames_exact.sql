-- 20261230160000_search_usernames_exact: search_usernames finds one person, by the whole username. Not a credit path.
-- Replaces 20261029200000's body (live md5 c80f7f42230503e5182d1b5347f9cbf0, no caller in the app or in the database).
-- Changed: '%q%' ILIKE ... LIMIT 10 becomes equality, LIMIT 1, ignoring capitals, spaces around it and a leading @,
--   so the LIKE escaping goes; the caller is left out; fitness_level is new, for the result card.
-- Kept: under 3 characters returns nothing and costs nothing; 60 calls / 10 min per caller, over it no rows; fails open.
-- DROP and not CREATE OR REPLACE: the return type changes. That drops the grants, so they are stated again below.
-- Rollback: dev/rollback_20261230160000.sql.
DROP FUNCTION public.search_usernames(text);

CREATE FUNCTION public.search_usernames(q text)
 RETURNS TABLE(id uuid, username text, display_name text, avatar_id text, fitness_level text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_name     text := lower(btrim(regexp_replace(btrim(q), '^@', '')));
  v_caller   uuid := auth.uid();
  v_attempts int  := 0;
BEGIN
  IF v_name IS NULL OR length(v_name) < 3 THEN
    RETURN;
  END IF;

  -- Meter per caller, same shape as accept_invite: prune first (no cron
  -- sweep), wrapped so a limiter failure fails open. Short queries return
  -- above and cost nothing. Over the cap this RETURNs no rows rather than
  -- raising: a RAISE would roll back the meter rows this call is counted by.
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
    RETURN;
  END IF;

  -- ponytail: reads the whole table, an index on lower(username) when it is large.
  RETURN QUERY
  SELECT up.id, up.username, up.display_name, up.avatar_id, up.fitness_level
  FROM public.user_profiles up
  WHERE lower(up.username) = v_name
    AND up.id <> v_caller
  ORDER BY (up.username = v_name) DESC   -- a lowercase name wins over a copy with capitals
  LIMIT 1;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.search_usernames(text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.search_usernames(text) TO authenticated;
