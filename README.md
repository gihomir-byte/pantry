# 냉큼 — 버리기 전에, 냉큼 (단일 HTML PWA + Supabase)

기존 `index.html` 화면을 유지하면서 PWA 설치와 Supabase 기반 가족 공유를 붙인 시작 패키지입니다.

## 포함 파일
- `index.html`: 기존 저장고 화면 + 로그인/가족 공유 연동 코드
- `manifest.json`: 홈 화면 설치 정보
- `service-worker.js`: 앱 화면 리소스 캐시
- `icons/`: PWA 아이콘
- `config.js`: Supabase 프로젝트 연결 정보 입력
- `supabase-setup.sql`: 인증 사용자/가족 공간/초대 코드/공유 데이터 테이블 및 RLS 정책

## 1. Supabase 설정
1. https://supabase.com 에서 무료 프로젝트를 만듭니다.
2. 프로젝트의 **SQL Editor**를 열고 `supabase-setup.sql` 전체를 실행합니다.
3. **Project Settings → API**에서 Project URL과 anon/publishable key를 확인합니다.
4. `config.js`의 `SUPABASE_URL`, `SUPABASE_ANON_KEY` 값을 교체합니다.
   - 브라우저에 공개 가능한 anon/publishable key만 사용하세요.
   - `service_role` 키는 절대 `config.js`나 HTML에 넣지 마세요.
5. Supabase **Authentication → URL Configuration**에서 Site URL과 Redirect URLs에 실제 Vercel 배포 주소를 등록합니다.
6. 이메일 인증을 켜두었다면 회원가입 메일을 확인한 후 로그인합니다. 테스트 단계에서는 Supabase Auth의 이메일 발송/확인 설정을 확인하세요.

## 2. Vercel 배포
1. 압축을 풀고 파일 전체를 기존 프로젝트의 배포 루트에 넣습니다.
2. `index.html`, `manifest.json`, `service-worker.js`, `config.js`, `icons/`가 같은 루트 기준으로 배포되는지 확인합니다.
3. 기존 프로젝트에 파일을 덮어쓰기 전에 원본을 백업하세요.
4. GitHub 연결 프로젝트라면 파일을 저장소에 반영하고 push합니다. Vercel이 새 배포를 완료하면 주소로 접속합니다.
5. Vercel이 단일 HTML 직접 업로드 방식이라면 기존 업로드 경로에 이 폴더의 전체 파일을 함께 배포합니다.

## 3. 가족이 함께 쓰기
1. **6자리 초대 코드 켜기 (한 번만):** Supabase **SQL Editor**에서 `supabase/migrations/20261125_naengkeum_invite.sql` 전체를 실행합니다. 실행 전에는 예전 12자리 초대 코드로 동작합니다.
2. 만드는 사람: 이메일로 시작하기 → 우리 집 냉장고 만들기 → 이름 짓기 → 카카오톡으로 초대장 보내기
3. 초대받은 가족: 초대장 링크 열기 → 이메일로 시작하기 → 가족 냉장고 들어가기 (링크가 안 열리면 ‘초대받았어요’에서 초대 코드 입력)
4. 카카오 로그인은 카카오 개발자 앱 등록과 Supabase Kakao 설정 후 `config.js`의 `KAKAO_LOGIN`을 `true`로 바꾸면 켜집니다.

## 4. PWA 설치
- Android: Chrome에서 배포 주소 열기 → 메뉴 → 앱 설치 또는 홈 화면에 추가
- iPhone: Safari에서 배포 주소 열기 → 공유 → 홈 화면에 추가
- 앱 업데이트 후 캐시가 오래 남으면 브라우저를 완전히 닫았다 다시 열거나 사이트 데이터를 새로고침하세요.

## 5. 레시피 링크 가져오기 켜기 (한 번만)
내 레시피북에 유튜브·인스타·블로그 링크를 넣으면 AI가 재료와 순서를 정리해요. 이 기능은 Supabase 함수 하나가 필요해요.
1. Supabase **Edge Functions → Deploy a new function → Via Editor**를 엽니다.
2. 함수 이름을 `recipe-from-link`로 짓고, `supabase/functions/recipe-from-link/index.ts` 내용을 통째로 붙여 넣은 뒤 **Deploy**를 누릅니다.
3. 영수증 인식(`receipt-ocr`)에 쓰는 `GEMINI_API_KEY`를 그대로 쓰니 따로 넣을 키는 없어요.
- 배포 전에는 앱에서 "지금은 링크로 가져올 수 없어요"가 나오고, [직접 쓰기]로만 저장할 수 있어요.
- 예전 식품안전나라 레시피 표(`recipes_external`)는 이제 앱에서 쓰지 않아요. 지워도 되고 그대로 둬도 돼요.

## MVP 범위와 주의사항
- 기존 데이터는 각 브라우저의 localStorage에 있었습니다. 새 가족 공간을 처음 만들 때는 **그 기기에서 보이던 데이터**가 공유 저장소의 초기 데이터로 올라갑니다. 다른 기기에 있던 데이터가 자동 병합되지는 않습니다.
- 공유 데이터는 MVP 편의를 위해 하나의 JSON 상태 레코드로 저장합니다. 두 사람이 같은 순간에 서로 다른 내용을 수정하면 마지막 저장이 앞선 변경을 덮을 수 있습니다. 본격 사용 전 테스트하고, 다음 단계에서는 식재료/장보기/식단을 개별 테이블로 분리하고 변경 이력을 두는 것이 좋습니다.
- 현재 로그인 사용자의 첫 번째 가족 공간 하나를 기본 연결합니다. 여러 가족 공간 전환은 후속 기능입니다.
- 오프라인 중 입력한 변경사항은 서버 동기화가 되지 않습니다. 앱 화면 캐시와 데이터 동기화는 별개입니다.
- 브라우저에서 Supabase JS를 CDN으로 불러옵니다. 최초 로딩 및 로그인에는 인터넷 연결이 필요합니다.
- 이메일/비밀번호 인증을 사용하며, 비밀번호 재설정/초대 링크 딥링크/푸시 알림은 아직 구현하지 않았습니다.
- RLS 정책은 가족 구성원만 해당 가족 데이터에 접근하도록 제한합니다. 실제 공개 전 Supabase의 Auth/RLS 테스트를 권장합니다.

## 6. 출시 준비 (한 번만)
1. Supabase **SQL Editor**에서 `supabase/migrations/20261130_launch_ready.sql` 전체를 붙여 넣고 **Run** 합니다.
   - AI 횟수 제한(지금은 냉장고마다 한 달에 얼음 20개, 레시피와 사진이 같이 씀), 가족 동시 저장 합치기, 계정 지우기가 켜져요.
   - 횟수를 바꾸려면 `supabase/migrations/20261231_extra_uses.sql`의 `nk_uses` 숫자를 바꾸고 다시 실행해요. (표에서만 바꾸면 이 SQL을 다시 실행할 때 20개로 돌아가요)
2. **Edge Functions**에서 `receipt-ocr`, `recipe-from-link`를 열고, 저장소의 같은 이름 파일 내용으로 통째로 바꾼 뒤 **Deploy** 합니다. (SQL을 먼저 실행하세요)
3. `privacy.html`의 `[운영자 이름]`, `[연락 이메일]`, `[서버 지역]`을 실제 값으로 바꿉니다. 서버 지역은 Supabase **Project Settings → General**에서 볼 수 있어요.

## 7. 스토어 앱 만들기 (Capacitor)
웹 화면(`index.html`)을 그대로 앱 안에 넣어요. 웹(Vercel)은 지금처럼 동작해요.
- 처음 한 번: `npm install`
- 웹 화면을 고친 뒤: `npm run app:sync` (www/ 로 복사하고 android·ios 폴더에 반영)
- 안드로이드: `npm run app:android` → Android Studio가 열리면 ▶ 실행 (Android Studio 필요)
- 아이폰: `npm run app:ios` → Xcode가 열리면 ▶ 실행 (Mac과 Xcode 필요)
- 앱 안에서는 초대 링크·메일 링크·개인정보 처리방침이 `config.js`의 `WEB_URL` 주소로 열려요. 도메인을 사면 이 값만 바꾸세요.
- 앱 아이콘: 1024×1024 PNG를 `assets/icon.png`로 넣고 `npx @capacitor/assets generate` 를 실행하면 두 앱 아이콘이 만들어져요.
