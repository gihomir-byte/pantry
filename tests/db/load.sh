#!/usr/bin/env bash
# 시험 서버(로컬 Supabase)에 진짜 서버와 같은 구조를 넣어요.
#  1) tests/db/schema.sql (진짜 서버에서 뽑은 구조)를 넣고
#  2) 그날과 그 뒤에 만든 supabase/migrations/*.sql 만 차례로 더 넣어요.
#     (schema.sql 을 뽑은 날짜는 tests/db/SNAPSHOT_DATE 에 적어 둬요)
set -euo pipefail
cd "$(dirname "$0")/../.."

export PGOPTIONS="-c client_min_messages=warning"
DB_URL="${TEST_DB_URL:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
psql_run() { psql "$DB_URL" -X -q -v ON_ERROR_STOP=1 "$@"; }

if [ -f tests/db/schema.sql ]; then
  echo "진짜 서버 구조(schema.sql)를 넣어요"
  psql_run -f tests/db/schema.sql > /dev/null
  since="$(cat tests/db/SNAPSHOT_DATE 2>/dev/null || echo 00000000)"
  for f in supabase/migrations/*.sql; do
    d="$(basename "$f" | cut -c1-8)"
    # 같은 날 만든 SQL도 넣어요(뽑은 뒤에 만들었을 수 있어요). 서버 SQL은 여러 번 실행해도 괜찮게 만들어요.
    if [[ "$d" > "$since" || "$d" == "$since" ]]; then
      echo "  + 새 SQL: $f"
      psql_run -f "$f" > /dev/null
    fi
  done
  # schema.sql 은 구조만 있어서, 진짜 서버에 있는 무료 횟수(20261202_free_limits.sql)를 넣어요
  psql_run -c "insert into public.ai_limits(kind, monthly_limit) values ('receipt', 5), ('recipe', 10) on conflict (kind) do nothing;"
else
  echo "tests/db/schema.sql 이 없어요. tests/README.md 의 '서버 구조 새로 뽑기'를 해 주세요."
  exit 1
fi

# 서버 API가 새 구조를 바로 알게 해요
psql_run -c "notify pgrst, 'reload schema';" > /dev/null
sleep 1
echo "시험 서버 준비 끝"
