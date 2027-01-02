-- Rollback for 20270102211000. Restores the SELECT policy from 20261012210000 exactly. No row is touched.
-- It reopens every profile row to every signed-in user.
DROP POLICY "Users can view own and related profiles" ON public.user_profiles;
CREATE POLICY "Signed-in users can view profiles" ON public.user_profiles
  FOR SELECT TO authenticated USING ((SELECT auth.uid()) IS NOT NULL);
