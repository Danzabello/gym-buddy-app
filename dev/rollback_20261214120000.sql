-- Rollback for 20261214120000_workout_logs_team_fk_set_null.sql: puts workout_logs_team_id_fkey back as it was on live
-- 2026-12-14, with no delete rule. Safe to run twice.
-- NOT undone: team links already cleared do not come back. A workout_logs row whose team was deleted while the
-- migration was live keeps team_id NULL, because the team no longer exists and its id is stored nowhere else.
-- After it runs, removing or blocking a buddy fails again (23503) for any pair with workout history on their team.
-- After running it: supabase migration repair --status reverted is NOT the next step (CLAUDE.md: never revert
-- existing versions); ask the owner how the history should record it.
SET LOCAL lock_timeout = '3s';
ALTER TABLE public.workout_logs
  DROP CONSTRAINT IF EXISTS workout_logs_team_id_fkey,
  ADD CONSTRAINT workout_logs_team_id_fkey
    FOREIGN KEY (team_id) REFERENCES public.buddy_teams(id);
