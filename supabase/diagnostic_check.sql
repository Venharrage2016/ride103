-- ============================================================
-- RIDEWISE MESSENGER: DIAGNOSTIC SCRIPT
-- RUN THIS IN SUPABASE SQL EDITOR TO FIND THE DISCONNECT
-- ============================================================

-- 1. Check total number of participants in the system
SELECT 'Total Participants' as label, count(*) as value FROM public.chat_participants;

-- 2. Check total number of rooms
SELECT 'Total Rooms' as label, count(*) as value FROM public.chat_rooms;

-- 3. Check if there are any participants that DON'T match a profile
SELECT 'Orphaned Participants' as label, count(*) as value
FROM public.chat_participants p
LEFT JOIN public.profiles pr ON p.user_id = pr.id
WHERE pr.id IS NULL;

-- 4. Check the current user's profile ID vs Auth ID
SELECT
    auth.uid() as current_auth_uid,
    (SELECT id FROM public.profiles WHERE id = auth.uid()) as profile_exists_id;

-- 5. Look at a sample of the participants table to see what IDs are actually there
SELECT room_id, user_id, nickname FROM public.chat_participants LIMIT 10;

-- 6. Check RLS status
SELECT tablename, rowsecurity FROM pg_tables WHERE schemaname = 'public' AND tablename IN ('chat_rooms', 'chat_participants', 'messages');
