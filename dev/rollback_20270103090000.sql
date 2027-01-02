DROP TRIGGER IF EXISTS exclude_ended_friendship ON public.friendships;
DROP FUNCTION IF EXISTS public._exclude_ended_friendship();
DROP TRIGGER IF EXISTS keep_signup_age ON public.user_profiles;
DROP FUNCTION IF EXISTS public._keep_signup_age();
DROP TABLE IF EXISTS public.buddy_suggestion_exclusions;  -- loses every recorded removal and hide
