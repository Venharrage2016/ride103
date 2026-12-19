-- 1. Redefine the helper function using PLPGSQL to prevent inlining
-- SECURITY DEFINER ensures the function runs with owner privileges, bypassing RLS
CREATE OR REPLACE FUNCTION public.is_room_participant(p_room_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = 'public'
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

-- 2. Drop ALL existing policies on chat_participants to start clean
DROP POLICY IF EXISTS "chat_participants_select_policy" ON public.chat_participants;
DROP POLICY IF EXISTS "chat_participants_insert_policy" ON public.chat_participants;
DROP POLICY IF EXISTS "chat_participants_delete_policy" ON public.chat_participants;
DROP POLICY IF EXISTS "Individuals can view their own participant records" ON public.chat_participants;
DROP POLICY IF EXISTS "Participants can view other participants in same room" ON public.chat_participants;

-- 3. Create non-recursive policies for chat_participants
-- Policy A: Users can always see their own records (Direct check, no function call)
CREATE POLICY "chat_participants_self_select"
ON public.chat_participants
FOR SELECT
TO authenticated
USING (auth.uid() = user_id);

-- Policy B: Users can see others in the same room (Uses the SECURITY DEFINER function)
-- Because the function is SECURITY DEFINER, its internal SELECT doesn't trigger RLS
CREATE POLICY "chat_participants_room_select"
ON public.chat_participants
FOR SELECT
TO authenticated
USING (public.is_room_participant(room_id));

-- 4. Fix Message policies to use the new function
DROP POLICY IF EXISTS "messages_select_policy" ON public.messages;
CREATE POLICY "messages_select_policy"
ON public.messages
FOR SELECT
TO authenticated
USING (
  public.is_room_participant(room_id)
  AND NOT EXISTS (
    SELECT 1 FROM public.message_deletions
    WHERE message_id = id AND user_id = auth.uid()
  )
);

DROP POLICY IF EXISTS "messages_insert_policy" ON public.messages;
CREATE POLICY "messages_insert_policy"
ON public.messages
FOR INSERT
TO authenticated
WITH CHECK (
  auth.uid() = sender_id
  AND public.is_room_participant(room_id)
);

-- 5. Fix Room policies
DROP POLICY IF EXISTS "chat_rooms_select_policy" ON public.chat_rooms;
CREATE POLICY "chat_rooms_select_policy"
ON public.chat_rooms
FOR SELECT
TO authenticated
USING (public.is_room_participant(id));

-- Ensure the function is accessible
GRANT EXECUTE ON FUNCTION public.is_room_participant(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_room_participant(uuid) TO service_role;
