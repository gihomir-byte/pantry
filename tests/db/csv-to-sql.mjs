// 서버구조_뽑기.sql 결과(CSV)를 tests/db/schema.sql 로 바꿔요.
// 쓰는 법: node tests/db/csv-to-sql.mjs 받은파일.csv > tests/db/schema.sql
import { readFileSync } from 'node:fs';

const text = readFileSync(process.argv[2], 'utf8').replace(/^\uFEFF/, '');

// 따옴표 안 줄바꿈까지 읽는 작은 CSV 읽개
function parseCsv(src) {
  const rows = [];
  let row = [], cell = '', quoted = false;
  for (let i = 0; i < src.length; i++) {
    const ch = src[i];
    if (quoted) {
      if (ch === '"' && src[i + 1] === '"') { cell += '"'; i++; }
      else if (ch === '"') quoted = false;
      else cell += ch;
    } else if (ch === '"') quoted = true;
    else if (ch === ',') { row.push(cell); cell = ''; }
    else if (ch === '\n' || ch === '\r') {
      if (ch === '\r' && src[i + 1] === '\n') i++;
      row.push(cell); rows.push(row); row = []; cell = '';
    } else cell += ch;
  }
  if (cell || row.length) { row.push(cell); rows.push(row); }
  return rows.filter(r => r.length > 1 || r[0]);
}

const [head, ...rows] = parseCsv(text);
const col = name => head.indexOf(name);
const iStep = col('step'), iName = col('name'), iSql = col('sql');
if (iStep < 0 || iSql < 0) {
  console.error('step, sql 칸이 없어요. 서버구조_뽑기.sql 결과 CSV가 맞는지 확인해 주세요.');
  process.exit(1);
}

rows.sort((a, b) => Number(a[iStep]) - Number(b[iStep]) || a[iName].localeCompare(b[iName]));

const out = [
  '-- 진짜 서버(Supabase)에서 뽑은 구조예요. 직접 고치지 마세요.',
  '-- 다시 뽑으려면 tests/db/서버구조_뽑기.sql 을 SQL Editor에서 실행하고',
  '-- node tests/db/csv-to-sql.mjs 결과.csv > tests/db/schema.sql',
  '',
  '-- 함수끼리 서로 부르는 순서와 상관없이 만들 수 있게',
  'set check_function_bodies = off;',
  '',
];
for (const r of rows) {
  out.push(`-- [${r[iStep]}] ${r[iName]}`);
  out.push(r[iSql].trim());
  out.push('');
}
process.stdout.write(out.join('\n'));
