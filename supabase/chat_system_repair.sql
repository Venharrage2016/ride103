-- ============================================================
-- RIDEWISE MESSENGER: ULTIMATE SYSTEM REPAIR & RECOVERY
-- Fixes visibility, ID mismatches, and RLS recursion
-- ============================================================

BEGIN;

-- 1. ROBUST RECURSION FIX (SECURITY DEFINER PLPGSQL)
-- Using PLPGSQL is more reliable for preventing recursion than pure SQL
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

-- 2. ENSURE DATA INTEGRITY (Fix NULLs that hide chats)
ALTER TABLE public.chat_participants
  ALTER COLUMN is_muted SET DEFAULT false,
  ALTER COLUMN is_archived SET DEFAULT false,
  ALTER COLUMN is_pinned SET DEFAULT false;

UPDATE public.chat_participants SET is_muted = false WHERE is_muted IS NULL;
UPDATE public.chat_participants SET is_archived = false WHERE is_archived IS NULL;
UPDATE public.chat_participants SET is_pinned = false WHERE is_pinned IS NULL;

-- 3. REFRESH RLS POLICIES
-- PARTICIPANTS: Broad select to allow fetching metadata of people you chat with
DROP POLICY IF EXISTS "chat_participants_select_policy" ON public.chat_participants;
CREATE POLICY "chat_participants_select_policy"
ON public.chat_participants FOR SELECT TO authenticated
USING (true);

-- ROOMS: Securely check if the user is a member
DROP POLICY IF EXISTS "chat_rooms_select_policy" ON public.chat_rooms;
CREATE POLICY "chat_rooms_select_policy"
ON public.chat_rooms FOR SELECT TO authenticated
USING (public.is_room_participant(id));

-- MESSAGES: Visibility check
DROP POLICY IF EXISTS "messages_select_policy" ON public.messages;
CREATE POLICY "messages_select_policy"
ON public.messages FOR SELECT TO authenticated
USING (public.is_room_participant(room_id));

-- 4. ENSURE PROFILES ARE VISIBLE (Crucial for showing names/avatars)
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public profiles are viewable by everyone" ON public.profiles;
CREATE POLICY "Public profiles are viewable by everyone"
ON public.profiles FOR SELECT TO authenticated
USING (true);

-- 5. REALTIME ENABLEMENT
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

-- DIAGNOSTIC CHECK (Run this separately to verify your IDs)
-- SELECT auth.uid() as current_auth_id, count(*) as participant_records
-- FROM public.chat_participants WHERE user_id = auth.uid();
