-- ============================================================
-- FINAL CHAT CONNECTION & RECOVERY MIGRATION (V4 - UNSENT)
-- Safe to rerun - Aligned with project's robust RLS
-- ============================================================

BEGIN;

-- 1. Ensure the "Delete for Me" table exists
CREATE TABLE IF NOT EXISTS public.message_deletions (
    message_id UUID REFERENCES public.messages(id) ON DELETE CASCADE,
    user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
    deleted_at TIMESTAMPTZ DEFAULT NOW(),
    PRIMARY KEY (message_id, user_id)
);

-- 2. Fix Message Type Constraints (Allow all types including 'system')
ALTER TABLE public.messages DROP CONSTRAINT IF EXISTS messages_message_type_check;
ALTER TABLE public.messages ADD CONSTRAINT messages_message_type_check
CHECK (message_type IN ('text', 'image', 'video', 'file', 'like', 'system'));

-- 3. Ensure Unsent column exists (replaces is_deleted_everyone)
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS is_unsent BOOLEAN DEFAULT FALSE;

-- 4. CLEAN UP ALL POTENTIALLY CONFLICTING POLICIES
-- Rooms
DROP POLICY IF EXISTS "chat_rooms_select_policy" ON public.chat_rooms;
DROP POLICY IF EXISTS "connect_rooms_policy" ON public.chat_rooms;
DROP POLICY IF EXISTS "Participants can view their rooms" ON public.chat_rooms;

-- Participants
DROP POLICY IF EXISTS "chat_participants_select_policy" ON public.chat_participants;
DROP POLICY IF EXISTS "Users can view their own participation" ON public.chat_participants;
DROP POLICY IF EXISTS "Users can view other participants in their rooms" ON public.chat_participants;

-- Messages
DROP POLICY IF EXISTS "messages_select_policy" ON public.messages;
DROP POLICY IF EXISTS "connect_messages_policy" ON public.messages;
DROP POLICY IF EXISTS "Users can view messages in their rooms" ON public.messages;
DROP POLICY IF EXISTS "messages_insert_policy" ON public.messages;
DROP POLICY IF EXISTS "messages_update_policy" ON public.messages;

-- 5. APPLY ROBUST POLICIES (Using project's is_room_participant function)

-- PARTICIPANTS: Allows seeing yourself and others in your rooms
CREATE POLICY "chat_participants_select_policy"
ON public.chat_participants FOR SELECT TO authenticated
USING (
  auth.uid() = user_id
  OR
  public.is_room_participant(room_id)
);

-- ROOMS: Allows seeing rooms you are in
CREATE POLICY "chat_rooms_select_policy"
ON public.chat_rooms FOR SELECT TO authenticated
USING (public.is_room_participant(id));

-- MESSAGES: Allows seeing history (respects "Delete for Me" and "Unsent")
CREATE POLICY "messages_select_policy"
ON public.messages FOR SELECT TO authenticated
USING (
  public.is_room_participant(room_id)
  AND NOT EXISTS (
    SELECT 1 FROM public.message_deletions
    WHERE message_id = public.messages.id AND user_id = auth.uid()
  )
);

-- 6. INSERT/UPDATE POLICIES
CREATE POLICY "messages_insert_policy"
ON public.messages FOR INSERT TO authenticated
WITH CHECK (
  auth.uid() = sender_id
  AND public.is_room_participant(room_id)
);

CREATE POLICY "messages_update_policy"
ON public.messages FOR UPDATE TO authenticated
USING (public.is_room_participant(room_id));

-- 7. DELETIONS POLICY
ALTER TABLE public.message_deletions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "manage_my_deletions" ON public.message_deletions;
CREATE POLICY "manage_my_deletions"
ON public.message_deletions FOR ALL TO authenticated
USING (auth.uid() = user_id);

COMMIT;