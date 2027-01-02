-- EduQuest Security & Privacy Hardening (Migration 010)
-- 1. Restrict anonymous Game Night guests (is_anonymous = true) so they can
--    only access Game Night tables/RPCs and cannot read profiles, quizzes,
--    study guides, or consume Free Plan AI quota.
-- 2. Lock down public.profiles SELECT so users can only read their own row
--    (plus teachers reading display names of students who attempted their own
--    quizzes), eliminating full user-directory dumps.
-- 3. Serve the Hall of Fame leaderboard via a dedicated SECURITY DEFINER RPC
--    that returns only top-25 non-anonymous students' display_name, xp,
--    streak, and high_score_percent (no UUIDs, emails, roles, or timestamps).
-- 4. Force anonymous sign-ins in handle_new_user() to always receive role =
--    'student' regardless of client-supplied user metadata.

-- ============================================================================
-- 1. HELPER: NON-ANONYMOUS REGISTERED USER CHECK
-- ============================================================================

create or replace function public.is_registered_user()
returns boolean
language sql
stable
set search_path = public
as $$
  select auth.uid() is not null
    and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false;
$$;

revoke all on function public.is_registered_user() from public;
grant execute on function public.is_registered_user() to authenticated;

-- ============================================================================
-- 2. HARDEN handle_new_user() AGAINST ANONYMOUS ROLE ESCALATION
-- ============================================================================

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_display_name text;
  v_role text;
begin
  v_display_name := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'name'), ''),
    nullif(trim(split_part(coalesce(new.email, ''), '@', 1)), ''),
    'Learner'
  );

  if coalesce(new.is_anonymous, false) then
    v_role := 'student';
  else
    v_role := case
      when lower(coalesce(new.raw_user_meta_data ->> 'role', '')) = 'teacher' then 'teacher'
      else 'student'
    end;
  end if;

  insert into public.profiles (id, display_name, role)
  values (new.id, v_display_name, v_role)
  on conflict (id) do nothing;

  return new;
end;
$$;

-- ============================================================================
-- 3. TIGHTEN public.profiles RLS (NO FULL DIRECTORY DUMP)
-- ============================================================================

drop policy if exists "Users can view all profiles for leaderboards" on public.profiles;
drop policy if exists "Users read own profile" on public.profiles;
drop policy if exists "Teachers read profiles of students who attempted own quizzes" on public.profiles;
drop policy if exists "Users can update own profile" on public.profiles;

create policy "Users read own profile"
  on public.profiles
  for select
  to authenticated
  using (public.is_registered_user() and id = auth.uid());

create policy "Teachers read profiles of students who attempted own quizzes"
  on public.profiles
  for select
  to authenticated
  using (
    public.is_registered_user()
    and exists (
      select 1
      from public.quiz_attempts qa
      join public.quizzes q on q.id = qa.quiz_id
      where qa.student_id = profiles.id
        and q.teacher_id = auth.uid()
    )
  );

create policy "Users can update own profile"
  on public.profiles
  for update
  to authenticated
  using (public.is_registered_user() and id = auth.uid())
  with check (public.is_registered_user() and id = auth.uid());

-- ============================================================================
-- 4. PRIVACY-SAFE LEADERBOARD RPC (TOP 25 REGISTERED STUDENTS ONLY)
-- ============================================================================

create or replace function public.get_global_leaderboard(p_limit integer default 25)
returns table (
  rank integer,
  display_name text,
  xp integer,
  streak integer,
  high_score_percent double precision
)
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 25);
begin
  if not public.is_registered_user() then
    raise exception 'Authentication required';
  end if;

  return query
  select
    row_number() over (order by p.xp desc, p.created_at asc)::integer as rank,
    p.display_name,
    p.xp,
    p.streak,
    p.high_score_percent
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.role = 'student'
    and coalesce(u.is_anonymous, false) = false
  order by p.xp desc, p.created_at asc
  limit v_limit;
end;
$$;

revoke all on function public.get_global_leaderboard(integer) from public, anon;
grant execute on function public.get_global_leaderboard(integer) to authenticated;

-- ============================================================================
-- 5. BLOCK ANONYMOUS GUESTS FROM NON-GAME-NIGHT TABLES
-- ============================================================================

drop policy if exists "Students can view published quizzes" on public.quizzes;
create policy "Students can view published quizzes"
  on public.quizzes
  for select
  to authenticated
  using (public.is_registered_user() and is_published = true);

drop policy if exists "Teachers manage own quizzes" on public.quizzes;
create policy "Teachers manage own quizzes"
  on public.quizzes
  for all
  to authenticated
  using (public.is_registered_user() and teacher_id = auth.uid())
  with check (
    public.is_registered_user()
    and teacher_id = auth.uid()
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'teacher'
    )
  );

drop policy if exists "Teachers manage questions of own quizzes" on public.questions;
create policy "Teachers manage questions of own quizzes"
  on public.questions
  for all
  to authenticated
  using (
    public.is_registered_user()
    and exists (
      select 1 from public.quizzes q
      where q.id = questions.quiz_id and q.teacher_id = auth.uid()
    )
  )
  with check (
    public.is_registered_user()
    and exists (
      select 1 from public.quizzes q
      where q.id = questions.quiz_id and q.teacher_id = auth.uid()
    )
  );

drop policy if exists "Students read own attempts" on public.quiz_attempts;
create policy "Students read own attempts"
  on public.quiz_attempts
  for select
  to authenticated
  using (public.is_registered_user() and student_id = auth.uid());

drop policy if exists "Teachers read attempts for own quizzes" on public.quiz_attempts;
create policy "Teachers read attempts for own quizzes"
  on public.quiz_attempts
  for select
  to authenticated
  using (
    public.is_registered_user()
    and exists (
      select 1 from public.quizzes q
      where q.id = quiz_attempts.quiz_id and q.teacher_id = auth.uid()
    )
  );

drop policy if exists "Authenticated users read published teacher study guides" on public.study_guides;
create policy "Authenticated users read published teacher study guides"
  on public.study_guides
  for select
  to authenticated
  using (
    public.is_registered_user()
    and is_published = true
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

drop policy if exists "Teachers manage own study guides" on public.study_guides;
create policy "Teachers manage own study guides"
  on public.study_guides
  for all
  to authenticated
  using (
    public.is_registered_user()
    and owner_id = auth.uid()
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'teacher'
    )
  )
  with check (
    public.is_registered_user()
    and owner_id = auth.uid()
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

drop policy if exists "Users read own daily attempts" on public.daily_attempts;
create policy "Users read own daily attempts"
  on public.daily_attempts
  for select
  to authenticated
  using (public.is_registered_user() and user_id = auth.uid());

drop policy if exists "Users read own AI usage" on public.ai_usage_ledger;
create policy "Users read own AI usage"
  on public.ai_usage_ledger
  for select
  to authenticated
  using (public.is_registered_user() and user_id = auth.uid());

-- ============================================================================
-- 6. BLOCK ANONYMOUS GUESTS FROM FREE PLAN AI QUOTA STATUS
-- ============================================================================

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
  if not public.is_registered_user() then
    raise exception 'Registered account required';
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
