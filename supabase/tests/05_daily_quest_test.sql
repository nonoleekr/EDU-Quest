-- Verifies Daily Quest anti-cheat RLS, answer stripping, boss 2x scoring,
-- speed-tier tiles (G/Y/R/S), and once-per-day idempotency.

create function pg_temp.check_that(ok boolean, what text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'FAILED: %', what; end if;
  raise notice 'ok: %', what;
end $$;

create function pg_temp.check_refused(statement text, what text) returns void language plpgsql as $$
begin
  begin
    execute statement;
  exception when others then
    raise notice 'ok: % (%)', what, sqlerrm;
    return;
  end;
  raise exception 'FAILED: %', what;
end $$;

-- Seed one published Daily Quest as service_role / postgres.
reset role;
insert into public.daily_quests (quest_date, quest_number, title, is_published, questions_json) values (
  date '2026-12-31',
  31,
  'Daily Quest #31 — Year-End Gauntlet',
  true,
  '[
    {"id":"dq-1","category":"Computing","stage":"warmup","text":"Q1?","options":["A","B","C","D"],"correct_index":0,"explanation":"Exp 1","time_limit_sec":20,"multiplier":1},
    {"id":"dq-2","category":"Science","stage":"medium","text":"Q2?","options":["A","B","C","D"],"correct_index":1,"explanation":"Exp 2","time_limit_sec":20,"multiplier":1},
    {"id":"dq-3","category":"Math","stage":"hard","text":"Q3?","options":["A","B","C","D"],"correct_index":2,"explanation":"Exp 3","time_limit_sec":20,"multiplier":1},
    {"id":"dq-4","category":"Tech","stage":"speed","text":"Q4?","options":["A","B","C","D"],"correct_index":3,"explanation":"Exp 4","time_limit_sec":12,"multiplier":1},
    {"id":"dq-5","category":"Boss","stage":"boss","text":"Q5 Boss?","options":["A","B","C","D"],"correct_index":1,"explanation":"Exp 5","time_limit_sec":20,"multiplier":2}
  ]'::jsonb
);

-- 1. Anon cannot execute Daily Quest RPCs or read daily_quests.
set role anon;
select pg_temp.check_refused(
  $$select public.get_daily_quest(date '2026-12-31')$$,
  'anon cannot execute get_daily_quest');
select pg_temp.check_refused(
  $$select public.submit_daily_attempt(date '2026-12-31', '[0,1,2,3,1]'::jsonb, 15000, '[3000,3000,3000,3000,3000]'::jsonb)$$,
  'anon cannot execute submit_daily_attempt');

-- 2. Authenticated student cannot directly query daily_quests or insert daily_attempts.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';

select pg_temp.check_that(
  (select count(*) = 0 from public.daily_quests),
  'authenticated users cannot read daily_quests directly (RLS blocks peeking correct_index)');

select pg_temp.check_refused(
  $$insert into public.daily_attempts (quest_date, user_id, answers, result_tiles, correct, score)
    values (date '2026-12-31', auth.uid(), '[0,1,2,3,1]'::jsonb, 'GGGGG', 5, 99999)$$,
  'authenticated users cannot forge daily_attempts directly');

-- 3. get_daily_quest returns 5 questions with correct_index & explanation stripped.
select pg_temp.check_that(
  (q ->> 'quest_number')::int = 31
  and jsonb_array_length(q -> 'questions') = 5
  and not ((q -> 'questions' -> 0) ? 'correct_index')
  and not ((q -> 'questions' -> 0) ? 'explanation')
  and (q -> 'existing_attempt') = 'null'::jsonb,
  'get_daily_quest strips correct_index and explanation')
from public.get_daily_quest(date '2026-12-31') q;

-- 4. submit_daily_attempt grades speed tiers (G/Y/R/S) and Boss 2x multiplier.
--    Q1: fast right (4s/20s -> G, 1000+400=1400)
--    Q2: slow right (16s/20s -> Y, 1000+100=1100)
--    Q3: wrong -> R (0)
--    Q4: skipped -> S (0)
--    Q5 Boss 2x: fast right (0s/20s -> G, (1000+500)*2=3000)
--    Total score = 1400 + 1100 + 3000 = 5500, tiles = 'GYRSG', correct = 3.
select pg_temp.check_that(
  (r ->> 'result_tiles') = 'GYRSG'
  and (r ->> 'correct')::int = 3
  and (r ->> 'score')::int = 5500
  and (r ->> 'already_completed')::boolean = false
  and jsonb_array_length(r -> 'reviews') = 5,
  'submit_daily_attempt computes GYRSG tiles and 5500 score with Boss 2x')
from public.submit_daily_attempt(
  date '2026-12-31',
  '[0, 1, 0, null, 1]'::jsonb,
  24000,
  '[4000, 16000, 5000, 12000, 0]'::jsonb
) r;

-- 5. Second submission on the same day returns the original saved result (once-per-day lock).
select pg_temp.check_that(
  (r ->> 'already_completed')::boolean = true
  and (r ->> 'result_tiles') = 'GYRSG'
  and (r ->> 'score')::int = 5500,
  'second daily attempt on the same day returns original saved result')
from public.submit_daily_attempt(
  date '2026-12-31',
  '[0, 1, 2, 3, 1]'::jsonb,
  5000,
  '[1000, 1000, 1000, 1000, 1000]'::jsonb
) r;

-- 6. get_daily_quest now includes existing_attempt for this user.
select pg_temp.check_that(
  (q -> 'existing_attempt' ->> 'result_tiles') = 'GYRSG'
  and (q -> 'existing_attempt' ->> 'score')::int = 5500,
  'get_daily_quest includes existing_attempt once completed')
from public.get_daily_quest(date '2026-12-31') q;
