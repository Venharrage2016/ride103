-- 1. Ensure Messenger-style columns exist in chat_participants
ALTER TABLE public.chat_participants
ADD COLUMN IF NOT EXISTS is_muted BOOLEAN DEFAULT FALSE,
ADD COLUMN IF NOT EXISTS is_archived BOOLEAN DEFAULT FALSE,
ADD COLUMN IF NOT EXISTS is_pinned BOOLEAN DEFAULT FALSE,
ADD COLUMN IF NOT EXISTS nickname TEXT;

-- 2. Update RLS to allow participants to update settings in their rooms
-- This allows you to set nicknames for yourself OR others in the same chat.
DROP POLICY IF EXISTS "chat_participants_update_policy" ON public.chat_participants;
CREATE POLICY "chat_participants_update_policy"
ON public.chat_participants
FOR UPDATE
TO authenticated
USING (public.is_room_participant(room_id))
WITH CHECK (public.is_room_participant(room_id));

-- 3. Room Customization (Optional: Theme/Icon)
ALTER TABLE public.chat_rooms
ADD COLUMN IF NOT EXISTS theme_color TEXT,
ADD COLUMN IF NOT EXISTS icon_url TEXT;

DROP POLICY IF EXISTS "chat_rooms_update_policy" ON public.chat_rooms;
CREATE POLICY "chat_rooms_update_policy"
ON public.chat_rooms
FOR UPDATE
TO authenticated
USING (public.is_room_participant(id));

-- 4. Blocked Users Table
CREATE TABLE IF NOT EXISTS public.blocked_users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    blocker_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    blocked_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ DEFAULT now(),
    UNIQUE(blocker_id, blocked_id)
);

ALTER TABLE public.blocked_users ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can manage their own blocks" ON public.blocked_users;
CREATE POLICY "Users can manage their own blocks"
ON public.blocked_users
FOR ALL
TO authenticated
USING (auth.uid() = blocker_id)
WITH CHECK (auth.uid() = blocker_id);

-- Ensure helper function is accessible
GRANT EXECUTE ON FUNCTION public.is_room_participant(uuid) TO authenticated;
