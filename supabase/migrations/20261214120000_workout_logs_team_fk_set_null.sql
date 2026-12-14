-- Let a buddy team be deleted when its members have workout history. NOT APPLIED: the owner applies it (CLAUDE.md,
-- Migrations). Rollback: dev/rollback_20261214120000.sql. Test: dev/chat/team_delete_fk_test.sql.
-- Before: workout_logs_team_id_fkey had no delete rule, so remove_friend's DELETE FROM buddy_teams raised 23503 for
-- any pair with a workout_logs row on their team. remove_friend and block_buddy (which calls it) then rolled back
-- whole: the buddy stayed and no block was written. Live, 2026-12-14: 8 of 13 accepted pairs.
-- After: deleting the team clears workout_logs.team_id and keeps the row, as workout_logs_buddy_id_fkey does.
-- Only this key changes. Every other foreign key into the tables remove_friend deletes from already cascades or sets
-- NULL. team_id is nullable and indexed (idx_workout_logs_team_id), and nothing filters or joins on it.
-- No function, grant, policy or trigger changes. The clearing UPDATE runs after the team_streaks locks (L2) and is a
-- log row write (L5), so the credit lock order holds. The ALTER briefly locks workout_logs and buddy_teams.
SET LOCAL lock_timeout = '3s';
ALTER TABLE public.workout_logs
  DROP CONSTRAINT workout_logs_team_id_fkey,
  ADD CONSTRAINT workout_logs_team_id_fkey
    FOREIGN KEY (team_id) REFERENCES public.buddy_teams(id) ON DELETE SET NULL;
