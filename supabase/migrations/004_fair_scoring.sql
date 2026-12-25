-- Fair scoring: the server alone decides XP, streaks, best scores and roles.
--
-- Deploy the matching app version BEFORE applying this migration. Older app
-- versions write XP themselves and would fail once that is no longer allowed.

-- 1. Students can rename themselves, and change nothing else on their profile.
--    Row rules decide WHICH rows you may touch; column grants decide WHICH FIELDS.
--    Profile rows are created by the on_auth_user_created trigger (migration 002).
revoke insert, update, delete, truncate on public.profiles from anon, authenticated;
grant update (display_name) on public.profiles to authenticated;
drop policy if exists "Users can insert own profile" on public.profiles;

-- 2. Only teachers can own quizzes, so a student cannot publish one to earn XP.
drop policy if exists "Teachers manage own quizzes" on public.quizzes;
create policy "Teachers manage own quizzes"
  on public.quizzes for all
  to authenticated
  using (teacher_id = auth.uid())
  with check (
    teacher_id = auth.uid()
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'teacher'
    )
  );

-- 3. The first attempt is the graded one. Later attempts are practice.
alter table public.quiz_attempts
  add column if not exists is_graded boolean not null default true;

update public.quiz_attempts a
set is_graded = false
from (
  select id, row_number() over (
    partition by quiz_id, student_id order by completed_at, id
  ) as attempt_number
  from public.quiz_attempts
) ranked
where ranked.id = a.id and ranked.attempt_number > 1;

create unique index if not exists one_graded_attempt_per_student
  on public.quiz_attempts (quiz_id, student_id) where is_graded;

-- 4. Grading refuses closed quizzes and gives XP once per quiz.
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
  -- Streaks count calendar days, so the server needs one agreed time zone.
  c_time_zone constant text := 'Asia/Kuala_Lumpur';
  v_student_id uuid := auth.uid();
  v_profile public.profiles;
  v_quiz public.quizzes;
  v_q record;
  v_idx integer := 0;
  v_correct integer := 0;
  v_incorrect integer := 0;
  v_skipped integer := 0;
  v_total integer := 0;
  v_xp integer := 0;
  v_percent double precision := 0;
  v_graded boolean;
  v_days_since integer;
  v_attempt_id uuid;
  v_review jsonb := '[]'::jsonb;
begin
  if v_student_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_quiz from public.quizzes where id = p_quiz_id and is_published;
  if not found then
    raise exception 'This quiz is not open.';
  end if;
  if v_quiz.due_at is not null and v_quiz.due_at < now() then
    raise exception 'This quiz closed on its due date.';
  end if;

  -- Locking the profile makes two submissions at once take turns, so only one
  -- of them can be the first attempt.
  select * into v_profile from public.profiles where id = v_student_id for update;
  if not found then
    raise exception 'Profile not found.';
  end if;

  v_graded := not exists (
    select 1 from public.quiz_attempts
    where quiz_id = p_quiz_id and student_id = v_student_id
  );

  for v_q in
    select id, correct_index, explanation
    from public.questions
    where quiz_id = p_quiz_id
    order by order_index, created_at
  loop
    v_total := v_total + 1;
    if jsonb_typeof(p_answers -> v_idx) = 'number' then
      if (p_answers ->> v_idx)::integer = v_q.correct_index then
        v_correct := v_correct + 1;
      else
        v_incorrect := v_incorrect + 1;
      end if;
    else
      v_skipped := v_skipped + 1;
    end if;

    v_review := v_review || jsonb_build_object(
      'question_id', v_q.id,
      'correct_index', v_q.correct_index,
      'explanation', v_q.explanation
    );
    v_idx := v_idx + 1;
  end loop;

  if v_total > 0 then
    v_percent := (v_correct::double precision / v_total) * 100;
  end if;
  if v_graded then
    v_xp := v_correct * 20;
  end if;

  insert into public.quiz_attempts (
    quiz_id, student_id, answers, correct, incorrect, skipped, total, xp_earned, is_graded
  ) values (
    p_quiz_id, v_student_id, p_answers, v_correct, v_incorrect, v_skipped, v_total, v_xp, v_graded
  ) returning id into v_attempt_id;

  v_days_since := (now() at time zone c_time_zone)::date
    - (v_profile.last_active_date at time zone c_time_zone)::date;

  update public.profiles
  set xp = xp + v_xp,
      high_score_percent = case
        when v_graded then greatest(high_score_percent, v_percent)
        else high_score_percent
      end,
      streak = case
        when v_days_since = 0 then greatest(streak, 1)
        when v_days_since = 1 then streak + 1
        else 1
      end,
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
    'is_graded', v_graded,
    'review', v_review
  );
end;
$$;
