# How EduQuest keeps scores fair

This page explains the scoring fix from December 2026 in plain language. You
don't need to know databases to read it.

## The problem

EduQuest has two halves:

- **The app** runs in the student's browser. The student controls that computer.
- **The server** (Supabase, a hosted PostgreSQL database) is the part we control.

Before this fix, the app worked out a student's XP and told the server, "save
this number". The server believed it. Anyone who opened the browser's developer
tools could send their own message, such as "save 99999 XP".

There was a second gap. After you submit a quiz, the server sends back the
correct answers so you can review them. A student could submit a blank quiz,
read the answers, submit again and get full marks and full XP.

> **The rule to remember: never trust the client.** The *client* is anything
> running on the user's side. It can ask for things. The server decides.

A shop works the same way. Customers can hand over a basket, but the till looks
up the prices. It doesn't ask the customer what the total should be.

## What changed

| Before | Now |
| --- | --- |
| The app could write XP, streak and role | Students can only change their display name |
| Every attempt earned XP | Only the first attempt is graded and earns XP |
| Draft and past-due quizzes accepted answers | The server refuses them |
| A student account could create a quiz | Only teacher accounts can |
| A failed submission left the app loading forever | The app explains the problem and offers "Send Again" |
| Sending twice counted as two attempts | The same run sent again returns the saved result |

Retakes are still allowed, because practice helps people learn. They're marked
as practice, earn no XP, and don't appear in the teacher's results.

Solo practice XP still shows on the student's own device. It no longer counts
towards the class ranking, because the server can't check it.

## How it works

The rules are in
[`004_fair_scoring.sql`](../../supabase/migrations/004_fair_scoring.sql).

1. **Row Level Security (RLS)** answers "which rows may you touch?" EduQuest
   already had this: you could only edit *your own* profile.
2. **Column grants** answer "which fields may you touch?" This was the missing
   half. Editing your own row still included your own XP.
3. **A database function**, `submit_quiz_attempt`, does the marking. It runs with
   higher permissions than the student, so it can save XP when the student can't.
4. **A unique index** lets the database hold only one graded attempt for each
   student and quiz, even if two submissions arrive at the same moment.

## Words worth knowing

- **Migration:** a numbered file that changes the database's structure. Running
  them in order rebuilds the same database anywhere.
- **Race condition:** a bug that appears only when two things happen at nearly
  the same time. Here, two "first" attempts sent together.
- **Locking:** making the second request wait until the first has finished.
- **Idempotent:** safe to repeat. Each run has its own ID, so if the reply gets
  lost and you press "Send Again", the server finds the saved result. Pressing a
  lift button twice is the same: the lift still comes once.
- **Regression test:** a test that fails if an old bug ever comes back.

## How we know it works

`supabase/tests/02_fair_scoring_test.sql` acts as a cheating student and checks
that each trick is refused. `03_resend_test.sql` checks lost replies. GitHub runs
both on every pull request.

## Releasing it safely

The order matters:

1. Publish the new app.
2. Then apply migration `004`.

The new app works with the old database. The old app doesn't work with the new
database, because it still tries to save XP itself. Changing things in an order
where each step works by itself is called a **backward-compatible rollout**.

## What this doesn't solve

- XP earned by cheating before the fix stays. The database can't tell it apart
  from honest XP.
- The quiz timer runs in the app, so the server doesn't enforce it yet.

## Try it yourself

Open the test file, change `xp_earned')::int = 40` to `= 60`, and run the tests.
Read the error, then change it back. Breaking a test on purpose is a good way to
see what it protects.
