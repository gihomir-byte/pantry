#!/usr/bin/env bash
# 시험 서버(로컬 Supabase)에 진짜 서버와 같은 구조를 넣어요.
#  1) tests/db/schema.sql (진짜 서버에서 뽑은 구조)를 넣고
#  2) 그 뒤에 새로 만든 supabase/migrations/*.sql 만 차례로 더 넣어요.
#     (schema.sql 을 뽑은 날짜는 tests/db/SNAPSHOT_DATE 에 적어 둬요)
#  schema.sql 이 아직 없으면 저장소 SQL + 임시 흉내로 만들어요.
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
    if [[ "$d" > "$since" ]]; then
      echo "  + 새 SQL: $f"
      psql_run -f "$f" > /dev/null
    fi
  done
else
  echo "⚠️ schema.sql 이 없어서 저장소 SQL + 임시 흉내로 만들어요"
  psql_run -f supabase-setup.sql > /dev/null
  for f in supabase/migrations/*.sql; do
    # 예전 레시피 표용 SQL은 그 표가 없으면 넘어가요
    psql "$DB_URL" -X -q -f "$f" > /dev/null 2>&1 || echo "  (넘어감) $f"
  done
  psql_run -f tests/db/임시_서버흉내.sql > /dev/null
fi

# 서버 API가 새 구조를 바로 알게 해요
psql_run -c "notify pgrst, 'reload schema';" > /dev/null
sleep 1
echo "시험 서버 준비 끝"
