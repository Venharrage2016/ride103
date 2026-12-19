-- ==========================================
-- RIDEWISE CHAT MASTER FIX (MESSENGER STYLE)
-- ==========================================

BEGIN;

-- 1. FIX RECURSIVE SECURITY FUNCTION
CREATE OR REPLACE FUNCTION public.is_room_participant(p_room_id uuid)
RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path = 'public' STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.chat_participants
    WHERE room_id = p_room_id AND user_id = auth.uid()
  );
$$;

-- 2. TABLE STRUCTURES
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS is_unsent BOOLEAN DEFAULT FALSE;

CREATE TABLE IF NOT EXISTS public.message_deletions (
    message_id UUID REFERENCES public.messages(id) ON DELETE CASCADE,
    user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
    deleted_at TIMESTAMPTZ DEFAULT NOW(),
    PRIMARY KEY (message_id, user_id)
);

-- 3. REALTIME CONFIGURATION (Full Identity is required to see Unsend updates)
ALTER TABLE public.messages REPLICA IDENTITY FULL;
ALTER TABLE public.chat_rooms REPLICA IDENTITY FULL;
ALTER TABLE public.chat_participants REPLICA IDENTITY FULL;

DROP PUBLICATION IF EXISTS supabase_realtime;
CREATE PUBLICATION supabase_realtime FOR TABLE
    public.messages,
    public.chat_rooms,
    public.chat_participants,
    public.profiles;

-- 4. RLS POLICIES (Visibility & Privacy)
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_participants ENABLE ROW LEVEL SECURITY;

-- MESSAGES: Hide if "Deleted for Me"
DROP POLICY IF EXISTS "messages_select_policy" ON public.messages;
CREATE POLICY "messages_select_policy" ON public.messages FOR SELECT TO authenticated
USING (
  public.is_room_participant(room_id)
  AND NOT EXISTS (
    SELECT 1 FROM public.message_deletions
    WHERE message_id = id AND user_id = auth.uid()
  )
);

DROP POLICY IF EXISTS "messages_insert_policy" ON public.messages;
CREATE POLICY "messages_insert_policy" ON public.messages FOR INSERT TO authenticated
WITH CHECK (auth.uid() = sender_id AND public.is_room_participant(room_id));

DROP POLICY IF EXISTS "messages_update_policy" ON public.messages;
CREATE POLICY "messages_update_policy" ON public.messages FOR UPDATE TO authenticated
USING (public.is_room_participant(room_id));

-- ROOMS & PARTICIPANTS
DROP POLICY IF EXISTS "chat_rooms_select_policy" ON public.chat_rooms;
CREATE POLICY "chat_rooms_select_policy" ON public.chat_rooms FOR SELECT TO authenticated
USING (public.is_room_participant(id));

DROP POLICY IF EXISTS "chat_participants_select_policy" ON public.chat_participants;
CREATE POLICY "chat_participants_select_policy" ON public.chat_participants FOR SELECT TO authenticated
USING (true);

COMMIT;
