-- Stars per person. team_streaks.is_favorite is one flag for both members, so a
-- buddy's star showed for me. Now each person has their own rows here: a row is
-- a star. The old column stays, unused by the new app.
-- Rollback: dev/rollback_20261229170000.sql.
SET LOCAL lock_timeout = '3s';

CREATE TABLE public.buddy_stars (
  team_id    uuid NOT NULL,
  user_id    uuid NOT NULL DEFAULT auth.uid(),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (team_id, user_id),
  -- Only a member can star a team. The star goes with the membership, so also
  -- when a buddy is removed or an account is deleted.
  FOREIGN KEY (team_id, user_id)
    REFERENCES public.team_members (team_id, user_id) ON DELETE CASCADE
);

ALTER TABLE public.buddy_stars ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.buddy_stars FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.buddy_stars TO authenticated;

CREATE POLICY buddy_stars_select_own ON public.buddy_stars
  FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()));
CREATE POLICY buddy_stars_insert_own ON public.buddy_stars
  FOR INSERT TO authenticated WITH CHECK (user_id = (SELECT auth.uid()));
CREATE POLICY buddy_stars_delete_own ON public.buddy_stars
  FOR DELETE TO authenticated USING (user_id = (SELECT auth.uid()));

-- Today's stars carry over to both members.
INSERT INTO public.buddy_stars (team_id, user_id)
SELECT tm.team_id, tm.user_id
FROM public.team_streaks ts
JOIN public.buddy_teams bt ON bt.id = ts.team_id
JOIN public.team_members tm ON tm.team_id = ts.team_id
WHERE ts.is_favorite AND NOT bt.is_coach_max_team
ON CONFLICT DO NOTHING;

-- The live body (compared with pg_get_functiondef on 2026-12-29: the same as
-- 20260821224035) with one line changed: is_favorite.
CREATE OR REPLACE FUNCTION public.get_user_streaks(p_user_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  result JSON;
  -- The viewer's own local today (was CURRENT_DATE, i.e. UTC).
  v_today date := (now() AT TIME ZONE public.safe_user_tz(p_user_id))::date;
BEGIN
  -- End-user JWTs may only query themselves; NULL auth.uid() = trusted
  -- server-side context (service_role / admin), allowed through.
  IF auth.uid() IS NOT NULL AND auth.uid() IS DISTINCT FROM p_user_id THEN
    RAISE EXCEPTION 'forbidden';
  END IF;

  SELECT json_agg(team_data) INTO result
  FROM (
    SELECT
      bt.id as team_id,
      bt.team_name,
      bt.team_emoji,
      bt.is_coach_max_team,
      ts.id as streak_id,
      ts.current_streak,
      ts.best_streak,
      ts.total_workouts,
      ts.longest_streak,
      ts.last_workout_date,
      ts.last_interaction_at,
      -- The caller's own star (was ts.is_favorite, shared by both members).
      EXISTS (
        SELECT 1 FROM buddy_stars s
        WHERE s.team_id = bt.id AND s.user_id = p_user_id
      ) as is_favorite,
      (
        SELECT json_agg(m)
        FROM (
          SELECT up.id as user_id, up.display_name, up.avatar_id, up.username
          FROM team_members tm2
          JOIN user_profiles up ON up.id = tm2.user_id
          WHERE tm2.team_id = bt.id
        ) m
      ) as members,
      (
        SELECT json_agg(c)
        FROM (
          SELECT sc.user_id, sc.check_in_time as checked_in_at
          FROM daily_team_checkins sc
          WHERE sc.team_streak_id = ts.id
          AND sc.check_in_date = v_today
        ) c
      ) as today_check_ins
    FROM team_members tm
    JOIN buddy_teams bt ON bt.id = tm.team_id
    LEFT JOIN team_streaks ts ON ts.team_id = bt.id AND ts.is_active = true
    WHERE tm.user_id = p_user_id
      -- A team needs someone other than the viewer in it to be a buddy team.
      AND EXISTS (
        SELECT 1 FROM team_members tm3
        WHERE tm3.team_id = bt.id
          AND tm3.user_id <> p_user_id
      )
  ) team_data;

  RETURN result;
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.get_user_streaks(uuid) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.get_user_streaks(uuid) TO authenticated;
