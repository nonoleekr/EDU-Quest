-- A reply can get lost after the server saved the answers. Sending the same
-- submission again must return the saved result, not make a practice attempt.
create function pg_temp.check_that(ok boolean, what text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'FAILED: %', what; end if;
  raise notice 'ok: %', what;
end $$;

insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-0000-0000-000000000003', '{"display_name":"Ben","role":"student"}');
insert into public.quizzes (id, teacher_id, title, join_code, is_published) values
  ('10000000-0000-0000-0000-000000000006', '00000000-0000-0000-0000-00000000000a', 'Resend', 'SEND01', true);
insert into public.questions (quiz_id, text, options, correct_index, order_index) values
  ('10000000-0000-0000-0000-000000000006', 'Q', '["A","B"]', 1, 0);

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000003';
create temp table first_reply as select public.submit_quiz_attempt(
  '10000000-0000-0000-0000-000000000006', '[1]', '20000000-0000-0000-0000-000000000001') as r;
select pg_temp.check_that((r ->> 'is_graded')::boolean and (r ->> 'xp_earned')::int = 20, 'the first send is graded') from first_reply;

-- The quiz closes before the student presses Send Again.
reset role;
update public.quizzes set due_at = now() - interval '1 minute' where join_code = 'SEND01';
set role authenticated;
select pg_temp.check_that(
  public.submit_quiz_attempt('10000000-0000-0000-0000-000000000006', '[1]', '20000000-0000-0000-0000-000000000001') = r,
  'sending it again returns the same result') from first_reply;
select pg_temp.check_that((select count(*) = 1 from public.quiz_attempts where student_id = auth.uid()), 'only one attempt is saved');
select pg_temp.check_that((select xp = 20 from public.profiles where id = auth.uid()), 'XP is given once');

-- Another student cannot use the id, even while the quiz is open.
reset role;
update public.quizzes set due_at = null where join_code = 'SEND01';
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
do $$ begin
  begin
    perform public.submit_quiz_attempt('10000000-0000-0000-0000-000000000006', '[1]', '20000000-0000-0000-0000-000000000001');
  exception when others then
    raise notice 'ok: another student cannot reuse the id (%)', sqlerrm;
    return;
  end;
  raise exception 'FAILED: another student reused the id';
end $$;

reset role;
select pg_temp.check_that(
  has_function_privilege('authenticated', 'public.submit_quiz_attempt(uuid, jsonb, uuid)', 'execute')
  and not has_function_privilege('anon', 'public.submit_quiz_attempt(uuid, jsonb, uuid)', 'execute'),
  'only signed-in users may submit');
select pg_temp.check_that((select count(*) = 1 from pg_proc where proname = 'submit_quiz_attempt'), 'the old version is gone');
