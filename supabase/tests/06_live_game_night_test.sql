-- Verifies Game Night live_rooms anti-cheat RLS, answer stripping during
-- active questions, server-authoritative Party Scoring + Boss 2x,
-- reveal option vote counts, rematch reset, and host handover.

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

-- 1. Anon cannot execute Game Night RPCs.
set role anon;
select pg_temp.check_refused(
  $$select public.join_live_room('ABC123', 'Anon', 'studentAvatar')$$,
  'anon cannot join live rooms');

-- 2. Host (Teacher A) creates a 2-question live room with Boss Final 2x enabled.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';

create temp table _room_ctx (room_id uuid, pin text);
insert into _room_ctx (room_id, pin)
select (r ->> 'id')::uuid, r ->> 'pin'
from public.create_live_room(
  'Friday Party Trivia',
  'pack',
  '[
    {"id":"p1","category":"Gaming","text":"Which plumber stars in Super Mario?","options":["Mario","Sonic","Link","Kirby"],"correct_index":0,"explanation":"Mario debuted in Donkey Kong (1981)."},
    {"id":"p2","category":"Boss","text":"Which planet is known as the Red Planet?","options":["Venus","Mars","Saturn","Mercury"],"correct_index":1,"explanation":"Iron oxide dust gives Mars its reddish color."}
  ]'::jsonb,
  20,
  true,
  'Host Ada',
  'crown',
  null
) r;

-- Direct SELECT on live_rooms must return 0 rows (questions_json hidden).
select pg_temp.check_that(
  (select count(*) = 0 from public.live_rooms),
  'authenticated users cannot query live_rooms directly');

-- 3. Student joins by PIN and cannot tamper with live_players score directly.
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select pg_temp.check_that(
  (r ->> 'status') = 'lobby'
  and jsonb_array_length(r -> 'players') = 2,
  'student joins room by PIN and sees 2 players in lobby')
from public.join_live_room((select pin from _room_ctx), 'Alex', 'studentAvatar') r;

select pg_temp.check_refused(
  $$update public.live_players set score = 99999 where user_id = auth.uid()$$,
  'players cannot directly forge live_players scores');

select pg_temp.check_refused(
  $$select public.advance_live_room((select room_id from _room_ctx), 'question')$$,
  'non-host player cannot advance room phase');

-- 4. Host starts Question 1; correct_index & explanation are stripped.
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select pg_temp.check_that(
  (r ->> 'status') = 'question'
  and (r ->> 'current_index')::int = 0
  and not ((r -> 'current_question') ? 'correct_index')
  and not ((r -> 'current_question') ? 'explanation')
  and (r -> 'reveal_data') = 'null'::jsonb,
  'question phase strips correct_index and explanation')
from public.advance_live_room((select room_id from _room_ctx), 'question') r;

-- Both Host (correct: 0) and Student (wrong: 2) submit answers; duplicate submit is idempotent.
select pg_temp.check_that(
  (r ->> 'accepted')::boolean = true and (r ->> 'duplicate')::boolean = false,
  'host answer accepted on Q1')
from public.submit_live_answer((select room_id from _room_ctx), 0, 0) r;

select pg_temp.check_that(
  (r ->> 'duplicate')::boolean = true,
  'duplicate answer on same question is ignored idempotently')
from public.submit_live_answer((select room_id from _room_ctx), 0, 1) r;

set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select pg_temp.check_that(
  (r ->> 'accepted')::boolean = true,
  'student answer accepted on Q1')
from public.submit_live_answer((select room_id from _room_ctx), 0, 2) r;

-- 5. Host advances to reveal -> correct_index & option_counts [1,0,1,0] appear.
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select pg_temp.check_that(
  (r ->> 'status') = 'reveal'
  and (r -> 'reveal_data' ->> 'correct_index')::int = 0
  and (r -> 'reveal_data' -> 'option_counts')::text = '[1, 0, 1, 0]',
  'reveal returns correct_index and option vote distribution')
from public.advance_live_room((select room_id from _room_ctx), 'reveal') r;

-- Advance to leaderboard -> Q2 (Boss 2x) -> Student gets Boss 2x right!
select pg_temp.check_that((r ->> 'status') = 'leaderboard', 'advances to leaderboard')
from public.advance_live_room((select room_id from _room_ctx), 'leaderboard') r;

select pg_temp.check_that(
  (r ->> 'status') = 'question'
  and (r ->> 'current_index')::int = 1
  and (r -> 'current_question' ->> 'is_boss')::boolean = true,
  'Q2 is flagged as final Boss 2x question')
from public.advance_live_room((select room_id from _room_ctx), 'question') r;

set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select pg_temp.check_that((r ->> 'accepted')::boolean = true, 'student submits Boss answer')
from public.submit_live_answer((select room_id from _room_ctx), 1, 1) r;

-- Advance reveal -> leaderboard -> podium and verify Boss 2x gave student >= 2000 pts!
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select public.advance_live_room((select room_id from _room_ctx), 'reveal');
select public.advance_live_room((select room_id from _room_ctx), 'leaderboard');
select pg_temp.check_that(
  (r ->> 'status') = 'podium'
  and (r -> 'players' -> 0 ->> 'display_name') = 'Alex'
  and (r -> 'players' -> 0 ->> 'score')::int >= 2000,
  'Boss 2x score places student on podium with >= 2000 pts')
from public.advance_live_room((select room_id from _room_ctx), 'question') r;

-- 6. Rematch back to lobby resets all player scores to 0.
select pg_temp.check_that(
  (r ->> 'status') = 'lobby'
  and (r -> 'players' -> 0 ->> 'score')::int = 0
  and (r -> 'players' -> 1 ->> 'score')::int = 0,
  'rematch resets room to lobby and zeroes scores')
from public.advance_live_room((select room_id from _room_ctx), 'lobby') r;

-- 7. Student claims host cleanly.
set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select pg_temp.check_that(
  (r ->> 'host_id') = '00000000-0000-0000-0000-000000000001',
  'active player can claim host cleanly')
from public.claim_live_host((select room_id from _room_ctx)) r;
