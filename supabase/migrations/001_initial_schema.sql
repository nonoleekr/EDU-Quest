-- EduQuest 2.0 — Initial Supabase PostgreSQL Schema, RLS Policies, and RPC Functions
-- Run this migration in the Supabase SQL Editor to enable multi-user Teacher + Student mode.

-- ============================================================================
-- 1. TABLES
-- ============================================================================

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null,
  role text not null check (role in ('teacher', 'student')),
  xp integer not null default 0,
  streak integer not null default 0,
  last_active_date timestamptz,
  high_score_percent double precision not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.quizzes (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  description text not null default '',
  category text not null default 'General Knowledge',
  join_code text not null unique,
  time_limit_sec integer not null default 120 check (time_limit_sec > 0),
  is_published boolean not null default false,
  due_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.questions (
  id uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  text text not null,
  options jsonb not null,
  correct_index integer not null check (correct_index >= 0),
  explanation text not null default '',
  order_index integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.quiz_attempts (
  id uuid primary key default gen_random_uuid(),
  quiz_id uuid not null references public.quizzes(id) on delete cascade,
  student_id uuid not null references public.profiles(id) on delete cascade,
  answers jsonb not null default '[]'::jsonb,
  correct integer not null default 0,
  incorrect integer not null default 0,
  skipped integer not null default 0,
  total integer not null default 0,
  xp_earned integer not null default 0,
  completed_at timestamptz not null default now()
);

create index if not exists idx_quizzes_teacher_id on public.quizzes(teacher_id);
create index if not exists idx_quizzes_join_code on public.quizzes(join_code);
create index if not exists idx_questions_quiz_id on public.questions(quiz_id, order_index);
create index if not exists idx_attempts_quiz_id on public.quiz_attempts(quiz_id);
create index if not exists idx_attempts_student_id on public.quiz_attempts(student_id);

-- ============================================================================
-- 2. ROW LEVEL SECURITY (RLS)
-- ============================================================================

alter table public.profiles enable row level security;
alter table public.quizzes enable row level security;
alter table public.questions enable row level security;
alter table public.quiz_attempts enable row level security;

-- Profiles: users read & update their own profile; everyone can read display_name/xp for leaderboards
create policy "Users can view all profiles for leaderboards"
  on public.profiles for select
  to authenticated
  using (true);

create policy "Users can insert own profile"
  on public.profiles for insert
  to authenticated
  with check (id = auth.uid());

create policy "Users can update own profile"
  on public.profiles for update
  to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

-- Quizzes: teachers manage their own; students can view published quizzes
create policy "Teachers manage own quizzes"
  on public.quizzes for all
  to authenticated
  using (teacher_id = auth.uid())
  with check (teacher_id = auth.uid());

create policy "Students can view published quizzes"
  on public.quizzes for select
  to authenticated
  using (is_published = true);

-- Questions: ONLY quiz owner (teacher) can read/write questions directly
-- (Students fetch questions without correct_index via get_quiz_for_student RPC)
create policy "Teachers manage questions of own quizzes"
  on public.questions for all
  to authenticated
  using (
    exists (
      select 1 from public.quizzes q
      where q.id = questions.quiz_id and q.teacher_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1 from public.quizzes q
      where q.id = questions.quiz_id and q.teacher_id = auth.uid()
    )
  );

-- Quiz attempts: students read their own; teachers read attempts for their quizzes
-- Inserts go through submit_quiz_attempt RPC (security definer)
create policy "Students read own attempts"
  on public.quiz_attempts for select
  to authenticated
  using (student_id = auth.uid());

create policy "Teachers read attempts for own quizzes"
  on public.quiz_attempts for select
  to authenticated
  using (
    exists (
      select 1 from public.quizzes q
      where q.id = quiz_attempts.quiz_id and q.teacher_id = auth.uid()
    )
  );

-- ============================================================================
-- 3. RPC FUNCTIONS (ANTI-CHEAT QUIZ FETCH & SERVER-SIDE GRADING)
-- ============================================================================

-- Fetch published quiz + questions WITHOUT correct_index for students
create or replace function public.get_quiz_for_student(p_join_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_quiz record;
  v_questions jsonb;
begin
  select q.*, p.display_name as teacher_name
  into v_quiz
  from public.quizzes q
  join public.profiles p on p.id = q.teacher_id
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
    'questions', v_questions
  );
end;
$$;

-- Server-side grading RPC: computes score, records attempt, updates student XP/streak
create or replace function public.submit_quiz_attempt(
  p_quiz_id uuid,
  p_answers jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_student_id uuid := auth.uid();
  v_q record;
  v_idx integer := 0;
  v_selected integer;
  v_correct integer := 0;
  v_incorrect integer := 0;
  v_skipped integer := 0;
  v_total integer := 0;
  v_xp integer := 0;
  v_percent double precision := 0;
  v_attempt_id uuid;
  v_review jsonb := '[]'::jsonb;
begin
  if v_student_id is null then
    raise exception 'Authentication required';
  end if;

  for v_q in
    select id, text, options, correct_index, explanation
    from public.questions
    where quiz_id = p_quiz_id
    order by order_index, created_at
  loop
    v_total := v_total + 1;
    if jsonb_typeof(p_answers -> v_idx) = 'number' then
      v_selected := (p_answers ->> v_idx)::integer;
      if v_selected = v_q.correct_index then
        v_correct := v_correct + 1;
      else
        v_incorrect := v_incorrect + 1;
      end if;
    else
      v_selected := null;
      v_skipped := v_skipped + 1;
    end if;

    v_review := v_review || jsonb_build_object(
      'question_id', v_q.id,
      'correct_index', v_q.correct_index,
      'explanation', v_q.explanation
    );
    v_idx := v_idx + 1;
  end loop;

  v_xp := v_correct * 20;
  v_percent := case when v_total > 0 then (v_correct::double precision / v_total) * 100 else 0 end;

  insert into public.quiz_attempts (
    quiz_id, student_id, answers, correct, incorrect, skipped, total, xp_earned
  ) values (
    p_quiz_id, v_student_id, p_answers, v_correct, v_incorrect, v_skipped, v_total, v_xp
  ) returning id into v_attempt_id;

  update public.profiles
  set xp = xp + v_xp,
      high_score_percent = greatest(high_score_percent, v_percent),
      last_active_date = now()
  where id = v_student_id;

  return jsonb_build_object(
    'attempt_id', v_attempt_id,
    'correct', v_correct,
    'incorrect', v_incorrect,
    'skipped', v_skipped,
    'total', v_total,
    'percent', v_percent,
    'xp_earned', v_xp,
    'review', v_review
  );
end;
$$;
