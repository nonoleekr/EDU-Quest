-- EduQuest v3.5 Phase 1: Daily Quest (Wordle-style shared daily 5-question gauntlet)
-- Server-authoritative grading with zero direct client access to answer keys.

create table if not exists public.daily_quests (
  quest_date date primary key,
  quest_number integer not null unique check (quest_number > 0),
  title text not null,
  questions_json jsonb not null,
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  constraint daily_quests_questions_is_array check (jsonb_typeof(questions_json) = 'array')
);

create table if not exists public.daily_attempts (
  id uuid primary key default gen_random_uuid(),
  quest_date date not null references public.daily_quests(quest_date) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  answers jsonb not null,
  result_tiles text not null,
  correct integer not null default 0,
  total integer not null default 5,
  score integer not null default 0,
  elapsed_ms integer not null default 0,
  completed_at timestamptz not null default now(),
  constraint daily_attempts_one_per_day unique (quest_date, user_id),
  constraint daily_attempts_answers_is_array check (jsonb_typeof(answers) = 'array')
);

create index if not exists idx_daily_attempts_user_date
  on public.daily_attempts (user_id, quest_date desc);

alter table public.daily_quests enable row level security;
alter table public.daily_attempts enable row level security;

-- daily_quests has ZERO client policies so correct_index can never be queried directly.
-- daily_attempts allows authenticated users to read ONLY their own rows; writes happen via RPC only.
drop policy if exists "Users read own daily attempts" on public.daily_attempts;
create policy "Users read own daily attempts"
  on public.daily_attempts
  for select
  to authenticated
  using (user_id = auth.uid());

-- Returns today's (Asia/Kuala_Lumpur) published Daily Quest with correct_index
-- and explanation stripped, plus the caller's existing attempt if already done.
create or replace function public.get_daily_quest(p_quest_date date default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_target_date date := coalesce(p_quest_date, (now() at time zone 'Asia/Kuala_Lumpur')::date);
  v_quest public.daily_quests%rowtype;
  v_attempt public.daily_attempts%rowtype;
  v_stripped_questions jsonb;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_quest
  from public.daily_quests
  where quest_date = v_target_date
    and is_published = true;

  if not found then
    return null;
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', coalesce(q ->> 'id', 'dq-' || (ord - 1)::text),
        'category', coalesce(q ->> 'category', 'Daily Quest'),
        'stage', coalesce(q ->> 'stage', case ord when 1 then 'warmup' when 2 then 'medium' when 3 then 'hard' when 4 then 'speed' else 'boss' end),
        'text', q ->> 'text',
        'options', q -> 'options',
        'time_limit_sec', coalesce((q ->> 'time_limit_sec')::int, case when ord = 4 then 12 else 20 end),
        'multiplier', coalesce((q ->> 'multiplier')::int, case when ord = 5 then 2 else 1 end)
      )
      order by ord
    ),
    '[]'::jsonb
  )
  into v_stripped_questions
  from jsonb_array_elements(v_quest.questions_json) with ordinality as elem(q, ord);

  select * into v_attempt
  from public.daily_attempts
  where quest_date = v_target_date
    and user_id = v_user_id;

  return jsonb_build_object(
    'quest_date', v_quest.quest_date,
    'quest_number', v_quest.quest_number,
    'title', v_quest.title,
    'questions', v_stripped_questions,
    'existing_attempt', case
      when v_attempt.id is not null then jsonb_build_object(
        'attempt_id', v_attempt.id,
        'result_tiles', v_attempt.result_tiles,
        'correct', v_attempt.correct,
        'total', v_attempt.total,
        'score', v_attempt.score,
        'elapsed_ms', v_attempt.elapsed_ms,
        'completed_at', v_attempt.completed_at
      )
      else null
    end
  );
end;
$$;

-- Server-authoritative Daily Quest grading (1 official attempt per user per day).
create or replace function public.submit_daily_attempt(
  p_quest_date date,
  p_answers jsonb,
  p_elapsed_ms integer default 0,
  p_per_question_ms jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_quest public.daily_quests%rowtype;
  v_existing public.daily_attempts%rowtype;
  v_total integer;
  v_idx integer;
  v_q jsonb;
  v_selected_text text;
  v_selected integer;
  v_correct_idx integer;
  v_time_limit_ms integer;
  v_multiplier integer;
  v_q_ms integer;
  v_speed_bonus integer;
  v_points integer;
  v_score integer := 0;
  v_correct integer := 0;
  v_tiles text := '';
  v_reviews jsonb := '[]'::jsonb;
  v_attempt_id uuid;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  if p_answers is null or jsonb_typeof(p_answers) <> 'array' then
    raise exception 'Answers must be a JSON array';
  end if;

  select * into v_quest
  from public.daily_quests
  where quest_date = p_quest_date
    and is_published = true;

  if not found then
    raise exception 'Published Daily Quest not found for %', p_quest_date;
  end if;

  v_total := jsonb_array_length(v_quest.questions_json);
  if jsonb_array_length(p_answers) <> v_total then
    raise exception 'Answer count (%) does not match question count (%)',
      jsonb_array_length(p_answers), v_total;
  end if;

  -- Build full answer review list once for both new and existing attempts.
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'question_id', coalesce(q ->> 'id', 'dq-' || (ord - 1)::text),
        'correct_index', (q ->> 'correct_index')::int,
        'explanation', coalesce(q ->> 'explanation', '')
      )
      order by ord
    ),
    '[]'::jsonb
  )
  into v_reviews
  from jsonb_array_elements(v_quest.questions_json) with ordinality as elem(q, ord);

  -- Enforce once-per-day official attempt atomically.
  select * into v_existing
  from public.daily_attempts
  where quest_date = p_quest_date
    and user_id = v_user_id;

  if found then
    return jsonb_build_object(
      'attempt_id', v_existing.id,
      'quest_date', v_existing.quest_date,
      'quest_number', v_quest.quest_number,
      'result_tiles', v_existing.result_tiles,
      'correct', v_existing.correct,
      'total', v_existing.total,
      'score', v_existing.score,
      'elapsed_ms', v_existing.elapsed_ms,
      'already_completed', true,
      'reviews', v_reviews
    );
  end if;

  for v_idx in 0 .. (v_total - 1) loop
    v_q := v_quest.questions_json -> v_idx;
    v_correct_idx := (v_q ->> 'correct_index')::int;
    v_time_limit_ms := greatest(1000, coalesce((v_q ->> 'time_limit_sec')::int, case when v_idx = 3 then 12 else 20 end) * 1000);
    v_multiplier := greatest(1, coalesce((v_q ->> 'multiplier')::int, case when v_idx = 4 then 2 else 1 end));

    v_selected_text := p_answers ->> v_idx;
    if v_selected_text is null or v_selected_text = '' then
      v_selected := null;
    else
      v_selected := v_selected_text::int;
    end if;

    if p_per_question_ms is not null
       and jsonb_typeof(p_per_question_ms) = 'array'
       and v_idx < jsonb_array_length(p_per_question_ms)
       and (p_per_question_ms ->> v_idx) is not null then
      v_q_ms := greatest(0, least(v_time_limit_ms, (p_per_question_ms ->> v_idx)::int));
    else
      v_q_ms := v_time_limit_ms / 2;
    end if;

    if v_selected is null then
      v_tiles := v_tiles || 'S';
    elsif v_selected = v_correct_idx then
      v_correct := v_correct + 1;
      v_speed_bonus := round(500.0 * (1.0 - (v_q_ms::numeric / v_time_limit_ms::numeric)))::int;
      v_points := (1000 + greatest(0, least(500, v_speed_bonus))) * v_multiplier;
      v_score := v_score + v_points;
      if v_q_ms <= (v_time_limit_ms * 4 / 10) then
        v_tiles := v_tiles || 'G';
      else
        v_tiles := v_tiles || 'Y';
      end if;
    else
      v_tiles := v_tiles || 'R';
    end if;
  end loop;

  insert into public.daily_attempts (
    quest_date,
    user_id,
    answers,
    result_tiles,
    correct,
    total,
    score,
    elapsed_ms
  )
  values (
    p_quest_date,
    v_user_id,
    p_answers,
    v_tiles,
    v_correct,
    v_total,
    v_score,
    greatest(0, coalesce(p_elapsed_ms, 0))
  )
  returning id into v_attempt_id;

  return jsonb_build_object(
    'attempt_id', v_attempt_id,
    'quest_date', p_quest_date,
    'quest_number', v_quest.quest_number,
    'result_tiles', v_tiles,
    'correct', v_correct,
    'total', v_total,
    'score', v_score,
    'elapsed_ms', greatest(0, coalesce(p_elapsed_ms, 0)),
    'already_completed', false,
    'reviews', v_reviews
  );
end;
$$;

revoke all on function public.get_daily_quest(date) from public, anon;
grant execute on function public.get_daily_quest(date) to authenticated;

revoke all on function public.submit_daily_attempt(date, jsonb, integer, jsonb) from public, anon;
grant execute on function public.submit_daily_attempt(date, jsonb, integer, jsonb) to authenticated;
