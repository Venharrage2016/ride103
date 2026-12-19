
-- ============================================================
-- RIDEWISE: MESSENGER RLS FIX
-- REUSABLE / SAFE TO RERUN
-- ============================================================

BEGIN;

-- 1. REMOVE CONFLICTING FUNCTION VERSIONS

DROP FUNCTION IF EXISTS public.is_room_participant(uuid, uuid) CASCADE;
DROP FUNCTION IF EXISTS public.is_room_participant(uuid) CASCADE;

-- 2. CREATE SINGLE-ARGUMENT PARTICIPANT CHECK

CREATE OR REPLACE FUNCTION public.is_room_participant(
    p_room_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = ''
SET row_security = off
AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1
        FROM public.chat_participants cp
        WHERE cp.room_id = p_room_id
          AND cp.user_id = auth.uid()
    );
END;
$$;

-- 3. CREATE ADD USER FUNCTION

CREATE OR REPLACE FUNCTION public.add_user_to_room(
    p_room_id uuid,
    p_user_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF auth.uid() IS NULL
       OR NOT public.is_room_participant(p_room_id) THEN
        RAISE EXCEPTION 'Only room participants can add others';
    END IF;

    INSERT INTO public.chat_participants (room_id, user_id)
    VALUES (p_room_id, p_user_id)
    ON CONFLICT DO NOTHING;
END;
$$;

-- 4. REMOVE OLD POLICIES

DROP POLICY IF EXISTS "chat_rooms_select_policy" ON public.chat_rooms;
DROP POLICY IF EXISTS "chat_rooms_insert_policy" ON public.chat_rooms;

DROP POLICY IF EXISTS "chat_participants_select_policy" ON public.chat_participants;
DROP POLICY IF EXISTS "chat_participants_insert_policy" ON public.chat_participants;

DROP POLICY IF EXISTS "messages_select_policy" ON public.messages;
DROP POLICY IF EXISTS "messages_insert_policy" ON public.messages;
DROP POLICY IF EXISTS "messages_update_policy" ON public.messages;

DROP POLICY IF EXISTS "Participants can view their rooms" ON public.chat_rooms;
DROP POLICY IF EXISTS "Users can view their own participation" ON public.chat_participants;
DROP POLICY IF EXISTS "Users can view other participants in their rooms" ON public.chat_participants;
DROP POLICY IF EXISTS "Users can view other participants in same room" ON public.chat_participants;
DROP POLICY IF EXISTS "Users can view messages in their rooms" ON public.messages;
DROP POLICY IF EXISTS "Users can send messages to their rooms" ON public.messages;
DROP POLICY IF EXISTS "Users can update is_read in their rooms" ON public.messages;

-- 5. CHAT ROOMS POLICIES

CREATE POLICY "chat_rooms_select_policy"
ON public.chat_rooms
FOR SELECT
TO authenticated
USING (
    public.is_room_participant(id)
);

CREATE POLICY "chat_rooms_insert_policy"
ON public.chat_rooms
FOR INSERT
TO authenticated
WITH CHECK (
    auth.uid() = created_by
);

-- 6. CHAT PARTICIPANTS POLICIES

-- Policy 6a: Users can always see their own participation record.
-- This BREAKS RECURSION because it does not call is_room_participant().
CREATE POLICY "chat_participants_select_self"
ON public.chat_participants
FOR SELECT
TO authenticated
USING (
    auth.uid() = user_id
);

-- Policy 6b: Users can see other participants in rooms they belong to.
-- is_room_participant() uses row_security = off to bypass RLS inside the function.
CREATE POLICY "chat_participants_select_others"
ON public.chat_participants
FOR SELECT
TO authenticated
USING (
    public.is_room_participant(room_id)
);

CREATE POLICY "chat_participants_insert_policy"
ON public.chat_participants
FOR INSERT
TO authenticated
WITH CHECK (
    auth.uid() = user_id
    OR public.is_room_participant(room_id)
);

CREATE POLICY "chat_participants_delete_policy"
ON public.chat_participants
FOR DELETE
TO authenticated
USING (
    auth.uid() = user_id
);

-- 7. MESSAGES POLICIES

CREATE POLICY "messages_select_policy"
ON public.messages
FOR SELECT
TO authenticated
USING (
    public.is_room_participant(room_id)
);

CREATE POLICY "messages_insert_policy"
ON public.messages
FOR INSERT
TO authenticated
WITH CHECK (
    auth.uid() = sender_id
    AND public.is_room_participant(room_id)
);

CREATE POLICY "messages_update_policy"
ON public.messages
FOR UPDATE
TO authenticated
USING (
    public.is_room_participant(room_id)
)
WITH CHECK (
    public.is_room_participant(room_id)
);

-- 8. GRANT PERMISSIONS

GRANT SELECT, INSERT, UPDATE
ON public.chat_rooms TO authenticated;

GRANT SELECT, INSERT, DELETE
ON public.chat_participants TO authenticated;

GRANT SELECT, INSERT, UPDATE
ON public.messages TO authenticated;

GRANT EXECUTE
ON FUNCTION public.is_room_participant(uuid)
TO authenticated;

GRANT EXECUTE
ON FUNCTION public.add_user_to_room(uuid, uuid)
TO authenticated;

COMMIT;

-- ============================================================
-- END: RIDEWISE MESSENGER RLS FIX
-- ============================================================
