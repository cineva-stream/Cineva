-- ============================================================================
-- Cineva — Crowd-Sourced TV Series Next-Episode Timing Database (Supabase)
-- Paste and run once in Supabase Dashboard -> SQL Editor.
-- Compatible with Supabase Publishable Key (sb_publishable_...) and legacy anon.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.tv_next_episode_timings (
  tmdb_id integer NOT NULL,
  season_number integer NOT NULL DEFAULT 0,
  series_title text NOT NULL DEFAULT '',
  seconds_before_end integer NOT NULL CHECK (seconds_before_end BETWEEN 10 AND 300),
  votes_count integer NOT NULL DEFAULT 1 CHECK (votes_count >= 1),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tmdb_id, season_number)
);

CREATE INDEX IF NOT EXISTS idx_tv_next_episode_timings_tmdb
  ON public.tv_next_episode_timings (tmdb_id);

CREATE TABLE IF NOT EXISTS public.tv_next_episode_submissions (
  id bigserial PRIMARY KEY,
  tmdb_id integer NOT NULL CHECK (tmdb_id > 0),
  season_number integer NOT NULL DEFAULT 0 CHECK (season_number >= 0),
  episode_number integer,
  series_title text NOT NULL DEFAULT '',
  seconds_before_end integer NOT NULL CHECK (seconds_before_end BETWEEN 10 AND 300),
  episode_duration_seconds integer,
  device_hash text NOT NULL CHECK (char_length(device_hash) BETWEEN 16 AND 128),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (tmdb_id, season_number, device_hash)
);

CREATE INDEX IF NOT EXISTS idx_tv_next_episode_submissions_lookup
  ON public.tv_next_episode_submissions (tmdb_id, season_number);

-- Strict Row-Level Security:
-- Clients (Publishable Key / anon role) can ONLY read aggregated timings
-- and submit via the validated RPC function below (no direct insert/update/delete).
ALTER TABLE public.tv_next_episode_timings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tv_next_episode_submissions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "public_read_next_episode_timings" ON public.tv_next_episode_timings;
CREATE POLICY "public_read_next_episode_timings"
  ON public.tv_next_episode_timings
  FOR SELECT
  TO anon, authenticated
  USING (true);

REVOKE INSERT, UPDATE, DELETE ON public.tv_next_episode_timings FROM anon, authenticated;
REVOKE ALL ON public.tv_next_episode_submissions FROM anon, authenticated;
GRANT SELECT ON public.tv_next_episode_timings TO anon, authenticated;

-- Atomic consensus RPC:
-- First valid submission immediately activates for all viewers; subsequent
-- submissions automatically refine the timing using the statistical median.
DROP FUNCTION IF EXISTS public.submit_next_episode_timing(integer, integer, integer, text, integer, integer, text);
CREATE FUNCTION public.submit_next_episode_timing(
  p_tmdb_id integer,
  p_season_number integer DEFAULT 0,
  p_episode_number integer DEFAULT NULL,
  p_series_title text DEFAULT '',
  p_seconds_before_end integer DEFAULT 45,
  p_episode_duration_seconds integer DEFAULT NULL,
  p_device_hash text DEFAULT ''
)
RETURNS SETOF public.tv_next_episode_timings
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
#variable_conflict use_column
DECLARE
  v_season integer := GREATEST(0, COALESCE(p_season_number, 0));
  v_seconds integer := COALESCE(p_seconds_before_end, 45);
  v_title text := left(trim(COALESCE(p_series_title, '')), 180);
  v_hash text := left(trim(COALESCE(p_device_hash, '')), 128);
  v_median integer;
  v_votes integer;
BEGIN
  IF p_tmdb_id IS NULL OR p_tmdb_id <= 0 THEN
    RAISE EXCEPTION 'Invalid tmdb_id';
  END IF;
  IF v_seconds < 10 OR v_seconds > 300 THEN
    RAISE EXCEPTION 'seconds_before_end must be between 10 and 300';
  END IF;
  IF char_length(v_hash) < 16 THEN
    RAISE EXCEPTION 'Invalid device_hash';
  END IF;

  INSERT INTO public.tv_next_episode_submissions (
    tmdb_id,
    season_number,
    episode_number,
    series_title,
    seconds_before_end,
    episode_duration_seconds,
    device_hash
  )
  VALUES (
    p_tmdb_id,
    v_season,
    p_episode_number,
    v_title,
    v_seconds,
    p_episode_duration_seconds,
    v_hash
  )
  ON CONFLICT (tmdb_id, season_number, device_hash)
  DO UPDATE SET
    episode_number = EXCLUDED.episode_number,
    series_title = CASE WHEN EXCLUDED.series_title <> '' THEN EXCLUDED.series_title ELSE public.tv_next_episode_submissions.series_title END,
    seconds_before_end = EXCLUDED.seconds_before_end,
    episode_duration_seconds = EXCLUDED.episode_duration_seconds,
    created_at = now();

  SELECT
    round(percentile_cont(0.5) WITHIN GROUP (ORDER BY s.seconds_before_end))::integer,
    count(*)::integer
  INTO v_median, v_votes
  FROM public.tv_next_episode_submissions s
  WHERE s.tmdb_id = p_tmdb_id AND s.season_number = v_season;

  INSERT INTO public.tv_next_episode_timings (
    tmdb_id,
    season_number,
    series_title,
    seconds_before_end,
    votes_count,
    updated_at
  )
  VALUES (
    p_tmdb_id,
    v_season,
    v_title,
    v_median,
    v_votes,
    now()
  )
  ON CONFLICT (tmdb_id, season_number)
  DO UPDATE SET
    series_title = CASE WHEN EXCLUDED.series_title <> '' THEN EXCLUDED.series_title ELSE public.tv_next_episode_timings.series_title END,
    seconds_before_end = EXCLUDED.seconds_before_end,
    votes_count = EXCLUDED.votes_count,
    updated_at = now();

  RETURN QUERY
  SELECT *
  FROM public.tv_next_episode_timings t
  WHERE t.tmdb_id = p_tmdb_id AND t.season_number = v_season;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_next_episode_timing(integer, integer, integer, text, integer, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_next_episode_timing(integer, integer, integer, text, integer, integer, text) TO anon, authenticated;

-- ============================================================================
-- Cineva — Crowd-Sourced Skip Intro Timing Database (Movies & TV Series)
-- Supports both "Mark End Only" (intro_start_seconds = 0 -> jump to end)
-- and full range (intro_start_seconds -> intro_end_seconds for cold opens).
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.media_skip_intros (
  media_type text NOT NULL CHECK (media_type IN ('movie', 'tv')),
  tmdb_id integer NOT NULL CHECK (tmdb_id > 0),
  season_number integer NOT NULL DEFAULT 0 CHECK (season_number >= 0),
  title text NOT NULL DEFAULT '',
  intro_start_seconds integer NOT NULL DEFAULT 0 CHECK (intro_start_seconds >= 0 AND intro_start_seconds <= 890),
  intro_end_seconds integer NOT NULL CHECK (intro_end_seconds >= 10 AND intro_end_seconds <= 900 AND intro_end_seconds > intro_start_seconds),
  votes_count integer NOT NULL DEFAULT 1 CHECK (votes_count >= 1),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (media_type, tmdb_id, season_number)
);

CREATE INDEX IF NOT EXISTS idx_media_skip_intros_lookup
  ON public.media_skip_intros (media_type, tmdb_id);

CREATE TABLE IF NOT EXISTS public.media_skip_intro_submissions (
  id bigserial PRIMARY KEY,
  media_type text NOT NULL CHECK (media_type IN ('movie', 'tv')),
  tmdb_id integer NOT NULL CHECK (tmdb_id > 0),
  season_number integer NOT NULL DEFAULT 0 CHECK (season_number >= 0),
  episode_number integer,
  title text NOT NULL DEFAULT '',
  intro_start_seconds integer NOT NULL DEFAULT 0 CHECK (intro_start_seconds >= 0 AND intro_start_seconds <= 890),
  intro_end_seconds integer NOT NULL CHECK (intro_end_seconds >= 10 AND intro_end_seconds <= 900 AND intro_end_seconds > intro_start_seconds),
  device_hash text NOT NULL CHECK (char_length(device_hash) BETWEEN 16 AND 128),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (media_type, tmdb_id, season_number, device_hash)
);

CREATE INDEX IF NOT EXISTS idx_media_skip_intro_submissions_lookup
  ON public.media_skip_intro_submissions (media_type, tmdb_id, season_number);

ALTER TABLE public.media_skip_intros ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.media_skip_intro_submissions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "public_read_skip_intros" ON public.media_skip_intros;
CREATE POLICY "public_read_skip_intros"
  ON public.media_skip_intros
  FOR SELECT
  TO anon, authenticated
  USING (true);

REVOKE INSERT, UPDATE, DELETE ON public.media_skip_intros FROM anon, authenticated;
REVOKE ALL ON public.media_skip_intro_submissions FROM anon, authenticated;
GRANT SELECT ON public.media_skip_intros TO anon, authenticated;

DROP FUNCTION IF EXISTS public.submit_skip_intro_timing(text, integer, integer, integer, text, integer, integer, text);
CREATE FUNCTION public.submit_skip_intro_timing(
  p_media_type text,
  p_tmdb_id integer,
  p_season_number integer DEFAULT 0,
  p_episode_number integer DEFAULT NULL,
  p_title text DEFAULT '',
  p_intro_start_seconds integer DEFAULT 0,
  p_intro_end_seconds integer DEFAULT 60,
  p_device_hash text DEFAULT ''
)
RETURNS SETOF public.media_skip_intros
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
#variable_conflict use_column
DECLARE
  v_type text := lower(trim(COALESCE(p_media_type, '')));
  v_season integer := CASE WHEN lower(trim(COALESCE(p_media_type, ''))) = 'movie' THEN 0 ELSE GREATEST(0, COALESCE(p_season_number, 0)) END;
  v_start integer := GREATEST(0, COALESCE(p_intro_start_seconds, 0));
  v_end integer := COALESCE(p_intro_end_seconds, 60);
  v_title text := left(trim(COALESCE(p_title, '')), 180);
  v_hash text := left(trim(COALESCE(p_device_hash, '')), 128);
  v_med_start integer;
  v_med_end integer;
  v_votes integer;
BEGIN
  IF v_type NOT IN ('movie', 'tv') THEN
    RAISE EXCEPTION 'Invalid media_type';
  END IF;
  IF p_tmdb_id IS NULL OR p_tmdb_id <= 0 THEN
    RAISE EXCEPTION 'Invalid tmdb_id';
  END IF;
  IF v_end < 10 OR v_end > 900 OR v_start < 0 OR v_start >= v_end THEN
    RAISE EXCEPTION 'Invalid intro timing range';
  END IF;
  IF char_length(v_hash) < 16 THEN
    RAISE EXCEPTION 'Invalid device_hash';
  END IF;

  INSERT INTO public.media_skip_intro_submissions (
    media_type,
    tmdb_id,
    season_number,
    episode_number,
    title,
    intro_start_seconds,
    intro_end_seconds,
    device_hash
  )
  VALUES (
    v_type,
    p_tmdb_id,
    v_season,
    p_episode_number,
    v_title,
    v_start,
    v_end,
    v_hash
  )
  ON CONFLICT (media_type, tmdb_id, season_number, device_hash)
  DO UPDATE SET
    episode_number = EXCLUDED.episode_number,
    title = CASE WHEN EXCLUDED.title <> '' THEN EXCLUDED.title ELSE public.media_skip_intro_submissions.title END,
    intro_start_seconds = EXCLUDED.intro_start_seconds,
    intro_end_seconds = EXCLUDED.intro_end_seconds,
    created_at = now();

  SELECT
    round(percentile_cont(0.5) WITHIN GROUP (ORDER BY s.intro_start_seconds))::integer,
    round(percentile_cont(0.5) WITHIN GROUP (ORDER BY s.intro_end_seconds))::integer,
    count(*)::integer
  INTO v_med_start, v_med_end, v_votes
  FROM public.media_skip_intro_submissions s
  WHERE s.media_type = v_type
    AND s.tmdb_id = p_tmdb_id
    AND s.season_number = v_season;

  IF v_med_end <= v_med_start THEN
    v_med_start := 0;
  END IF;

  INSERT INTO public.media_skip_intros (
    media_type,
    tmdb_id,
    season_number,
    title,
    intro_start_seconds,
    intro_end_seconds,
    votes_count,
    updated_at
  )
  VALUES (
    v_type,
    p_tmdb_id,
    v_season,
    v_title,
    v_med_start,
    v_med_end,
    v_votes,
    now()
  )
  ON CONFLICT (media_type, tmdb_id, season_number)
  DO UPDATE SET
    title = CASE WHEN EXCLUDED.title <> '' THEN EXCLUDED.title ELSE public.media_skip_intros.title END,
    intro_start_seconds = EXCLUDED.intro_start_seconds,
    intro_end_seconds = EXCLUDED.intro_end_seconds,
    votes_count = EXCLUDED.votes_count,
    updated_at = now();

  RETURN QUERY
  SELECT *
  FROM public.media_skip_intros m
  WHERE m.media_type = v_type
    AND m.tmdb_id = p_tmdb_id
    AND m.season_number = v_season;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_skip_intro_timing(text, integer, integer, integer, text, integer, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_skip_intro_timing(text, integer, integer, integer, text, integer, integer, text) TO anon, authenticated;
