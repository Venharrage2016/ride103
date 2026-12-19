-- ============================================================
-- RIDEWISE: CONSOLIDATED CHAT RLS & DELETION FIX
-- Resolves recursion and implements Chat Hiding (Delete for Me)
-- ============================================================

BEGIN;

-- 1. FIX RECURSION: Redefine the check function to bypass RLS internally
-- This is the single most important fix for "Chat list not showing"
CREATE OR REPLACE FUNCTION public.is_room_participant(p_room_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = 'public'
SET row_security = off
AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM public.chat_participants
        WHERE room_id = p_room_id
        AND user_id = auth.uid()
    );
END;
$$;

-- 2. CREATE HIDDEN CHATS TABLE
CREATE TABLE IF NOT EXISTS public.hidden_chats (
    room_id UUID REFERENCES public.chat_rooms(id) ON DELETE CASCADE,
    user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
    hidden_at TIMESTAMPTZ DEFAULT NOW(),
    PRIMARY KEY (room_id, user_id)
);

ALTER TABLE public.hidden_chats ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users can manage their own hidden chats" ON public.hidden_chats;
CREATE POLICY "Users can manage their own hidden chats"
    ON public.hidden_chats FOR ALL TO authenticated
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

-- 3. RPC to hide a chat
CREATE OR REPLACE FUNCTION public.delete_chat_for_me(p_room_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    INSERT INTO public.hidden_chats (room_id, user_id)
    VALUES (p_room_id, auth.uid())
    ON CONFLICT (room_id, user_id) DO UPDATE
    SET hidden_at = NOW();

    -- Optional: mark existing messages as deleted for me
    INSERT INTO public.message_deletions (message_id, user_id)
    SELECT id, auth.uid()
    FROM public.messages
    WHERE room_id = p_room_id
    ON CONFLICT DO NOTHING;
END;
$$;

-- 4. RPC to restore a chat
CREATE OR REPLACE FUNCTION public.restore_chat_for_me(p_room_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    DELETE FROM public.hidden_chats
    WHERE room_id = p_room_id AND user_id = auth.uid();
END;
$$;

-- 5. UPDATE CHAT ROOMS POLICY
-- Ensures hidden chats are not returned in queries
DROP POLICY IF EXISTS "chat_rooms_select_policy" ON public.chat_rooms;
CREATE POLICY "chat_rooms_select_policy" ON public.chat_rooms
FOR SELECT TO authenticated
USING (
    public.is_room_participant(id)
    AND NOT EXISTS (
        SELECT 1 FROM public.hidden_chats
        WHERE room_id = public.chat_rooms.id AND user_id = auth.uid()
    )
);

-- 6. UPDATE CHAT PARTICIPANTS POLICY
-- Crucial for SupabaseChatService._fetchInitialRooms to work correctly
DROP POLICY IF EXISTS "chat_participants_select_self" ON public.chat_participants;
CREATE POLICY "chat_participants_select_self" ON public.chat_participants
FOR SELECT TO authenticated
USING (
    auth.uid() = user_id
    AND NOT EXISTS (
        SELECT 1 FROM public.hidden_chats
        WHERE room_id = public.chat_participants.room_id AND user_id = auth.uid()
    )
);

DROP POLICY IF EXISTS "chat_participants_select_others" ON public.chat_participants;
CREATE POLICY "chat_participants_select_others" ON public.chat_participants
FOR SELECT TO authenticated
USING (
    public.is_room_participant(room_id)
);

-- 7. Trigger to automatically unhide chat when a new message arrives
CREATE OR REPLACE FUNCTION public.unhide_chat_on_new_message()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    DELETE FROM public.hidden_chats
    WHERE room_id = NEW.room_id;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_unhide_chat_on_new_message ON public.messages;
CREATE TRIGGER trg_unhide_chat_on_new_message
AFTER INSERT ON public.messages
FOR EACH ROW
EXECUTE FUNCTION public.unhide_chat_on_new_message();

GRANT EXECUTE ON FUNCTION public.delete_chat_for_me(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.restore_chat_for_me(UUID) TO authenticated;

-- 8. GRANT PERMISSIONS ON TABLE
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.hidden_chats TO authenticated;

COMMIT;
