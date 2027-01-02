-- Who must never be suggested to whom. user_id is never shown other_id. No client reads or writes it.
CREATE TABLE public.buddy_suggestion_exclusions (
  user_id    uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  other_id   uuid NOT NULL REFERENCES public.user_profiles(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, other_id),
  CHECK (user_id <> other_id)
);
CREATE INDEX idx_buddy_suggestion_exclusions_other ON public.buddy_suggestion_exclusions (other_id);
ALTER TABLE public.buddy_suggestion_exclusions ENABLE ROW LEVEL SECURITY;  -- and no policy: clients get nothing
REVOKE ALL ON public.buddy_suggestion_exclusions FROM PUBLIC, anon, authenticated;

-- Every way a buddy row goes: remove_friend, block_buddy, a decline (the app deletes the row itself).
CREATE FUNCTION public._exclude_ended_friendship() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  INSERT INTO buddy_suggestion_exclusions (user_id, other_id)
  VALUES (OLD.user_id, OLD.friend_id), (OLD.friend_id, OLD.user_id)
  ON CONFLICT DO NOTHING;
  RETURN NULL;
EXCEPTION WHEN foreign_key_violation THEN
  RETURN NULL;  -- the row goes because an account is being deleted: nothing to keep
END $$;
REVOKE EXECUTE ON FUNCTION public._exclude_ended_friendship() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER exclude_ended_friendship AFTER DELETE ON public.friendships
  FOR EACH ROW EXECUTE FUNCTION public._exclude_ended_friendship();

-- The age given at sign-up stays once setup is finished, and setup stays finished.
CREATE FUNCTION public._keep_signup_age() RETURNS trigger
LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  NEW.age := OLD.age;
  NEW.onboarding_completed := true;
  RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION public._keep_signup_age() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER keep_signup_age BEFORE UPDATE ON public.user_profiles
  FOR EACH ROW WHEN (OLD.onboarding_completed AND CURRENT_USER = 'authenticated'::name
    AND (NEW.age IS DISTINCT FROM OLD.age OR NEW.onboarding_completed IS DISTINCT FROM true))
  EXECUTE FUNCTION public._keep_signup_age();

-- What can still be seen of removals before this: workouts between two people who are not buddies now.
INSERT INTO public.buddy_suggestion_exclusions (user_id, other_id)
SELECT DISTINCT p.a, p.b
FROM public.workouts w
CROSS JOIN LATERAL (VALUES (w.user_id, w.buddy_id), (w.buddy_id, w.user_id)) p(a, b)
JOIN public.user_profiles ua ON ua.id = p.a AND ua.is_bot IS NOT TRUE
JOIN public.user_profiles ub ON ub.id = p.b AND ub.is_bot IS NOT TRUE
WHERE p.a <> p.b
  AND NOT EXISTS (SELECT 1 FROM public.friendships f
                  WHERE (f.user_id = p.a AND f.friend_id = p.b) OR (f.user_id = p.b AND f.friend_id = p.a))
ON CONFLICT DO NOTHING;
