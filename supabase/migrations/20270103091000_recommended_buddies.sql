-- NULL: never chosen, so on for adults and off for under 18s. Private: read through get_my_profile.
ALTER TABLE public.user_profiles ADD COLUMN suggest_me boolean;
GRANT UPDATE (suggest_me) ON public.user_profiles TO authenticated;

-- 'adult', 'minor', or NULL when it is not certain. Age is asked once, so a 17, or a 16 a year later, may be 18 by now.
CREATE FUNCTION public._suggestion_group(p_age integer, p_joined timestamptz) RETURNS text
LANGUAGE sql STABLE SET search_path = public AS $$
  SELECT CASE WHEN p_age >= 18 THEN 'adult'
              WHEN p_age = 16 AND p_joined > now() - interval '1 year' THEN 'minor' END $$;
REVOKE EXECUTE ON FUNCTION public._suggestion_group(integer, timestamptz) FROM PUBLIC, anon, authenticated;

-- Its own meter, 30 calls in 10 minutes: a search never uses it up, nor the other way round.
CREATE TABLE public.buddy_suggestion_attempts (
  id           bigserial   PRIMARY KEY,
  user_id      uuid        NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  attempted_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX buddy_suggestion_attempts_user_time_idx ON public.buddy_suggestion_attempts (user_id, attempted_at DESC);
ALTER TABLE public.buddy_suggestion_attempts ENABLE ROW LEVEL SECURITY;  -- and no policy
REVOKE ALL ON TABLE public.buddy_suggestion_attempts FROM PUBLIC, anon, authenticated;
REVOKE ALL ON SEQUENCE public.buddy_suggestion_attempts_id_seq FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.recommended_buddies()
RETURNS TABLE(id uuid, username text, avatar_id text, buddies_in_common integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_me       uuid := auth.uid();
  v_group    text;
  v_attempts int := 0;
BEGIN
  IF v_me IS NULL THEN RAISE EXCEPTION 'unauthenticated'; END IF;

  SELECT _suggestion_group(p.age, p.created_at) INTO v_group
  FROM user_profiles p WHERE p.id = v_me AND p.onboarding_completed;
  IF v_group IS NULL THEN RETURN; END IF;

  -- Same meter block as search_usernames. Over the cap it RETURNs: a RAISE would roll back the meter rows.
  BEGIN
    DELETE FROM buddy_suggestion_attempts WHERE attempted_at < now() - interval '10 minutes';
    SELECT count(*) INTO v_attempts FROM buddy_suggestion_attempts
     WHERE user_id = v_me AND attempted_at >= now() - interval '10 minutes';
    IF v_attempts < 30 THEN INSERT INTO buddy_suggestion_attempts (user_id) VALUES (v_me); END IF;
  EXCEPTION WHEN OTHERS THEN
    v_attempts := 0;   -- limiter unavailable: fail open
  END;
  IF v_attempts >= 30 THEN RETURN; END IF;

  RETURN QUERY
  WITH mine AS (
    SELECT f.friend_id AS b FROM friendships f WHERE f.user_id = v_me AND f.status = 'accepted'
    UNION ALL
    SELECT f.user_id FROM friendships f WHERE f.friend_id = v_me AND f.status = 'accepted'
  ), theirs AS (
    SELECT f.friend_id AS c FROM mine JOIN friendships f ON f.user_id = mine.b AND f.status = 'accepted'
    UNION ALL
    SELECT f.user_id FROM mine JOIN friendships f ON f.friend_id = mine.b AND f.status = 'accepted'
  ), counted AS (   -- one row per pair in friendships (unique_friendship), so this counts people
    SELECT t.c, count(*)::int AS n FROM theirs t WHERE t.c <> v_me GROUP BY t.c HAVING count(*) >= 2
  )
  SELECT p.id, p.username, p.avatar_id, k.n
  FROM counted k JOIN user_profiles p ON p.id = k.c
  WHERE p.onboarding_completed AND p.is_bot IS NOT TRUE AND p.username IS NOT NULL
    AND _suggestion_group(p.age, p.created_at) = v_group
    AND coalesce(p.suggest_me, v_group = 'adult')
    AND NOT EXISTS (SELECT 1 FROM friendships f   -- buddies now, or a request either way
                    WHERE (f.user_id = v_me AND f.friend_id = p.id) OR (f.user_id = p.id AND f.friend_id = v_me))
    AND NOT EXISTS (SELECT 1 FROM chat_blocks b
                    WHERE (b.blocker_id = v_me AND b.blocked_id = p.id) OR (b.blocker_id = p.id AND b.blocked_id = v_me))
    AND NOT EXISTS (SELECT 1 FROM buddy_suggestion_exclusions e WHERE e.user_id = v_me AND e.other_id = p.id)
  ORDER BY k.n DESC, p.id
  LIMIT 5;
END $$;
REVOKE EXECUTE ON FUNCTION public.recommended_buddies() FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.recommended_buddies() TO authenticated;

-- The X. Says nothing about whether the account exists.
CREATE FUNCTION public.hide_recommended_buddy(p_user_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_me uuid := auth.uid();
BEGIN
  IF v_me IS NULL THEN RAISE EXCEPTION 'unauthenticated'; END IF;
  IF (SELECT count(*) FROM buddy_suggestion_exclusions
      WHERE user_id = v_me AND created_at > now() - interval '1 day') >= 50 THEN
    RAISE EXCEPTION 'too_many_hides';
  END IF;
  INSERT INTO buddy_suggestion_exclusions (user_id, other_id)
  SELECT v_me, p.id FROM user_profiles p WHERE p.id = p_user_id AND p.id <> v_me
  ON CONFLICT DO NOTHING;
END $$;
REVOKE EXECUTE ON FUNCTION public.hide_recommended_buddy(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.hide_recommended_buddy(uuid) TO authenticated;
