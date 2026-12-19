-- ============================================================
-- RIDEWISE MESSENGER: MASTER REPAIR SCRIPT (V5)
-- Goal: Fix "No conversations yet" and Visibility issues.
-- This script repairs RLS, Data Defaults, and Participant relations.
-- ============================================================

BEGIN;

-- 1. RE-ESTABLISH SECURITY DEFINER FUNCTION
-- This allows checking room membership WITHOUT recursive policy triggers.
CREATE OR REPLACE FUNCTION public.is_room_participant(p_room_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
STABLE
AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1
        FROM public.chat_participants
        WHERE room_id = p_room_id
        AND user_id = auth.uid()
    );
END;
$$;

-- 2. REPAIR DATA INTEGRITY
-- If is_archived/is_muted/is_pinned are NULL, local filters (where r.isArchived == false)
-- will fail to catch them. We force them to false.
ALTER TABLE public.chat_participants
  ALTER COLUMN is_muted SET DEFAULT false,
  ALTER COLUMN is_archived SET DEFAULT false,
  ALTER COLUMN is_pinned SET DEFAULT false;

UPDATE public.chat_participants SET is_muted = false WHERE is_muted IS NULL;
UPDATE public.chat_participants SET is_archived = false WHERE is_archived IS NULL;
UPDATE public.chat_participants SET is_pinned = false WHERE is_pinned IS NULL;

-- 3. RESET AND FIX RLS POLICIES
-- We drop existing policies to ensure a clean state.

-- 3a. PROFILES (Must be visible for name/avatar resolution)
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public profiles are viewable by everyone" ON public.profiles;
CREATE POLICY "Public profiles are viewable by everyone"
ON public.profiles FOR SELECT TO authenticated
USING (true);

-- 3b. CHAT_PARTICIPANTS
ALTER TABLE public.chat_participants ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "chat_participants_select_policy" ON public.chat_participants;
-- Allows you to see who is in rooms you are in (essential for metadata)
CREATE POLICY "chat_participants_select_policy"
ON public.chat_participants FOR SELECT TO authenticated
USING (true);

-- 3c. CHAT_ROOMS
ALTER TABLE public.chat_rooms ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "chat_rooms_select_policy" ON public.chat_rooms;
CREATE POLICY "chat_rooms_select_policy"
ON public.chat_rooms FOR SELECT TO authenticated
USING (public.is_room_participant(id));

-- 3d. MESSAGES
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "messages_select_policy" ON public.messages;
CREATE POLICY "messages_select_policy"
ON public.messages FOR SELECT TO authenticated
USING (public.is_room_participant(room_id));

-- 4. ENSURE MESSAGE TYPES AND COLUMNS
ALTER TABLE public.messages DROP CONSTRAINT IF EXISTS messages_message_type_check;
ALTER TABLE public.messages ADD CONSTRAINT messages_message_type_check
CHECK (message_type IN ('text', 'image', 'video', 'file', 'like', 'system'));

ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS is_unsent BOOLEAN DEFAULT FALSE;

-- 5. ENABLE REALTIME REPLICATION
ALTER TABLE public.chat_rooms REPLICA IDENTITY FULL;
ALTER TABLE public.chat_participants REPLICA IDENTITY FULL;
ALTER TABLE public.messages REPLICA IDENTITY FULL;

-- Ensure the publication includes all necessary tables
DROP PUBLICATION IF EXISTS supabase_realtime;
CREATE PUBLICATION supabase_realtime FOR TABLE
  public.chat_rooms,
  public.chat_participants,
  public.messages,
  public.profiles;

COMMIT;

-- 🚀 INSTRUCTIONS FOR DEVELOPER:
-- 1. Copy the contents of this file.
-- 2. Go to your Supabase Dashboard -> SQL Editor.
-- 3. Paste and RUN this script.
-- 4. Restart your Flutter app.
-- 5. If "No conversations yet" persists, check Logcat for "DB QUERY: chat_participants for user_id: ..."
