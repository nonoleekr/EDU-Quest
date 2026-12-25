-- Data from before migration 004: Sam already submitted the same quiz twice.
insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', '{"display_name":"Ms. Lee","role":"teacher"}'),
  ('00000000-0000-0000-0000-000000000001', '{"display_name":"Sam","role":"student"}'),
  ('00000000-0000-0000-0000-000000000002', '{"display_name":"Aina","role":"student"}');

insert into public.quizzes (id, teacher_id, title, join_code, is_published, due_at) values
  ('10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000000a', 'Open', 'OPEN01', true, null),
  ('10000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-00000000000a', 'Draft', 'DRAFT1', false, null),
  ('10000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-00000000000a', 'Past due', 'LATE01', true, now() - interval '1 day'),
  ('10000000-0000-0000-0000-000000000004', '00000000-0000-0000-0000-00000000000a', 'Old', 'OLD001', true, null),
  -- Sam made this one, back when any account could.
  ('10000000-0000-0000-0000-000000000005', '00000000-0000-0000-0000-000000000001', 'By a student', 'SAM001', true, null);

insert into public.questions (quiz_id, text, options, correct_index, order_index)
select q.id, 'Question ' || n, '["A","B"]'::jsonb, 1, n
from public.quizzes q cross join generate_series(0, 1) n;

insert into public.quiz_attempts (quiz_id, student_id, answers, correct, total, xp_earned, completed_at) values
  ('10000000-0000-0000-0000-000000000004', '00000000-0000-0000-0000-000000000001', '[null,null]', 0, 2, 0, now() - interval '2 days'),
  ('10000000-0000-0000-0000-000000000004', '00000000-0000-0000-0000-000000000001', '[1,1]', 2, 2, 40, now() - interval '1 day');
