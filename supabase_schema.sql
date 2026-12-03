-- Prayer Walk Database Schema with Row Level Security (RLS)
-- Supabase Postgres Schema

-- 1. prayer_walks table
CREATE TABLE IF NOT EXISTS public.prayer_walks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    started_at TIMESTAMPTZ NOT NULL,
    finished_at TIMESTAMPTZ,
    total_steps INTEGER NOT NULL DEFAULT 0,
    distance_meters NUMERIC(10, 2) NOT NULL DEFAULT 0,
    duration_seconds INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'active', -- 'active', 'paused', 'completed'
    platform TEXT NOT NULL, -- 'Android' or 'iOS'
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

-- 2. prayer_walk_segments table
CREATE TABLE IF NOT EXISTS public.prayer_walk_segments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    walk_id UUID NOT NULL REFERENCES public.prayer_walks(id) ON DELETE CASCADE,
    segment_index INTEGER NOT NULL DEFAULT 0,
    started_at TIMESTAMPTZ NOT NULL,
    finished_at TIMESTAMPTZ,
    steps INTEGER NOT NULL DEFAULT 0,
    distance_meters NUMERIC(10, 2) NOT NULL DEFAULT 0
);

-- 3. prayer_walk_locations table
CREATE TABLE IF NOT EXISTS public.prayer_walk_locations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    walk_id UUID NOT NULL REFERENCES public.prayer_walks(id) ON DELETE CASCADE,
    latitude DOUBLE PRECISION NOT NULL,
    longitude DOUBLE PRECISION NOT NULL,
    altitude DOUBLE PRECISION,
    accuracy DOUBLE PRECISION,
    speed DOUBLE PRECISION,
    timestamp TIMESTAMPTZ NOT NULL
);

-- Indexes for performance
CREATE INDEX IF NOT EXISTS idx_prayer_walks_user_id ON public.prayer_walks(user_id);
CREATE INDEX IF NOT EXISTS idx_prayer_walk_segments_walk_id ON public.prayer_walk_segments(walk_id);
CREATE INDEX IF NOT EXISTS idx_prayer_walk_locations_walk_id ON public.prayer_walk_locations(walk_id);

-- Enable Row Level Security (RLS)
ALTER TABLE public.prayer_walks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.prayer_walk_segments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.prayer_walk_locations ENABLE ROW LEVEL SECURITY;

-- RLS Policies for prayer_walks
CREATE POLICY "Users can view their own prayer walks"
    ON public.prayer_walks FOR SELECT
    USING (auth.uid() = user_id);

CREATE POLICY "Users can insert their own prayer walks"
    ON public.prayer_walks FOR INSERT
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own prayer walks"
    ON public.prayer_walks FOR UPDATE
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can delete their own prayer walks"
    ON public.prayer_walks FOR DELETE
    USING (auth.uid() = user_id);

-- RLS Policies for prayer_walk_segments
CREATE POLICY "Users can view segments of their own walks"
    ON public.prayer_walk_segments FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.prayer_walks
            WHERE public.prayer_walks.id = prayer_walk_segments.walk_id
            AND public.prayer_walks.user_id = auth.uid()
        )
    );

CREATE POLICY "Users can insert segments of their own walks"
    ON public.prayer_walk_segments FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.prayer_walks
            WHERE public.prayer_walks.id = prayer_walk_segments.walk_id
            AND public.prayer_walks.user_id = auth.uid()
        )
    );

-- RLS Policies for prayer_walk_locations
CREATE POLICY "Users can view locations of their own walks"
    ON public.prayer_walk_locations FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM public.prayer_walks
            WHERE public.prayer_walks.id = prayer_walk_locations.walk_id
            AND public.prayer_walks.user_id = auth.uid()
        )
    );

CREATE POLICY "Users can insert locations of their own walks"
    ON public.prayer_walk_locations FOR INSERT
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.prayer_walks
            WHERE public.prayer_walks.id = prayer_walk_locations.walk_id
            AND public.prayer_walks.user_id = auth.uid()
        )
    );
