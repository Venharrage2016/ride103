
-- ============================================================
-- RIDEWISE: IDENTITY-AWARE CHAT DELETE
-- Ensures that when a user deletes a chat, it is removed for all
-- profiles associated with their email, preventing the "Identity Repair"
-- from bringing it back on restart.
-- ============================================================

CREATE OR REPLACE FUNCTION public.delete_chat_for_user(p_room_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER -- Bypasses RLS to ensure all identity records are cleared
SET search_path = public
AS $$
DECLARE
    v_user_id uuid := auth.uid();
    v_email text;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Not authenticated';
    END IF;

    -- Get the email of the current user
    SELECT email INTO v_email FROM public.profiles WHERE id = v_user_id;

    IF v_email IS NULL THEN
        -- Fallback to just deleting the current user's record if no profile exists
        DELETE FROM public.chat_participants
        WHERE room_id = p_room_id AND user_id = v_user_id;
    ELSE
        -- Delete participation for ALL profiles sharing this email in this room
        DELETE FROM public.chat_participants
        WHERE room_id = p_room_id
          AND user_id IN (
              SELECT id FROM public.profiles WHERE email = v_email
          );
    END IF;
END;
$$;

GRANT EXECUTE ON FUNCTION public.delete_chat_for_user(uuid) TO authenticated;
