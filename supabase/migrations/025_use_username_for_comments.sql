-- Update get_post_comments to return username instead of full name
DROP FUNCTION IF EXISTS public.get_post_comments(UUID);

CREATE OR REPLACE FUNCTION public.get_post_comments(
    p_post_id UUID
)
RETURNS TABLE (
    id UUID,
    post_id UUID,
    author_id UUID,
    author_name TEXT,
    author_avatar_url TEXT,
    parent_id UUID,
    body_text TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE PLPGSQL
SECURITY DEFINER
SET search_path = 'public'
AS $$
BEGIN

    RETURN QUERY
    SELECT
        c.id,
        c.post_id,
        c.author_id,
        COALESCE(NULLIF(pr.username, ''), pr.first_name || ' ' || pr.last_name, 'unknown')::TEXT as author_name,
        pr.avatar_url,
        c.parent_id,
        c.body_text,
        c.created_at

    FROM public.comments c

    LEFT JOIN public.profiles pr
        ON c.author_id = pr.id

    WHERE c.post_id = p_post_id

    ORDER BY c.created_at ASC;

END;
$$;

REVOKE ALL ON FUNCTION public.get_post_comments(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_post_comments(UUID) TO anon, authenticated;
