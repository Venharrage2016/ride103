-- ============================================================
-- RIDEWISE MESSENGER: THEMES & BLOCKING SUPPORT
-- ============================================================

BEGIN;

-- 1. ADD THEME & EMOJI SUPPORT TO ROOMS
ALTER TABLE public.chat_rooms
ADD COLUMN IF NOT EXISTS theme_color TEXT DEFAULT '#184938',
ADD COLUMN IF NOT EXISTS default_emoji TEXT DEFAULT '👍';

-- 2. CREATE BLOCKED USERS TABLE
CREATE TABLE IF NOT EXISTS public.blocked_users (
    blocker_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
    blocked_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    PRIMARY KEY (blocker_id, blocked_id)
);

-- 3. ENABLE RLS ON BLOCKED USERS
ALTER TABLE public.blocked_users ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view their own blocks" ON public.blocked_users;
CREATE POLICY "Users can view their own blocks"
ON public.blocked_users FOR SELECT
TO authenticated
USING (auth.uid() = blocker_id);

DROP POLICY IF EXISTS "Users can block others" ON public.blocked_users;
CREATE POLICY "Users can block others"
ON public.blocked_users FOR INSERT
TO authenticated
WITH CHECK (auth.uid() = blocker_id);

DROP POLICY IF EXISTS "Users can unblock others" ON public.blocked_users;
CREATE POLICY "Users can unblock others"
ON public.blocked_users FOR DELETE
TO authenticated
USING (auth.uid() = blocker_id);

-- 4. REALTIME FOR THEMES
ALTER TABLE public.chat_rooms REPLICA IDENTITY FULL;

COMMIT;
