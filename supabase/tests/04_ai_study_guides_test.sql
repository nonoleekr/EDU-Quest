-- Checks study_guides RLS, AI quota ledger isolation, atomic quota limits,
-- kill-switch fail-closed behavior, and study_guide delivery in get_quiz_for_student.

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

-- Seed a second teacher to verify cross-teacher isolation.
insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000b', '{"display_name":"Mr. Tan","role":"teacher"}');

-- 1. Student cannot create study guides, write usage rows, touch system limits,
--    or call backend quota RPCs directly.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';

select pg_temp.check_refused(
  $$insert into public.study_guides (owner_id, title, is_published) values (auth.uid(), 'Student Spam', true)$$,
  'a student cannot create or publish a cloud study guide');

select pg_temp.check_refused(
  $$insert into public.ai_usage_ledger (user_id, input_chars, status) values (auth.uid(), 500, 'succeeded')$$,
  'a student cannot insert into ai_usage_ledger directly');

select pg_temp.check_refused(
  $$select * from public.ai_system_limits$$,
  'a student cannot read ai_system_limits directly');

select pg_temp.check_refused(
  $$update public.ai_system_limits set free_plan_enabled = false where id = 1$$,
  'a student cannot modify ai_system_limits');

select pg_temp.check_refused(
  $$select public.consume_free_ai_quota(auth.uid(), 500, 'study_pack')$$,
  'authenticated clients cannot call consume_free_ai_quota directly');

select pg_temp.check_refused(
  $$select public.finalize_free_ai_quota(gen_random_uuid(), 'succeeded', 100)$$,
  'authenticated clients cannot call finalize_free_ai_quota directly');

-- Student CAN read their own quota status via get_ai_quota_status().
select pg_temp.check_that(
  (r ->> 'free_plan_enabled')::boolean = true
  and (r ->> 'remaining_today')::int = 3
  and (r ->> 'max_input_chars')::int = 15000,
  'student can read own Free Plan quota status')
from public.get_ai_quota_status() r;

-- 2. Teacher B cannot attach a study guide to Teacher A's quiz.
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select pg_temp.check_refused(
  $$insert into public.study_guides (owner_id, quiz_id, title, is_published)
    values (auth.uid(), '10000000-0000-0000-0000-000000000001', 'Hijacked Guide', true)$$,
  'another teacher cannot link a study guide to someone else quiz');

-- 3. Teacher A creates a draft guide on OPEN01 and a published guide on DRAFT1.
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
insert into public.study_guides (id, owner_id, quiz_id, title, summary_md, notes_json, is_published) values
  ('20000000-0000-0000-0000-000000000001', auth.uid(), '10000000-0000-0000-0000-000000000001',
   'Open Quiz Guide', 'Grounded summary.', '[{"heading":"Core","body":"Key note","source_quote":"Verbatim"}]'::jsonb, false),
  ('20000000-0000-0000-0000-000000000002', auth.uid(), '10000000-0000-0000-0000-000000000002',
   'Draft Quiz Guide', 'Hidden until quiz publishes.', '[]'::jsonb, true);

-- Student sees NEITHER draft guide NOR published guide attached to an unpublished quiz.
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select pg_temp.check_that(
  (select count(*) = 0 from public.study_guides),
  'student cannot see draft study guide or guide attached to an unpublished quiz');

select pg_temp.check_that(
  (r -> 'study_guide') = 'null'::jsonb
  and not ((r -> 'questions' -> 0) ? 'correct_index'),
  'get_quiz_for_student hides unpublished guide and never exposes correct_index')
from public.get_quiz_for_student('OPEN01') r;

-- Teacher A publishes the guide on OPEN01.
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
update public.study_guides
set is_published = true
where id = '20000000-0000-0000-0000-000000000001';

-- Student now sees the published guide both via RLS SELECT and get_quiz_for_student.
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select pg_temp.check_that(
  (select count(*) = 1 from public.study_guides where id = '20000000-0000-0000-0000-000000000001'),
  'student sees published teacher study guide on published quiz');

select pg_temp.check_that(
  (r -> 'study_guide' ->> 'title') = 'Open Quiz Guide'
  and not ((r -> 'questions' -> 0) ? 'correct_index'),
  'get_quiz_for_student returns published study guide while keeping correct_index hidden')
from public.get_quiz_for_student('OPEN01') r;

-- 4. Backend (service role / postgres) atomic quota consumption, failure refund, and kill-switch.
reset role;

-- Input over max_input_chars is refused.
select pg_temp.check_that(
  (r ->> 'allowed')::boolean = false and (r ->> 'reason') = 'input_out_of_range',
  'consume_free_ai_quota rejects oversized inputs')
from public.consume_free_ai_quota('00000000-0000-0000-0000-000000000001', 20000, 'study_pack') r;

-- Failed upstream call does not burn the user's 3/day quota.
do $$
declare
  v_res jsonb;
  v_ledger uuid;
begin
  v_res := public.consume_free_ai_quota('00000000-0000-0000-0000-000000000001', 1000, 'study_pack');
  perform pg_temp.check_that((v_res ->> 'allowed')::boolean = true, 'first reservation allowed');
  v_ledger := (v_res ->> 'ledger_id')::uuid;
  perform public.finalize_free_ai_quota(v_ledger, 'failed', 0);

  -- Three subsequent successful generations should all be allowed (total 3 succeeded).
  for i in 1..3 loop
    v_res := public.consume_free_ai_quota('00000000-0000-0000-0000-000000000001', 1000, 'study_pack');
    perform pg_temp.check_that((v_res ->> 'allowed')::boolean = true, 'generation ' || i || ' allowed after failed refund');
    perform public.finalize_free_ai_quota((v_res ->> 'ledger_id')::uuid, 'succeeded', 800);
  end loop;

  -- Fourth generation hits user_daily_limit.
  v_res := public.consume_free_ai_quota('00000000-0000-0000-0000-000000000001', 1000, 'study_pack');
  perform pg_temp.check_that(
    (v_res ->> 'allowed')::boolean = false and (v_res ->> 'reason') = 'user_daily_limit',
    '4th successful generation is blocked by user_daily_limit');
end $$;

-- Hard kill-switch fails closed for another user who still has remaining quota.
update public.ai_system_limits set free_plan_enabled = false where id = 1;
select pg_temp.check_that(
  (r ->> 'allowed')::boolean = false and (r ->> 'reason') = 'free_plan_disabled',
  'kill-switch fails closed immediately')
from public.consume_free_ai_quota('00000000-0000-0000-0000-000000000002', 1000, 'study_pack') r;

-- Verify student HUD sees kill-switch disabled too.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
select pg_temp.check_that(
  (r ->> 'free_plan_enabled')::boolean = false and (r ->> 'remaining_today')::int = 0,
  'get_ai_quota_status reflects kill-switch fail-closed state')
from public.get_ai_quota_status() r;
