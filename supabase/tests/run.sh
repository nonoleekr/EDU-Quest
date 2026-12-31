#!/usr/bin/env bash
# Applies every migration to an empty PostgreSQL database and checks the rules.
#   PSQL="psql postgres://postgres:postgres@localhost/postgres" supabase/tests/run.sh
#   PSQL="docker exec -i my-postgres psql -U postgres" supabase/tests/run.sh
set -euo pipefail
cd "$(dirname "$0")/.."
run() { echo "== $1"; ${PSQL:-psql} -v ON_ERROR_STOP=1 -q -t < "$1"; }

run tests/00_supabase_stub.sql
for file in migrations/00[1-3]_*.sql; do run "$file"; done
run tests/01_existing_data.sql
for file in migrations/*.sql; do
  case "$file" in migrations/00[1-3]_*) ;; *) run "$file" ;; esac
done
run tests/02_fair_scoring_test.sql
run tests/03_resend_test.sql
run tests/04_ai_study_guides_test.sql
run tests/05_daily_quest_test.sql
run tests/06_live_game_night_test.sql
echo "All database checks passed."
