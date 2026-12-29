-- EduQuest v3 — Slice 1: Teacher Study Guides, AI Free Plan Quota Ledger,
-- Hard Kill-Switch, and Study-Guide-Aware get_quiz_for_student RPC.
--
-- Student solo-practice guides live locally on-device (Hive). Only teacher
-- study guides are stored in public.study_guides.

-- ============================================================================
-- 1. TABLES
-- ============================================================================

create table if not exists public.study_guides (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  quiz_id uuid references public.quizzes(id) on delete set null,
  title text not null,
  source_label text not null default '',
  summary_md text not null default '',
  notes_json jsonb not null default '[]'::jsonb,
  citations_json jsonb not null default '[]'::jsonb,
  provider_mode text not null default 'notebooklm_import'
    check (provider_mode in ('notebooklm_import', 'free_plan', 'byok_gemini', 'byok_openrouter')),
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_study_guides_owner_id on public.study_guides(owner_id);
create unique index if not exists one_study_guide_per_quiz
  on public.study_guides(quiz_id) where quiz_id is not null;

create table if not exists public.ai_usage_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  day_bucket date not null default ((now() at time zone 'Asia/Kuala_Lumpur')::date),
  action_type text not null default 'study_pack',
  provider_mode text not null default 'free_plan',
  input_chars integer not null default 0 check (input_chars >= 0),
  output_tokens integer not null default 0 check (output_tokens >= 0),
  status text not null default 'reserved'
    check (status in ('reserved', 'succeeded', 'failed')),
  created_at timestamptz not null default now()
);

create index if not exists idx_ai_usage_user_day
  on public.ai_usage_ledger(user_id, day_bucket, status);
create index if not exists idx_ai_usage_day_status
  on public.ai_usage_ledger(day_bucket, status);

create table if not exists public.ai_system_limits (
  id integer primary key default 1 check (id = 1),
  free_plan_enabled boolean not null default true,
  per_user_daily_limit integer not null default 3 check (per_user_daily_limit >= 0),
  per_user_daily_attempt_limit integer not null default 6 check (per_user_daily_attempt_limit >= 0),
  global_daily_limit integer not null default 100 check (global_daily_limit >= 0),
  global_monthly_limit integer not null default 1500 check (global_monthly_limit >= 0),
  max_input_chars integer not null default 15000 check (max_input_chars > 0),
  updated_at timestamptz not null default now()
);

insert into public.ai_system_limits (id)
values (1)
on conflict (id) do nothing;

-- ============================================================================
-- 2. LEAST-PRIVILEGE GRANTS & ROW LEVEL SECURITY (RLS)
-- ============================================================================

alter table public.study_guides enable row level security;
alter table public.ai_usage_ledger enable row level security;
alter table public.ai_system_limits enable row level security;

-- study_guides: teachers manage their own guides (and only link to own quizzes);
-- authenticated users read published teacher guides (and only if linked quiz is published).
revoke all on public.study_guides from anon;
grant select, insert, update, delete on public.study_guides to authenticated;

drop policy if exists "Teachers manage own study guides" on public.study_guides;
create policy "Teachers manage own study guides"
  on public.study_guides for all
  to authenticated
  using (
    owner_id = auth.uid()
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'teacher'
    )
  )
  with check (
    owner_id = auth.uid()
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'teacher'
    )
    and (
      quiz_id is null
      or exists (
        select 1 from public.quizzes q
        where q.id = study_guides.quiz_id and q.teacher_id = auth.uid()
      )
    )
  );

drop policy if exists "Authenticated users read published teacher study guides" on public.study_guides;
create policy "Authenticated users read published teacher study guides"
  on public.study_guides for select
  to authenticated
  using (
    is_published = true
    and exists (
      select 1 from public.profiles owner
      where owner.id = study_guides.owner_id and owner.role = 'teacher'
    )
    and (
      quiz_id is null
      or exists (
        select 1 from public.quizzes q
        where q.id = study_guides.quiz_id
          and q.teacher_id = study_guides.owner_id
          and q.is_published = true
      )
    )
  );

-- ai_usage_ledger: clients read own rows only; zero direct client writes.
revoke all on public.ai_usage_ledger from anon, authenticated;
grant select on public.ai_usage_ledger to authenticated;

drop policy if exists "Users read own AI usage" on public.ai_usage_ledger;
create policy "Users read own AI usage"
  on public.ai_usage_ledger for select
  to authenticated
  using (user_id = auth.uid());

-- ai_system_limits: backend / SQL console only; clients read via get_ai_quota_status RPC.
revoke all on public.ai_system_limits from anon, authenticated;

-- ============================================================================
-- 3. QUOTA & KILL-SWITCH RPC FUNCTIONS
-- ============================================================================

-- Safe read-only status for the signed-in user's Free Plan HUD badge.
create or replace function public.get_ai_quota_status()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  c_time_zone constant text := 'Asia/Kuala_Lumpur';
  v_user_id uuid := auth.uid();
  v_today date := (now() at time zone c_time_zone)::date;
  v_month_start date := date_trunc('month', v_today)::date;
  v_limits public.ai_system_limits;
  v_used_today integer := 0;
  v_attempts_today integer := 0;
  v_global_today integer := 0;
  v_global_month integer := 0;
  v_global_available boolean := false;
  v_remaining integer := 0;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_limits from public.ai_system_limits where id = 1;
  if not found or not v_limits.free_plan_enabled then
    return jsonb_build_object(
      'free_plan_enabled', false,
      'per_user_daily_limit', coalesce(v_limits.per_user_daily_limit, 0),
      'used_today', 0,
      'remaining_today', 0,
      'max_input_chars', coalesce(v_limits.max_input_chars, 15000),
      'global_available', false
    );
  end if;

  select
    count(*) filter (where status in ('reserved', 'succeeded')),
    count(*)
  into v_used_today, v_attempts_today
  from public.ai_usage_ledger
  where user_id = v_user_id and day_bucket = v_today;

  select count(*) into v_global_today
  from public.ai_usage_ledger
  where day_bucket = v_today and status in ('reserved', 'succeeded');

  select count(*) into v_global_month
  from public.ai_usage_ledger
  where day_bucket >= v_month_start and status in ('reserved', 'succeeded');

  v_global_available :=
    v_global_today < v_limits.global_daily_limit
    and v_global_month < v_limits.global_monthly_limit;

  v_remaining := case
    when not v_global_available then 0
    when v_attempts_today >= v_limits.per_user_daily_attempt_limit then 0
    else greatest(0, v_limits.per_user_daily_limit - v_used_today)
  end;

  return jsonb_build_object(
    'free_plan_enabled', true,
    'per_user_daily_limit', v_limits.per_user_daily_limit,
    'used_today', v_used_today,
    'remaining_today', v_remaining,
    'max_input_chars', v_limits.max_input_chars,
    'global_available', v_global_available
  );
end;
$$;

revoke execute on function public.get_ai_quota_status() from public, anon;
grant execute on function public.get_ai_quota_status() to authenticated;

-- Atomic quota reservation called strictly by the server-side Edge Function
-- (service_role). Fails closed if disabled, over input limit, or over quota.
create or replace function public.consume_free_ai_quota(
  p_user_id uuid,
  p_input_chars integer,
  p_action_type text default 'study_pack'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  c_time_zone constant text := 'Asia/Kuala_Lumpur';
  v_today date := (now() at time zone c_time_zone)::date;
  v_month_start date := date_trunc('month', v_today)::date;
  v_limits public.ai_system_limits;
  v_used_today integer := 0;
  v_attempts_today integer := 0;
  v_global_today integer := 0;
  v_global_month integer := 0;
  v_ledger_id uuid;
begin
  -- Serialize concurrent Free Plan quota checks so parallel requests cannot
  -- bypass per-user or global caps.
  perform pg_advisory_xact_lock(hashtext('eduquest_ai_quota_global'));

  select * into v_limits from public.ai_system_limits where id = 1;
  if not found or not v_limits.free_plan_enabled then
    return jsonb_build_object('allowed', false, 'reason', 'free_plan_disabled');
  end if;

  if p_user_id is null or not exists (select 1 from public.profiles where id = p_user_id) then
    return jsonb_build_object('allowed', false, 'reason', 'invalid_user');
  end if;

  if p_input_chars is null or p_input_chars <= 0 or p_input_chars > v_limits.max_input_chars then
    return jsonb_build_object(
      'allowed', false,
      'reason', 'input_out_of_range',
      'max_input_chars', v_limits.max_input_chars
    );
  end if;

  select
    count(*) filter (where status in ('reserved', 'succeeded')),
    count(*)
  into v_used_today, v_attempts_today
  from public.ai_usage_ledger
  where user_id = p_user_id and day_bucket = v_today;

  if v_used_today >= v_limits.per_user_daily_limit then
    return jsonb_build_object(
      'allowed', false,
      'reason', 'user_daily_limit',
      'remaining_today', 0
    );
  end if;

  if v_attempts_today >= v_limits.per_user_daily_attempt_limit then
    return jsonb_build_object(
      'allowed', false,
      'reason', 'user_attempt_limit',
      'remaining_today', 0
    );
  end if;

  select count(*) into v_global_today
  from public.ai_usage_ledger
  where day_bucket = v_today and status in ('reserved', 'succeeded');

  if v_global_today >= v_limits.global_daily_limit then
    return jsonb_build_object('allowed', false, 'reason', 'global_daily_limit');
  end if;

  select count(*) into v_global_month
  from public.ai_usage_ledger
  where day_bucket >= v_month_start and status in ('reserved', 'succeeded');

  if v_global_month >= v_limits.global_monthly_limit then
    return jsonb_build_object('allowed', false, 'reason', 'global_monthly_limit');
  end if;

  insert into public.ai_usage_ledger (
    user_id, day_bucket, action_type, provider_mode, input_chars, status
  ) values (
    p_user_id, v_today, coalesce(nullif(trim(p_action_type), ''), 'study_pack'),
    'free_plan', p_input_chars, 'reserved'
  ) returning id into v_ledger_id;

  return jsonb_build_object(
    'allowed', true,
    'ledger_id', v_ledger_id,
    'remaining_today', greatest(0, v_limits.per_user_daily_limit - (v_used_today + 1))
  );
end;
$$;

revoke execute on function public.consume_free_ai_quota(uuid, integer, text) from public, anon, authenticated;

-- Marks a reserved ledger entry as succeeded or failed (called by Edge Function).
create or replace function public.finalize_free_ai_quota(
  p_ledger_id uuid,
  p_status text,
  p_output_tokens integer default 0
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_status not in ('succeeded', 'failed') then
    raise exception 'Invalid status: %', p_status;
  end if;

  update public.ai_usage_ledger
  set status = p_status,
      output_tokens = greatest(0, coalesce(p_output_tokens, 0))
  where id = p_ledger_id
    and status = 'reserved';
end;
$$;

revoke execute on function public.finalize_free_ai_quota(uuid, text, integer) from public, anon, authenticated;

-- ============================================================================
-- 4. UPGRADE get_quiz_for_student TO INCLUDE PUBLISHED COMPANION STUDY GUIDE
-- ============================================================================

create or replace function public.get_quiz_for_student(p_join_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_quiz record;
  v_questions jsonb;
  v_study_guide jsonb;
begin
  select q.*, p.display_name as teacher_name
  into v_quiz
  from public.quizzes q
  join public.profiles p on p.id = q.teacher_id and p.role = 'teacher'
  where upper(q.join_code) = upper(trim(p_join_code))
    and q.is_published = true
  limit 1;

  if not found then
    return null;
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', qs.id,
        'quiz_id', qs.quiz_id,
        'category', v_quiz.category,
        'text', qs.text,
        'options', qs.options,
        'order_index', qs.order_index
      ) order by qs.order_index, qs.created_at
    ),
    '[]'::jsonb
  )
  into v_questions
  from public.questions qs
  where qs.quiz_id = v_quiz.id;

  select jsonb_build_object(
    'id', sg.id,
    'owner_id', sg.owner_id,
    'quiz_id', sg.quiz_id,
    'title', sg.title,
    'source_label', sg.source_label,
    'summary_md', sg.summary_md,
    'notes_json', sg.notes_json,
    'citations_json', sg.citations_json,
    'provider_mode', sg.provider_mode,
    'is_published', sg.is_published,
    'created_at', sg.created_at,
    'updated_at', sg.updated_at
  )
  into v_study_guide
  from public.study_guides sg
  where sg.quiz_id = v_quiz.id
    and sg.owner_id = v_quiz.teacher_id
    and sg.is_published = true
  limit 1;

  return jsonb_build_object(
    'quiz', jsonb_build_object(
      'id', v_quiz.id,
      'teacher_id', v_quiz.teacher_id,
      'teacher_name', v_quiz.teacher_name,
      'title', v_quiz.title,
      'description', v_quiz.description,
      'category', v_quiz.category,
      'join_code', v_quiz.join_code,
      'time_limit_sec', v_quiz.time_limit_sec,
      'is_published', v_quiz.is_published,
      'due_at', v_quiz.due_at
    ),
    'questions', v_questions,
    'study_guide', v_study_guide
  );
end;
$$;

revoke execute on function public.get_quiz_for_student(text) from public, anon;
grant execute on function public.get_quiz_for_student(text) to authenticated;
