-- 1. Redefine the helper function using PLPGSQL to prevent inlining and recursion
CREATE OR REPLACE FUNCTION public.is_room_participant(
  p_room_id uuid,
  p_user_id uuid DEFAULT auth.uid()
)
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
      AND user_id = p_user_id
  );
END;
$$;

-- 2. Drop existing problematic policies
DROP POLICY IF EXISTS "chat_participants_select_policy" ON public.chat_participants;
DROP POLICY IF EXISTS "chat_participants_insert_policy" ON public.chat_participants;
DROP POLICY IF EXISTS "messages_select_policy" ON public.messages;
DROP POLICY IF EXISTS "messages_insert_policy" ON public.messages;

-- 3. Recreate chat_participants policies
-- Users can always see their own participant records
-- Users can see others in the same room using the SECURITY DEFINER function
CREATE POLICY "chat_participants_select_policy"
ON public.chat_participants
FOR SELECT
TO authenticated
USING (
  auth.uid() = user_id
  OR public.is_room_participant(room_id, auth.uid())
);

CREATE POLICY "chat_participants_insert_policy"
ON public.chat_participants
FOR INSERT
TO authenticated
WITH CHECK (
  auth.uid() = user_id
);

-- 4. Recreate messages policies
CREATE POLICY "messages_select_policy"
ON public.messages
FOR SELECT
TO authenticated
USING (public.is_room_participant(room_id, auth.uid()));

CREATE POLICY "messages_insert_policy"
ON public.messages
FOR INSERT
TO authenticated
WITH CHECK (
  auth.uid() = sender_id
  AND public.is_room_participant(room_id, auth.uid())
);

-- 5. Ensure grants are correct
GRANT EXECUTE ON FUNCTION public.is_room_participant(uuid, uuid) TO authenticated;
