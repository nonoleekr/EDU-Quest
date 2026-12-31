-- EduQuest Phase C: Live Game Night Multiplayer Rooms
-- Server-authoritative state machine, answer hiding, speed/streak/boss scoring,
-- reconnect recovery, and host handover.

create table if not exists public.live_rooms (
  id uuid primary key default gen_random_uuid(),
  pin text not null unique,
  discord_instance_id text unique,
  host_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  source_type text not null default 'pack'
    check (source_type in ('pack', 'ai_party', 'teacher_quiz', 'player_written')),
  questions_json jsonb not null,
  status text not null default 'lobby'
    check (status in ('lobby', 'countdown', 'question', 'reveal', 'leaderboard', 'podium', 'closed')),
  current_index integer not null default 0,
  question_started_at timestamptz,
  time_limit_sec integer not null default 20 check (time_limit_sec between 5 and 60),
  settings_json jsonb not null default '{"boss_final_2x": true}'::jsonb,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '4 hours'),
  constraint live_rooms_questions_is_array check (jsonb_typeof(questions_json) = 'array')
);

create table if not exists public.live_players (
  room_id uuid not null references public.live_rooms(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  display_name text not null,
  avatar_id text not null default 'studentAvatar',
  score integer not null default 0,
  streak integer not null default 0,
  best_streak integer not null default 0,
  correct_count integer not null default 0,
  total_response_ms integer not null default 0,
  is_ready boolean not null default false,
  joined_at timestamptz not null default now(),
  primary key (room_id, user_id)
);

create table if not exists public.live_answers (
  room_id uuid not null references public.live_rooms(id) on delete cascade,
  question_index integer not null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  selected_index integer,
  answered_at timestamptz not null default now(),
  response_ms integer not null default 0,
  is_correct boolean not null default false,
  points_earned integer not null default 0,
  primary key (room_id, question_index, user_id)
);

create index if not exists idx_live_rooms_pin on public.live_rooms (pin);
create index if not exists idx_live_players_room_score on public.live_players (room_id, score desc);
create index if not exists idx_live_answers_room_q on public.live_answers (room_id, question_index);

alter table public.live_rooms enable row level security;
alter table public.live_players enable row level security;
alter table public.live_answers enable row level security;

-- Anti-cheat RLS:
-- 1. live_rooms has ZERO direct client policies so questions_json (correct_index)
--    can never be read or mutated outside SECURITY DEFINER RPCs.
-- 2. live_players: members of a room can read roster/scores; ZERO direct client writes.
drop policy if exists "Room members read live players" on public.live_players;
create policy "Room members read live players"
  on public.live_players
  for select
  to authenticated
  using (
    exists (
      select 1 from public.live_players me
      where me.room_id = live_players.room_id
        and me.user_id = auth.uid()
    )
  );

-- 3. live_answers: users can read own answers only; ZERO direct client writes.
drop policy if exists "Users read own live answers" on public.live_answers;
create policy "Users read own live answers"
  on public.live_answers
  for select
  to authenticated
  using (user_id = auth.uid());

-- Helper to generate unambiguous 6-character uppercase room PINs.
create or replace function public._generate_live_room_pin()
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_pin text;
  v_i integer;
  v_attempts integer := 0;
begin
  loop
    v_attempts := v_attempts + 1;
    if v_attempts > 50 then
      raise exception 'Could not allocate unique room PIN';
    end if;
    v_pin := '';
    for v_i in 1..6 loop
      v_pin := v_pin || substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1);
    end loop;
    exit when not exists (select 1 from public.live_rooms where pin = v_pin);
  end loop;
  return v_pin;
end;
$$;

-- Returns the authoritative sanitized room snapshot for a joined player.
-- Strips correct_index & explanation while status = 'question' or 'lobby'/'countdown'.
create or replace function public.get_live_room_state(p_room_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_room public.live_rooms%rowtype;
  v_total integer;
  v_boss_final boolean;
  v_players jsonb;
  v_current_q jsonb := null;
  v_reveal_data jsonb := null;
  v_my_answer public.live_answers%rowtype;
  v_has_answered boolean := false;
  v_answered_count integer := 0;
  v_raw_q jsonb;
  v_counts jsonb;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  if not exists (
    select 1 from public.live_players
    where room_id = p_room_id and user_id = v_user_id
  ) then
    raise exception 'Join this room before reading its state';
  end if;

  select * into v_room from public.live_rooms where id = p_room_id;
  if not found then
    raise exception 'Room not found';
  end if;

  v_total := jsonb_array_length(v_room.questions_json);
  v_boss_final := coalesce((v_room.settings_json ->> 'boss_final_2x')::boolean, true);

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'user_id', lp.user_id,
        'display_name', lp.display_name,
        'avatar_id', lp.avatar_id,
        'score', lp.score,
        'streak', lp.streak,
        'best_streak', lp.best_streak,
        'correct_count', lp.correct_count,
        'total_response_ms', lp.total_response_ms,
        'is_ready', lp.is_ready,
        'is_host', (lp.user_id = v_room.host_id)
      )
      order by lp.score desc, lp.correct_count desc, lp.total_response_ms asc, lp.joined_at asc
    ),
    '[]'::jsonb
  )
  into v_players
  from public.live_players lp
  where lp.room_id = p_room_id;

  if v_room.current_index >= 0 and v_room.current_index < v_total then
    v_raw_q := v_room.questions_json -> v_room.current_index;

    if v_room.status in ('question', 'reveal', 'leaderboard') then
      v_current_q := jsonb_build_object(
        'id', coalesce(v_raw_q ->> 'id', 'lq-' || v_room.current_index::text),
        'category', coalesce(v_raw_q ->> 'category', 'Party'),
        'text', v_raw_q ->> 'text',
        'options', v_raw_q -> 'options',
        'is_boss', (v_boss_final and v_room.current_index = v_total - 1)
      );
    end if;

    select count(*) into v_answered_count
    from public.live_answers
    where room_id = p_room_id
      and question_index = v_room.current_index;

    select * into v_my_answer
    from public.live_answers
    where room_id = p_room_id
      and question_index = v_room.current_index
      and user_id = v_user_id;
    v_has_answered := found;

    if v_room.status in ('reveal', 'leaderboard', 'podium') then
      select jsonb_build_array(
        count(*) filter (where selected_index = 0),
        count(*) filter (where selected_index = 1),
        count(*) filter (where selected_index = 2),
        count(*) filter (where selected_index = 3)
      )
      into v_counts
      from public.live_answers
      where room_id = p_room_id
        and question_index = v_room.current_index;

      v_reveal_data := jsonb_build_object(
        'correct_index', (v_raw_q ->> 'correct_index')::int,
        'explanation', coalesce(v_raw_q ->> 'explanation', ''),
        'option_counts', coalesce(v_counts, '[0,0,0,0]'::jsonb)
      );
    end if;
  end if;

  return jsonb_build_object(
    'id', v_room.id,
    'pin', v_room.pin,
    'host_id', v_room.host_id,
    'title', v_room.title,
    'source_type', v_room.source_type,
    'status', v_room.status,
    'current_index', v_room.current_index,
    'total_questions', v_total,
    'question_started_at', v_room.question_started_at,
    'time_limit_sec', v_room.time_limit_sec,
    'boss_final_2x', v_boss_final,
    'server_now', now(),
    'players', v_players,
    'answered_count', v_answered_count,
    'current_question', v_current_q,
    'reveal_data', v_reveal_data,
    'my_answer', case
      when v_has_answered then jsonb_build_object(
        'selected_index', v_my_answer.selected_index,
        'is_correct', case when v_room.status in ('reveal', 'leaderboard', 'podium') then v_my_answer.is_correct else null end,
        'points_earned', case when v_room.status in ('reveal', 'leaderboard', 'podium') then v_my_answer.points_earned else null end
      )
      else null
    end
  );
end;
$$;

-- Host creates a new Live Game Night room and automatically joins as host.
create or replace function public.create_live_room(
  p_title text,
  p_source_type text,
  p_questions jsonb,
  p_time_limit_sec integer default 20,
  p_boss_final_2x boolean default true,
  p_display_name text default null,
  p_avatar_id text default 'studentAvatar',
  p_discord_instance_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_total integer;
  v_pin text;
  v_room_id uuid;
  v_name text;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  if p_questions is null or jsonb_typeof(p_questions) <> 'array' then
    raise exception 'Questions must be a JSON array';
  end if;

  v_total := jsonb_array_length(p_questions);
  if v_total < 1 or v_total > 30 then
    raise exception 'Room must contain between 1 and 30 questions';
  end if;

  if p_source_type not in ('pack', 'ai_party', 'teacher_quiz', 'player_written') then
    raise exception 'Unsupported room source_type: %', p_source_type;
  end if;

  select coalesce(nullif(trim(p_display_name), ''), p.display_name, 'Host')
  into v_name
  from public.profiles p
  where p.id = v_user_id;

  v_pin := public._generate_live_room_pin();

  insert into public.live_rooms (
    pin,
    discord_instance_id,
    host_id,
    title,
    source_type,
    questions_json,
    time_limit_sec,
    settings_json
  )
  values (
    v_pin,
    nullif(trim(coalesce(p_discord_instance_id, '')), ''),
    v_user_id,
    coalesce(nullif(trim(p_title), ''), 'Game Night'),
    p_source_type,
    p_questions,
    greatest(5, least(60, coalesce(p_time_limit_sec, 20))),
    jsonb_build_object('boss_final_2x', coalesce(p_boss_final_2x, true))
  )
  returning id into v_room_id;

  insert into public.live_players (room_id, user_id, display_name, avatar_id, is_ready)
  values (v_room_id, v_user_id, left(v_name, 28), coalesce(nullif(trim(p_avatar_id), ''), 'studentAvatar'), true);

  return public.get_live_room_state(v_room_id);
end;
$$;

-- Joins a live room by 6-char PIN (also safely supports reconnecting mid-match).
create or replace function public.join_live_room(
  p_pin text,
  p_display_name text default null,
  p_avatar_id text default 'studentAvatar'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_room public.live_rooms%rowtype;
  v_name text;
  v_player_count integer;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_room
  from public.live_rooms
  where pin = upper(trim(coalesce(p_pin, '')))
    and status <> 'closed'
    and expires_at > now();

  if not found then
    raise exception 'No active Game Night room found for that PIN';
  end if;

  select coalesce(nullif(trim(p_display_name), ''), p.display_name, 'Player')
  into v_name
  from public.profiles p
  where p.id = v_user_id;

  if not exists (
    select 1 from public.live_players
    where room_id = v_room.id and user_id = v_user_id
  ) then
    select count(*) into v_player_count
    from public.live_players
    where room_id = v_room.id;

    if v_player_count >= 16 then
      raise exception 'This Game Night room is full (max 16 players)';
    end if;

    insert into public.live_players (room_id, user_id, display_name, avatar_id)
    values (
      v_room.id,
      v_user_id,
      left(v_name, 28),
      coalesce(nullif(trim(p_avatar_id), ''), 'studentAvatar')
    );
  else
    -- Rejoining player keeps existing score/streak, optionally updates name/avatar in lobby.
    if v_room.status = 'lobby' then
      update public.live_players
      set display_name = left(v_name, 28),
          avatar_id = coalesce(nullif(trim(p_avatar_id), ''), avatar_id)
      where room_id = v_room.id and user_id = v_user_id;
    end if;
  end if;

  return public.get_live_room_state(v_room.id);
end;
$$;

-- Host-only authoritative match phase transition.
create or replace function public.advance_live_room(
  p_room_id uuid,
  p_next_status text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_room public.live_rooms%rowtype;
  v_total integer;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_room from public.live_rooms where id = p_room_id for update;
  if not found then
    raise exception 'Room not found';
  end if;

  if v_room.host_id <> v_user_id then
    raise exception 'Only the room host can advance the match';
  end if;

  v_total := jsonb_array_length(v_room.questions_json);

  if p_next_status = 'closed' then
    update public.live_rooms set status = 'closed' where id = p_room_id;
  elsif p_next_status = 'countdown' and v_room.status = 'lobby' then
    update public.live_rooms
    set status = 'countdown', current_index = 0, question_started_at = null
    where id = p_room_id;
  elsif p_next_status = 'question' and v_room.status in ('lobby', 'countdown') then
    update public.live_rooms
    set status = 'question', current_index = 0, question_started_at = now()
    where id = p_room_id;
  elsif p_next_status = 'reveal' and v_room.status = 'question' then
    update public.live_rooms
    set status = 'reveal'
    where id = p_room_id;
  elsif p_next_status = 'leaderboard' and v_room.status = 'reveal' then
    update public.live_rooms
    set status = 'leaderboard'
    where id = p_room_id;
  elsif p_next_status = 'question' and v_room.status = 'leaderboard' then
    if v_room.current_index + 1 < v_total then
      update public.live_rooms
      set status = 'question',
          current_index = v_room.current_index + 1,
          question_started_at = now()
      where id = p_room_id;
    else
      update public.live_rooms
      set status = 'podium'
      where id = p_room_id;
    end if;
  elsif p_next_status = 'podium' and v_room.status in ('reveal', 'leaderboard') then
    update public.live_rooms
    set status = 'podium'
    where id = p_room_id;
  elsif p_next_status = 'lobby' and v_room.status = 'podium' then
    -- Instant rematch: reset player match stats and clear previous round answers.
    delete from public.live_answers where room_id = p_room_id;
    update public.live_players
    set score = 0, streak = 0, best_streak = 0, correct_count = 0, total_response_ms = 0
    where room_id = p_room_id;
    update public.live_rooms
    set status = 'lobby', current_index = 0, question_started_at = null
    where id = p_room_id;
  else
    raise exception 'Invalid room transition from % to %', v_room.status, p_next_status;
  end if;

  return public.get_live_room_state(p_room_id);
end;
$$;

-- Server-authoritative player answer submission & Party Scoring Formula.
create or replace function public.submit_live_answer(
  p_room_id uuid,
  p_question_index integer,
  p_selected_index integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_room public.live_rooms%rowtype;
  v_player public.live_players%rowtype;
  v_existing public.live_answers%rowtype;
  v_total integer;
  v_raw_q jsonb;
  v_correct_idx integer;
  v_is_correct boolean;
  v_limit_ms integer;
  v_response_ms integer;
  v_speed_bonus integer;
  v_next_streak integer;
  v_streak_bonus integer;
  v_boss_final boolean;
  v_multiplier integer;
  v_points integer := 0;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select * into v_room from public.live_rooms where id = p_room_id;
  if not found then
    raise exception 'Room not found';
  end if;

  if v_room.status <> 'question' or v_room.current_index <> p_question_index then
    raise exception 'Question % is not currently accepting answers', p_question_index;
  end if;

  select * into v_player
  from public.live_players
  where room_id = p_room_id and user_id = v_user_id
  for update;

  if not found then
    raise exception 'Player has not joined this room';
  end if;

  select * into v_existing
  from public.live_answers
  where room_id = p_room_id
    and question_index = p_question_index
    and user_id = v_user_id;

  if found then
    -- Idempotent: ignore duplicate taps on the same question.
    return jsonb_build_object('accepted', true, 'duplicate', true);
  end if;

  v_total := jsonb_array_length(v_room.questions_json);
  v_raw_q := v_room.questions_json -> p_question_index;
  v_correct_idx := (v_raw_q ->> 'correct_index')::int;
  v_is_correct := (p_selected_index is not null and p_selected_index = v_correct_idx);

  v_limit_ms := greatest(1000, v_room.time_limit_sec * 1000);
  v_response_ms := greatest(
    0,
    least(
      v_limit_ms,
      coalesce(round(extract(epoch from (now() - v_room.question_started_at)) * 1000)::int, v_limit_ms)
    )
  );

  v_boss_final := coalesce((v_room.settings_json ->> 'boss_final_2x')::boolean, true);
  v_multiplier := case when v_boss_final and p_question_index = v_total - 1 then 2 else 1 end;

  if v_is_correct then
    v_next_streak := v_player.streak + 1;
    v_speed_bonus := greatest(0, least(500, round(500.0 * (1.0 - (v_response_ms::numeric / v_limit_ms::numeric)))::int));
    v_streak_bonus := case
      when v_next_streak >= 4 then 300
      when v_next_streak = 3 then 200
      when v_next_streak = 2 then 100
      else 0
    end;
    v_points := (1000 + v_speed_bonus + v_streak_bonus) * v_multiplier;
  else
    v_next_streak := 0;
    v_points := 0;
  end if;

  insert into public.live_answers (
    room_id,
    question_index,
    user_id,
    selected_index,
    response_ms,
    is_correct,
    points_earned
  )
  values (
    p_room_id,
    p_question_index,
    v_user_id,
    p_selected_index,
    v_response_ms,
    v_is_correct,
    v_points
  );

  update public.live_players
  set score = score + v_points,
      streak = v_next_streak,
      best_streak = greatest(best_streak, v_next_streak),
      correct_count = correct_count + case when v_is_correct then 1 else 0 end,
      total_response_ms = total_response_ms + v_response_ms
  where room_id = p_room_id and user_id = v_user_id;

  return jsonb_build_object('accepted', true, 'duplicate', false);
end;
$$;

-- Allows an active room member to claim host if the original host disconnects.
create or replace function public.claim_live_host(p_room_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_room public.live_rooms%rowtype;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  if not exists (
    select 1 from public.live_players
    where room_id = p_room_id and user_id = v_user_id
  ) then
    raise exception 'Only joined room members can claim host';
  end if;

  select * into v_room from public.live_rooms where id = p_room_id for update;
  if not found or v_room.status = 'closed' then
    raise exception 'Room is closed or missing';
  end if;

  update public.live_rooms set host_id = v_user_id where id = p_room_id;
  return public.get_live_room_state(p_room_id);
end;
$$;

revoke all on function public._generate_live_room_pin() from public, anon, authenticated;
revoke all on function public.get_live_room_state(uuid) from public, anon;
grant execute on function public.get_live_room_state(uuid) to authenticated;

revoke all on function public.create_live_room(text, text, jsonb, integer, boolean, text, text, text) from public, anon;
grant execute on function public.create_live_room(text, text, jsonb, integer, boolean, text, text, text) to authenticated;

revoke all on function public.join_live_room(text, text, text) from public, anon;
grant execute on function public.join_live_room(text, text, text) to authenticated;

revoke all on function public.advance_live_room(uuid, text) from public, anon;
grant execute on function public.advance_live_room(uuid, text) to authenticated;

revoke all on function public.submit_live_answer(uuid, integer, integer) from public, anon;
grant execute on function public.submit_live_answer(uuid, integer, integer) to authenticated;

revoke all on function public.claim_live_host(uuid) from public, anon;
grant execute on function public.claim_live_host(uuid) to authenticated;
