
-- ============================================================
-- RIDEWISE MIGRATION
-- CHAT VIDEO, FILE AND IMAGE ATTACHMENTS
-- Maximum File Size: 50 MB
-- ============================================================

BEGIN;

-- ============================================================
-- 1. REMOVE OLD MESSAGE TYPE CONSTRAINT
-- ============================================================

ALTER TABLE public.messages
DROP CONSTRAINT IF EXISTS messages_message_type_check;


-- ============================================================
-- 2. ADD UPDATED MESSAGE TYPE CONSTRAINT
-- ============================================================

ALTER TABLE public.messages
ADD CONSTRAINT messages_message_type_check
CHECK (
    message_type IN (
        'text',
        'image',
        'video',
        'file',
        'like'
    )
);


-- ============================================================
-- 3. UPDATE CHAT ATTACHMENT SIZE LIMIT TO 50 MB
-- ============================================================

UPDATE storage.buckets
SET file_size_limit = 52428800
WHERE id = 'chat-attachments';


-- ============================================================
-- 4. MAKE CHAT ATTACHMENT BUCKET PUBLIC
-- ============================================================

UPDATE storage.buckets
SET public = true
WHERE id = 'chat-attachments';


-- ============================================================
-- 5. VERIFY MESSAGE TYPE CONSTRAINT
-- ============================================================

SELECT
    conname,
    pg_get_constraintdef(oid) AS constraint_definition
FROM pg_constraint
WHERE conrelid = 'public.messages'::regclass
AND conname = 'messages_message_type_check';


-- ============================================================
-- 6. VERIFY STORAGE BUCKET CONFIGURATION
-- ============================================================

SELECT
    id,
    name,
    public,
    file_size_limit
FROM storage.buckets
WHERE id = 'chat-attachments';


COMMIT;

-- ============================================================
-- END OF MIGRATION
-- ============================================================
