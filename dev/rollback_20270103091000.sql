DROP FUNCTION IF EXISTS public.recommended_buddies();
DROP FUNCTION IF EXISTS public.hide_recommended_buddy(uuid);
DROP FUNCTION IF EXISTS public._suggestion_group(integer, timestamptz);
DROP TABLE IF EXISTS public.buddy_suggestion_attempts;
ALTER TABLE public.user_profiles DROP COLUMN IF EXISTS suggest_me;  -- loses every saved choice
