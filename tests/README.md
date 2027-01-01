# 냉큼 자동 시험

PR을 올릴 때마다 GitHub가 이 시험을 저절로 돌려요(`.github/workflows/test.yml`).
하나라도 실패하면 그 PR은 합치지 않아요.

## 무엇을 시험하나요

| 파일 | 흐름 |
|---|---|
| `e2e/01-start` | 가입 → 냉장고 자동 생성, 처음 안내, 다시 로그인해도 재료 남음 |
| `e2e/02-ingredients` | 직접 넣기, 자세히 보기(이름·그림 눌러도), 소비기한 고치기, 지우기·되돌리기 |
| `e2e/03-recipe-cook` | 직접 쓴 레시피, 이 요리 만들기 → 장보기, 요리 끝내기 → 재료 줄기 |
| `e2e/04-shopping` | 장보기 넣기, [샀어요] → 냉장고, 모두 지우기·되돌리기 |
| `e2e/05-missions` | 양념 고르기, 미션 3개 → 얼음 2개 (서버가 셈), 모은 얼음 쓰는 순서, 빈 냉장고 |
| `e2e/06-fridges` | 새 냉장고, 냉장고 바꾸기(재료 따로), 초대 코드로 들어오기, 나가기 |
| `e2e/07-receipt` | 영수증 사진 → 확인 → 냉장고·가계부 (AI 답은 정해 둔 가짜), 안드로이드는 휴대폰 카메라로 여러 장 찍기 |
| `e2e/08-fridge-privacy` | 남의 냉장고는 서버에 직접 물어도 못 읽고 못 고침 |
| `e2e/19-feedback` | 의견 보내기 → 냉장고마다 처음 한 번 1,000P, 운영자에게 메일, 스토어 후기 줄은 주소를 넣은 스토어 앱에서만 |
| `e2e/20-friend` | 친구 초대 코드로 가입 → 바로 두 냉장고에 1,000P, 이미 쓰던 사람·나 자신·같은 휴대폰의 새 계정은 안 됨, 한 달 3명까지 |
| `e2e/25-ai-budget` | AI 충전금 80%·멈춤을 운영자에게 메일로 한 번만 알리기, AI가 멈췄을 때 안내와 [직접 넣기]·[직접 쓰기] |

화면에서 자바스크립트 오류가 하나라도 나면 그 시험은 실패로 쳐요(`e2e/helpers.mjs`).

## 진짜 서버와 같은 시험 서버

가짜 메모리 DB가 아니라 **진짜 Supabase(로그인·API·실시간·Postgres)를 컴퓨터 안에 띄워서** 시험해요.

- `db/schema.sql`: 진짜 서버에서 뽑은 구조(표·규칙·함수·권한). 사용자 데이터는 없어요.
- `db/SNAPSHOT_DATE`: schema.sql 을 뽑은 날짜(YYYYMMDD). 이 날짜보다 새 `supabase/migrations/*.sql` 은 시험 때 위에 더 넣어요.
- `db/load.sh`: 위 둘을 시험 서버에 넣는 스크립트.
- 저장소의 옛 SQL(`supabase-setup.sql` 과 오래된 migrations)은 진짜 서버와 많이 달라요. 시험은 schema.sql 기준이에요.

### 서버 구조 새로 뽑기
1. `db/서버구조_뽑기.sql` 을 Supabase SQL Editor 에서 실행 (읽기만 해요)
2. 결과를 CSV로 받아서 `node tests/db/csv-to-sql.mjs 받은파일.csv > tests/db/schema.sql`
3. `tests/db/SNAPSHOT_DATE` 를 오늘 날짜로

서버에 SQL을 실행할 때마다 다시 뽑으면 가장 정확해요. 못 뽑았어도 새 SQL은 migrations 로 시험돼요.

## 직접 돌리기 (Docker 필요)

```bash
npm ci
npx playwright install chromium   # 처음 한 번
npm run test:server               # 시험 서버 켜고 구조 넣기 (30초쯤)
npm test                          # 시험 돌리기 (30초쯤)
npm run test:server:stop          # 끄기
```

한 파일만: `npx playwright test 06`
