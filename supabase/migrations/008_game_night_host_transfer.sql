-- EduQuest Phase C Security Hardening: Host-controlled transfer for Live Game Night.
-- Replaces open `claim_live_host` (which allowed any joined player to take over)
-- with `transfer_live_host` callable strictly by the current room host.

create or replace function public.transfer_live_host(
  p_room_id uuid,
  p_new_host_id uuid
)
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

  if p_new_host_id is null then
    raise exception 'A target player is required';
  end if;

  select * into v_room from public.live_rooms where id = p_room_id for update;
  if not found or v_room.status = 'closed' then
    raise exception 'Room is closed or missing';
  end if;

  if v_room.host_id <> v_user_id then
    raise exception 'Only the current host can transfer host permissions';
  end if;

  if not exists (
    select 1 from public.live_players
    where room_id = p_room_id and user_id = p_new_host_id
  ) then
    raise exception 'Selected player is not in this room';
  end if;

  update public.live_rooms
  set host_id = p_new_host_id
  where id = p_room_id;

  return public.get_live_room_state(p_room_id);
end;
$$;

revoke all on function public.transfer_live_host(uuid, uuid) from public, anon;
grant execute on function public.transfer_live_host(uuid, uuid) to authenticated;

revoke all on function public.claim_live_host(uuid) from public, anon, authenticated;
drop function if exists public.claim_live_host(uuid);
