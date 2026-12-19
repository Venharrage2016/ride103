
-- ============================================================
-- RIDEWISE: IDENTITY-AWARE COMMUNITY LEAVE
-- Ensures that when a user leaves a community, they are removed
-- from community_members, chat_participants, AND community_requests
-- for ALL profiles sharing their email.
-- ============================================================

CREATE OR REPLACE FUNCTION public.leave_community_for_user(p_community_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_email text;
    v_room_id uuid;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

    -- Get the email of the current user
    SELECT email INTO v_email FROM public.profiles WHERE id = v_user_id;

    -- Find the associated chat room for this community
    SELECT id INTO v_room_id FROM public.chat_rooms WHERE community_id = p_community_id LIMIT 1;

    IF v_email IS NULL THEN
        -- Fallback: just delete the current user's records
        DELETE FROM public.community_members
        WHERE community_id = p_community_id AND user_id = v_user_id;

        DELETE FROM public.community_requests
        WHERE community_id = p_community_id AND user_id = v_user_id;

        IF v_room_id IS NOT NULL THEN
            DELETE FROM public.chat_participants
            WHERE room_id = v_room_id AND user_id = v_user_id;
        END IF;
    ELSE
        -- 1. Remove all profiles with this email from community_members
        DELETE FROM public.community_members
        WHERE community_id = p_community_id
          AND user_id IN (
              SELECT id FROM public.profiles WHERE email = v_email
          );

        -- 2. Clean up any pending or past requests for these profiles
        DELETE FROM public.community_requests
        WHERE community_id = p_community_id
          AND user_id IN (
              SELECT id FROM public.profiles WHERE email = v_email
          );

        -- 3. Remove all profiles with this email from chat_participants of the linked room
        IF v_room_id IS NOT NULL THEN
            DELETE FROM public.chat_participants
            WHERE room_id = v_room_id
              AND user_id IN (
                  SELECT id FROM public.profiles WHERE email = v_email
              );
        END IF;
    END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION public.leave_community_for_user(uuid) TO authenticated;
