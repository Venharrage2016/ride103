
-- ============================================================
-- RIDEWISE: COMMUNITY CHAT AUTO-CREATION FIX (V2)
-- Ensures that add_user_to_community_chat creates the room
-- if it doesn't already exist and returns the room ID.
-- ============================================================

CREATE OR REPLACE FUNCTION public.add_user_to_community_chat(
    p_community_id UUID,
    p_user_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_room_id UUID;
    v_community_name TEXT;
BEGIN
    -- 1. Only allow if the user is actually a member of the community
    IF NOT EXISTS (
        SELECT 1 FROM public.community_members
        WHERE community_id = p_community_id AND user_id = p_user_id
    ) THEN
        RAISE EXCEPTION 'User is not a member of this community';
    END IF;

    -- 2. Find the chat room for this community
    SELECT id INTO v_room_id
    FROM public.chat_rooms
    WHERE community_id = p_community_id
    LIMIT 1;

    -- 3. If no room exists, create it on the fly
    IF v_room_id IS NULL THEN
        SELECT name INTO v_community_name FROM public.communities WHERE id = p_community_id;

        IF v_community_name IS NULL THEN
            v_community_name := 'Community Chat';
        END IF;

        INSERT INTO public.chat_rooms (name, is_group, created_by, community_id)
        VALUES (v_community_name, TRUE, p_user_id, p_community_id)
        RETURNING id INTO v_room_id;
    END IF;

    -- 4. Add the user to the room as a participant
    INSERT INTO public.chat_participants (room_id, user_id, is_muted, is_archived, is_pinned)
    VALUES (v_room_id, p_user_id, false, false, false)
    ON CONFLICT (room_id, user_id) DO NOTHING;

    RETURN v_room_id;
END;
$$;

-- Helper to check participation by community ID
CREATE OR REPLACE FUNCTION public.is_chat_participant_by_community(
    p_community_id UUID,
    p_user_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1
        FROM public.chat_participants cp
        JOIN public.chat_rooms cr ON cp.room_id = cr.id
        WHERE cr.community_id = p_community_id
        AND cp.user_id = p_user_id
    );
END;
$$;

GRANT EXECUTE ON FUNCTION public.is_chat_participant_by_community(UUID, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.add_user_to_community_chat(UUID, UUID) TO authenticated;

-- ============================================================
-- TRIGGER: LEAVE CHAT WHEN LEAVING COMMUNITY
-- Ensures that any time a user is removed from community_members,
-- they are also removed from the associated chat room.
-- ============================================================

CREATE OR REPLACE FUNCTION public.on_community_member_removed()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    -- Remove the user from any chat rooms associated with this community
    DELETE FROM public.chat_participants
    WHERE user_id = OLD.user_id
    AND room_id IN (
        SELECT id FROM public.chat_rooms WHERE community_id = OLD.community_id
    );

    -- Also clean up any community requests for this user/community pair
    DELETE FROM public.community_requests
    WHERE user_id = OLD.user_id
    AND community_id = OLD.community_id;

    RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_on_community_member_removed ON public.community_members;
CREATE TRIGGER trg_on_community_member_removed
AFTER DELETE ON public.community_members
FOR EACH ROW
EXECUTE FUNCTION public.on_community_member_removed();
