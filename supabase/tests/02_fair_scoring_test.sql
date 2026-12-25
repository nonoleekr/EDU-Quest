-- Checks the scoring rules the way a signed-in student would meet them.
-- Any failed check raises an error, which stops the run.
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

select pg_temp.check_that(
  (select array_agg(is_graded order by completed_at) = array[true, false] from public.quiz_attempts),
  'only the first of two older attempts stays graded');

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';

-- Changing your own numbers
select pg_temp.check_refused($$update public.profiles set xp = 99999 where id = auth.uid()$$, 'a student cannot change their XP');
select pg_temp.check_refused($$update public.profiles set streak = 99 where id = auth.uid()$$, 'a student cannot change their streak');
select pg_temp.check_refused($$update public.profiles set role = 'teacher' where id = auth.uid()$$, 'a student cannot become a teacher');
update public.profiles set display_name = 'Sammy' where id = auth.uid();
select pg_temp.check_that((select display_name = 'Sammy' from public.profiles where id = auth.uid()), 'a student can rename themselves');
select pg_temp.check_refused($$insert into public.quizzes (teacher_id, title, join_code) values (auth.uid(), 'Free XP', 'FREEXP')$$, 'a student cannot create a quiz');

-- Peeking at the answers, then resubmitting
select pg_temp.check_that((r ->> 'is_graded')::boolean and (r ->> 'xp_earned')::int = 0, 'a blank first attempt is graded and earns nothing')
from public.submit_quiz_attempt('10000000-0000-0000-0000-000000000001', '[null,null]') r;
select pg_temp.check_that(not (r ->> 'is_graded')::boolean and (r ->> 'correct')::int = 2 and (r ->> 'xp_earned')::int = 0, 'a perfect retake is practice and earns nothing')
from public.submit_quiz_attempt('10000000-0000-0000-0000-000000000001', '[1,1]') r;
select pg_temp.check_that((select xp = 0 and high_score_percent = 0 and streak = 1 from public.profiles where id = auth.uid()), 'the retake left XP and best score alone');

-- Quizzes that are not open
select pg_temp.check_refused($$select public.submit_quiz_attempt('10000000-0000-0000-0000-000000000002', '[1,1]')$$, 'an unpublished quiz refuses answers');
select pg_temp.check_refused($$select public.submit_quiz_attempt('10000000-0000-0000-0000-000000000003', '[1,1]')$$, 'a quiz past its due date refuses answers');
select pg_temp.check_refused($$select public.submit_quiz_attempt('10000000-0000-0000-0000-0000000000ff', '[1,1]')$$, 'a missing quiz refuses answers');

select pg_temp.check_refused($$select public.submit_quiz_attempt('10000000-0000-0000-0000-000000000005', '[1,1]')$$, 'a quiz made by a student refuses answers');

-- An honest first attempt
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
select pg_temp.check_that((r ->> 'is_graded')::boolean and (r ->> 'xp_earned')::int = 40, 'an honest first attempt earns XP')
from public.submit_quiz_attempt('10000000-0000-0000-0000-000000000001', '[1,1]') r;
select pg_temp.check_that((select xp = 40 and high_score_percent = 100 and streak = 1 from public.profiles where id = auth.uid()), 'the server recorded XP, best score and streak');

-- Teachers keep working as before
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into public.quizzes (teacher_id, title, join_code) values (auth.uid(), 'New quiz', 'NEW001');
select pg_temp.check_that((select count(*) = 3 from public.quiz_attempts where quiz_id = '10000000-0000-0000-0000-000000000001'), 'a teacher sees every attempt on their quiz');

reset role;
-- Playing again the next day extends the streak; a gap restarts it.
update public.profiles set last_active_date = now() - interval '1 day' where display_name = 'Aina';
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
select public.submit_quiz_attempt('10000000-0000-0000-0000-000000000004', '[1,0]') is not null as submitted;
select pg_temp.check_that((select streak = 2 from public.profiles where id = auth.uid()), 'playing the next day extends the streak');
reset role;
update public.profiles set last_active_date = now() - interval '5 days' where display_name = 'Aina';
set role authenticated;
select public.submit_quiz_attempt('10000000-0000-0000-0000-000000000004', '[1,0]') is not null as submitted;
select pg_temp.check_that((select streak = 1 from public.profiles where id = auth.uid()), 'a missed day restarts the streak');
