-- ============================================================
-- COMPLETE CHAT & UNSEND FIX
-- Run this to fix Room Visibility, Message Saving, and Unsend
-- ============================================================

BEGIN;

-- 1. RE-DEFINE THE SECURITY FUNCTION (Ensures 1-argument calls work)
CREATE OR REPLACE FUNCTION public.is_room_participant(p_room_id uuid, p_user_id uuid DEFAULT auth.uid())
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = 'public'
STABLE
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.chat_participants
    WHERE room_id = p_room_id AND user_id = p_user_id
  );
$$;

-- 2. Create the Deletion table (for "Delete for Me")
CREATE TABLE IF NOT EXISTS public.message_deletions (
    message_id UUID REFERENCES public.messages(id) ON DELETE CASCADE,
    user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
    deleted_at TIMESTAMPTZ DEFAULT NOW(),
    PRIMARY KEY (message_id, user_id)
);

ALTER TABLE public.message_deletions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users can manage their own message deletions" ON public.message_deletions;
CREATE POLICY "Users can manage their own message deletions"
    ON public.message_deletions FOR ALL TO authenticated
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

-- 3. Fix Message Types & Add Unsend Column
ALTER TABLE public.messages DROP CONSTRAINT IF EXISTS messages_message_type_check;
ALTER TABLE public.messages ADD CONSTRAINT messages_message_type_check
CHECK (message_type IN ('text', 'image', 'video', 'file', 'like', 'system'));

ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS is_unsent BOOLEAN DEFAULT FALSE;

-- 4. CLEAN UP ALL OLD POLICIES
DROP POLICY IF EXISTS "chat_rooms_select_policy" ON public.chat_rooms;
DROP POLICY IF EXISTS "chat_participants_select_policy" ON public.chat_participants;
DROP POLICY IF EXISTS "messages_select_policy" ON public.messages;
DROP POLICY IF EXISTS "messages_insert_policy" ON public.messages;
DROP POLICY IF EXISTS "messages_update_policy" ON public.messages;
DROP POLICY IF EXISTS "Users can view messages in their rooms" ON public.messages;

-- 5. ROOM & PARTICIPANT POLICIES (Restores visibility)
CREATE POLICY "chat_rooms_select_policy" ON public.chat_rooms
FOR SELECT TO authenticated USING (public.is_room_participant(id));

CREATE POLICY "chat_participants_select_policy" ON public.chat_participants
FOR SELECT TO authenticated USING (public.is_room_participant(room_id));

-- 6. MESSAGE POLICIES (Fixes Saving & Showing)
-- SELECT: Show if participant AND not deleted for me
CREATE POLICY "messages_select_policy" ON public.messages
FOR SELECT TO authenticated
USING (
  public.is_room_participant(room_id)
  AND NOT EXISTS (
    SELECT 1 FROM public.message_deletions
    WHERE message_id = public.messages.id AND user_id = auth.uid()
  )
);

-- INSERT: Crucial for saving new messages
CREATE POLICY "messages_insert_policy" ON public.messages
FOR INSERT TO authenticated
WITH CHECK (
  auth.uid() = sender_id
  AND public.is_room_participant(room_id)
);

-- UPDATE: For Unsend and Read Status
CREATE POLICY "messages_update_policy" ON public.messages
FOR UPDATE TO authenticated
USING (public.is_room_participant(room_id));

-- 7. GRANT PERMISSIONS
GRANT EXECUTE ON FUNCTION public.is_room_participant(uuid, uuid) TO authenticated;

COMMIT;
