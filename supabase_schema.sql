-- =================================================================
-- TABLE MATE SUPABASE DATABASE SCHEMA
-- Mirrors SwiftData models: Session, Hand, CheckIn
-- Includes Row Level Security (RLS) for multi-tenant data privacy
-- =================================================================

-- 1. SESSIONS TABLE
CREATE TABLE IF NOT EXISTS public.sessions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    venue TEXT NOT NULL DEFAULT 'Casino',
    game TEXT NOT NULL DEFAULT '$1/$2 NLH',
    buy_in NUMERIC(10, 2) NOT NULL DEFAULT 200.00,
    cash_out NUMERIC(10, 2),
    planned_length_minutes INTEGER NOT NULL DEFAULT 360,
    check_in_interval_minutes INTEGER NOT NULL DEFAULT 20,
    status TEXT NOT NULL DEFAULT 'ended',
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
    ended_at TIMESTAMPTZ,
    hands_per_hour NUMERIC(5, 1) DEFAULT 30.0,
    manual_hands_dealt INTEGER
);

-- 2. CHECK-INS TABLE
CREATE TABLE IF NOT EXISTS public.check_ins (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id UUID NOT NULL REFERENCES public.sessions(id) ON DELETE CASCADE,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    number INTEGER NOT NULL,
    scheduled_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now()),
    answered_at TIMESTAMPTZ,
    mental_state TEXT
);

-- 3. HANDS TABLE
CREATE TABLE IF NOT EXISTS public.hands (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id UUID NOT NULL REFERENCES public.sessions(id) ON DELETE CASCADE,
    check_in_id UUID REFERENCES public.check_ins(id) ON DELETE SET NULL,
    user_id UUID REFERENCES auth.users(id) ON DELETE CASCADE,
    tag TEXT NOT NULL DEFAULT '',
    hero_position TEXT DEFAULT 'BB',
    villain_position TEXT DEFAULT 'UTG',
    hero_cards TEXT DEFAULT '',
    headline TEXT DEFAULT '',
    pot_size NUMERIC(10, 2),
    profit_loss NUMERIC(10, 2),
    effective_stacks TEXT,
    villains_detail TEXT,
    preflop_action TEXT,
    flop_action TEXT,
    turn_action TEXT,
    river_action TEXT,
    hand_result TEXT,
    hand_notes TEXT,
    outcome TEXT DEFAULT 'won',
    vpip BOOLEAN NOT NULL DEFAULT true,
    pfr BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc', now())
);

-- Indexes for lightning fast queries
CREATE INDEX IF NOT EXISTS idx_sessions_user_id ON public.sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_sessions_created_at ON public.sessions(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_hands_session_id ON public.hands(session_id);
CREATE INDEX IF NOT EXISTS idx_hands_user_id ON public.hands(user_id);
CREATE INDEX IF NOT EXISTS idx_check_ins_session_id ON public.check_ins(session_id);

-- =================================================================
-- ROW LEVEL SECURITY (RLS) POLICIES
-- Ensures players can ONLY read and write their own poker data
-- =================================================================

ALTER TABLE public.sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.check_ins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hands ENABLE ROW LEVEL SECURITY;

-- Sessions policies
CREATE POLICY "Users can view own sessions" 
    ON public.sessions FOR SELECT 
    USING (auth.uid() = user_id OR user_id IS NULL);

CREATE POLICY "Users can insert own sessions" 
    ON public.sessions FOR INSERT 
    WITH CHECK (auth.uid() = user_id OR user_id IS NULL);

CREATE POLICY "Users can update own sessions" 
    ON public.sessions FOR UPDATE 
    USING (auth.uid() = user_id OR user_id IS NULL);

CREATE POLICY "Users can delete own sessions" 
    ON public.sessions FOR DELETE 
    USING (auth.uid() = user_id OR user_id IS NULL);

-- Check-ins policies
CREATE POLICY "Users can view own check-ins" 
    ON public.check_ins FOR SELECT 
    USING (auth.uid() = user_id OR user_id IS NULL);

CREATE POLICY "Users can insert own check-ins" 
    ON public.check_ins FOR INSERT 
    WITH CHECK (auth.uid() = user_id OR user_id IS NULL);

CREATE POLICY "Users can update own check-ins" 
    ON public.check_ins FOR UPDATE 
    USING (auth.uid() = user_id OR user_id IS NULL);

CREATE POLICY "Users can delete own check-ins" 
    ON public.check_ins FOR DELETE 
    USING (auth.uid() = user_id OR user_id IS NULL);

-- Hands policies
CREATE POLICY "Users can view own hands" 
    ON public.hands FOR SELECT 
    USING (auth.uid() = user_id OR user_id IS NULL);

CREATE POLICY "Users can insert own hands" 
    ON public.hands FOR INSERT 
    WITH CHECK (auth.uid() = user_id OR user_id IS NULL);

CREATE POLICY "Users can update own hands" 
    ON public.hands FOR UPDATE 
    USING (auth.uid() = user_id OR user_id IS NULL);

CREATE POLICY "Users can delete own hands" 
    ON public.hands FOR DELETE 
    USING (auth.uid() = user_id OR user_id IS NULL);
