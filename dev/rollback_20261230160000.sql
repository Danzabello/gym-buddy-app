-- Rollback for 20261230160000_search_usernames_exact. Restores search_usernames as it was on live on 2026-12-30
-- (from 20261029200000; md5 of pg_get_functiondef c80f7f42230503e5182d1b5347f9cbf0) with its grants.
-- Pre-change ACL: {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}. No table or row is touched.
-- An app built for the new function still works after this, but finds partial matches and shows every level as BEGINNER.
DROP FUNCTION public.search_usernames(text);

CREATE OR REPLACE FUNCTION public.search_usernames(q text)
 RETURNS TABLE(id uuid, username text, display_name text, avatar_id text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_escaped text;
  v_caller   uuid := auth.uid();
  v_attempts int  := 0;
BEGIN
  IF q IS NULL OR length(q) < 3 THEN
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

  -- Escape % and _ so they're treated as literal characters, not SQL LIKE
  -- wildcards (same convention as the client-side escape this replaces).
  v_escaped := replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_');

  RETURN QUERY
  SELECT up.id, up.username, up.display_name, up.avatar_id
  FROM public.user_profiles up
  WHERE up.username IS NOT NULL
    AND up.username ILIKE '%' || v_escaped || '%'
  LIMIT 10;
END;
$function$;
REVOKE EXECUTE ON FUNCTION public.search_usernames(text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.search_usernames(text) TO authenticated;
