-- 20270102211000_profile_rows_related_only: a signed-in user reads their own profile row and the rows of people they
-- have a relationship with. Columns are unchanged (the 20261012210000 allowlist). Not a credit path.
-- Apply after 20270102210000 and after the app build that calls is_username_available.
-- Left out on purpose: requests I sent (no screen reads them, and anyone can send one to any id) and
-- workout_logs.buddy_id (the client can write any id into it).
-- Rollback: dev/rollback_20270102211000.sql
DROP POLICY "Signed-in users can view profiles" ON public.user_profiles;

CREATE POLICY "Users can view own and related profiles" ON public.user_profiles
  FOR SELECT TO authenticated USING (
    id = (SELECT auth.uid())
    -- buddies, either direction
    OR id IN (SELECT f.friend_id FROM friendships f
              WHERE f.user_id = (SELECT auth.uid()) AND f.status = 'accepted')
    -- buddies, and people whose request is waiting for my answer
    OR id IN (SELECT f.user_id FROM friendships f
              WHERE f.friend_id = (SELECT auth.uid()) AND f.status IN ('accepted', 'pending'))
    -- teammates; this is what shows Coach Max
    OR id IN (SELECT tm.user_id FROM team_members tm
              WHERE tm.team_id IN (SELECT get_user_team_ids()))
    -- workout history, also with a buddy removed since
    OR id IN (SELECT w.buddy_id FROM workouts w
              WHERE w.user_id = (SELECT auth.uid()) AND w.status = 'completed')
    OR id IN (SELECT w.user_id FROM workouts w
              WHERE w.buddy_id = (SELECT auth.uid()) AND w.status = 'completed')
    -- my block list, so Settings can name them and offer Unblock
    OR id IN (SELECT b.blocked_id FROM chat_blocks b
              WHERE b.blocker_id = (SELECT auth.uid()))
    -- who sent the notifications in my bell (rows are written by the server only, kept about 8 days)
    OR id IN (SELECT n.sender_id FROM notification_inbox n
              WHERE n.user_id = (SELECT auth.uid()))
  );
