-- Auto-create public.profiles row whenever a new auth.users row is inserted
-- so signups succeed cleanly even when Supabase email confirmation is enabled.

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_display_name text;
  v_role text;
begin
  v_display_name := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''),
    'Learner'
  );
  v_role := case
    when lower(coalesce(new.raw_user_meta_data ->> 'role', '')) = 'teacher' then 'teacher'
    else 'student'
  end;

  insert into public.profiles (id, display_name, role)
  values (new.id, v_display_name, v_role)
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Backfill any existing auth.users rows that lack a profile row
insert into public.profiles (id, display_name, role)
select
  u.id,
  coalesce(nullif(trim(u.raw_user_meta_data ->> 'display_name'), ''), 'Learner'),
  case
    when lower(coalesce(u.raw_user_meta_data ->> 'role', '')) = 'teacher' then 'teacher'
    else 'student'
  end
from auth.users u
left join public.profiles p on p.id = u.id
where p.id is null
on conflict (id) do nothing;
