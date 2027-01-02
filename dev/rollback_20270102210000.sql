-- Rollback for 20270102210000. Run rollback_20270102211000 first if that is live. No row is touched.
-- An app build that calls is_username_available then shows "Error checking username" and cannot pass step 4.
DROP FUNCTION public.is_username_available(text);
ALTER TABLE public.user_profiles DROP CONSTRAINT user_profiles_username_lowercase;
