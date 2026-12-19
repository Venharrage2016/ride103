-- ============================================================
-- RIDEWISE: COMMUNITY ACCESS REQUESTS
-- Adds the community_requests table for restricted/private communities
-- ============================================================

CREATE TABLE IF NOT EXISTS public.community_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    community_id UUID NOT NULL REFERENCES public.communities(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    status TEXT NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE(community_id, user_id)
);

-- Indices for performance
CREATE INDEX IF NOT EXISTS community_requests_community_id_idx ON public.community_requests(community_id);
CREATE INDEX IF NOT EXISTS community_requests_user_id_idx ON public.community_requests(user_id);

-- Enable RLS
ALTER TABLE public.community_requests ENABLE ROW LEVEL SECURITY;

-- Policies
DROP POLICY IF EXISTS "Users can view their own requests" ON public.community_requests;
CREATE POLICY "Users can view their own requests"
ON public.community_requests
FOR SELECT
TO authenticated
USING (user_id = auth.uid());

DROP POLICY IF EXISTS "Creators can view requests for their communities" ON public.community_requests;
CREATE POLICY "Creators can view requests for their communities"
ON public.community_requests
FOR SELECT
TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM public.communities c
        WHERE c.id = community_id
        AND c.creator_id = auth.uid()
    )
);

DROP POLICY IF EXISTS "Users can create their own requests" ON public.community_requests;
CREATE POLICY "Users can create their own requests"
ON public.community_requests
FOR INSERT
TO authenticated
WITH CHECK (user_id = auth.uid());

-- Trigger for updated_at
DROP TRIGGER IF EXISTS trg_community_requests_updated_at ON public.community_requests;
CREATE TRIGGER trg_community_requests_updated_at
BEFORE UPDATE ON public.community_requests
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

-- Grant permissions
GRANT SELECT, INSERT ON public.community_requests TO authenticated;
GRANT UPDATE, DELETE ON public.community_requests TO authenticated;
