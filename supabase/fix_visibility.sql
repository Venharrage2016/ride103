-- 1. Ensure the helper function is robust
CREATE OR REPLACE FUNCTION public.is_room_participant(p_room_id uuid)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = 'public'
STABLE
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.chat_participants
    WHERE room_id = p_room_id AND user_id = auth.uid()
  );
$$;

-- 2. Drop all conflicting policies
DROP POLICY IF EXISTS "messages_select_policy" ON public.messages;
DROP POLICY IF EXISTS "messages_insert_policy" ON public.messages;
DROP POLICY IF EXISTS "messages_update_policy" ON public.messages;

-- 3. Create simple, clean policies
CREATE POLICY "messages_select_policy" ON public.messages
FOR SELECT TO authenticated
USING ( public.is_room_participant(room_id) );

CREATE POLICY "messages_insert_policy" ON public.messages
FOR INSERT TO authenticated
WITH CHECK ( auth.uid() = sender_id );

CREATE POLICY "messages_update_policy" ON public.messages
FOR UPDATE TO authenticated
USING ( auth.uid() = sender_id );

-- 4. Ensure participants can be seen
DROP POLICY IF EXISTS "chat_participants_select_policy" ON public.chat_participants;
CREATE POLICY "chat_participants_select_policy" ON public.chat_participants
FOR SELECT TO authenticated
USING ( true ); -- Temporarily allow seeing all participants to debug
