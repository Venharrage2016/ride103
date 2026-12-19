
-- ============================================================
-- RIDEWISE: FIX DUPLICATE is_room_participant FUNCTION
-- Reusable / Safe to Rerun
-- ============================================================

BEGIN;

-- 1. Remove ALL overloaded versions of the function
DO $$
DECLARE
    v_function RECORD;
BEGIN
    FOR v_function IN
        SELECT
            p.oid::regprocedure AS function_signature
        FROM pg_proc p
        JOIN pg_namespace n
            ON n.oid = p.pronamespace
        WHERE n.nspname = 'public'
          AND p.proname = 'is_room_participant'
    LOOP
        EXECUTE
            'DROP FUNCTION ' ||
            v_function.function_signature ||
            ' CASCADE';
    END LOOP;
END;
$$;

-- 2. Recreate ONE canonical function
CREATE FUNCTION public.is_room_participant(
    p_room_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.chat_participants cp
        WHERE cp.room_id = p_room_id
          AND cp.user_id = (SELECT auth.uid())
    );
$$;

-- 3. Grant execution permission
GRANT EXECUTE
ON FUNCTION public.is_room_participant(uuid)
TO authenticated;

-- 4. Recreate messages SELECT policy
DROP POLICY IF EXISTS
    messages_select_policy
ON public.messages;

CREATE POLICY messages_select_policy
ON public.messages
FOR SELECT
TO authenticated
USING (
    public.is_room_participant(room_id)
    AND NOT EXISTS (
        SELECT 1
        FROM public.message_deletions md
        WHERE md.message_id = messages.id
          AND md.user_id = (SELECT auth.uid())
    )
);

COMMIT;

-- 5. Verify only ONE function exists
SELECT p.oid::regprocedure AS function_signature
FROM pg_proc p
JOIN pg_namespace n
    ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname = 'is_room_participant';
