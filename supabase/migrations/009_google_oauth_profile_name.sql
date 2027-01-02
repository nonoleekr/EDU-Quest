-- Use Google OAuth metadata (full_name / name) when auto-creating profiles
-- so users who sign in with Google see their real name instead of 'Learner'.
-- Keeps role selection server-controlled (defaults to 'student' unless
-- explicitly provided as 'teacher' during email signup).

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
    nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''),
    nullif(trim(new.raw_user_meta_data ->> 'name'), ''),
    nullif(trim(split_part(coalesce(new.email, ''), '@', 1)), ''),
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
