-- Least-privilege EXECUTE grants on SECURITY DEFINER functions:
-- 1. Trigger function handle_new_user() does not need public/anon/authenticated execute.
revoke execute on function public.handle_new_user() from public, anon, authenticated;

-- 2. Student quiz RPCs are callable only by authenticated users (never anon).
revoke execute on function public.get_quiz_for_student(text) from public, anon;
grant execute on function public.get_quiz_for_student(text) to authenticated;

revoke execute on function public.submit_quiz_attempt(uuid, jsonb) from public, anon;
grant execute on function public.submit_quiz_attempt(uuid, jsonb) to authenticated;
