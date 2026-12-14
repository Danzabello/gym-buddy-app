-- Close direct client writes to break_day_usage. NOT APPLIED: the owner applies it (CLAUDE.md, Migrations).
-- Before: a client could cancel its own break after the day had counted. The day stayed counted and the weekly
-- allowance came back, so one break could cover every day. No app code makes this call since b99b0b2 (2026-10-02).
-- After: rows change only through declare_break_day, and a check-in still cancels that day's break (_credit_checkin,
-- which runs as the owner). Reads are unchanged.
-- Rollback: GRANT INSERT, UPDATE ON public.break_day_usage TO authenticated; and re-create the policy as
-- FOR UPDATE USING ((SELECT auth.uid()) = user_id)
-- WITH CHECK ((SELECT auth.uid()) = user_id AND cancelled_at IS NOT NULL).
REVOKE INSERT, UPDATE, DELETE ON public.break_day_usage FROM anon, authenticated;
DROP POLICY "Users can cancel their own break days" ON public.break_day_usage;
