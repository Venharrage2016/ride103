-- ============================================================
-- RIDEWISE MESSENGER: IDENTITY REPAIR RPC
-- Allows the app to "claim" chat records if the user ID changed
-- ============================================================

CREATE OR REPLACE FUNCTION public.repair_chat_identity_by_email(p_new_id uuid, p_email text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER -- Bypasses RLS to perform the migration
SET search_path = public
AS $$
BEGIN
    -- 1. Find participants who belong to profiles with this email but different IDs
    -- and update them to the current ID.
    UPDATE public.chat_participants
    SET user_id = p_new_id
    WHERE user_id IN (
        SELECT id FROM public.profiles
        WHERE email = p_email AND id != p_new_id
    );

    -- 2. Update community membership
    UPDATE public.community_members
    SET user_id = p_new_id
    WHERE user_id IN (
        SELECT id FROM public.profiles
        WHERE email = p_email AND id != p_new_id
    )
    ON CONFLICT (community_id, user_id) DO NOTHING;

    -- 3. Update community requests
    UPDATE public.community_requests
    SET user_id = p_new_id
    WHERE user_id IN (
        SELECT id FROM public.profiles
        WHERE email = p_email AND id != p_new_id
    )
    ON CONFLICT (community_id, user_id) DO NOTHING;

    -- 4. If the user had a profile with the old ID, we can also migrate messages
    UPDATE public.messages
    SET sender_id = p_new_id
    WHERE sender_id IN (
        SELECT id FROM public.profiles
        WHERE email = p_email AND id != p_new_id
    );

    -- 5. Cleanup: Delete duplicate records if the same email has multiple IDs
    -- This ensures the old IDs don't conflict in the future
    DELETE FROM public.community_members
    WHERE user_id IN (
        SELECT id FROM public.profiles
        WHERE email = p_email AND id != p_new_id
    );

    DELETE FROM public.chat_participants
    WHERE user_id IN (
        SELECT id FROM public.profiles
        WHERE email = p_email AND id != p_new_id
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.repair_chat_identity_by_email(uuid, text) TO authenticated;
