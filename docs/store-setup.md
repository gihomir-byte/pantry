# 구독 결제·애플 로그인 켜는 법 (애플 개발자 계정이 생긴 뒤)

> **2026-12-31 사용자 결정: 구독 없이 출시해요.** 이 글의 구독 부분은 나중에 구독을 열 때만 봐요 (`config.js`의 `SUBSCRIPTION_ON`). 애플 로그인 부분은 그대로 필요해요.

앱 코드는 다 들어가 있어요. 계정이 생기면 아래 순서대로 **설정만** 하면 돼요.
모두 아이패드의 인터넷 창에서 할 수 있어요. 맥은 필요 없어요.

순서: ① 애플 → ② RevenueCat → ③ Supabase → ④ 앱 키 넣고 빌드 → ⑤ 시험 결제

---

## 0. 지금 바로 해 둘 것 (계정 없이도 돼요)

1. **서버 SQL 실행**: `naengkeum-sql/구독_설치.sql`(= `supabase/migrations/20261217_subscriptions.sql`)을
   Supabase **SQL Editor**에 붙여 넣고 Run. 여러 번 실행해도 괜찮아요.
   - 실행해도 지금 앱에는 아무 변화가 없어요. 구독한 냉장고가 아직 없으니까요.
   - 실행한 뒤 `tests/db/서버구조_뽑기.sql`로 서버 구조를 다시 받아 두면 시험이 정확해져요.
2. **스토어에 적을 주소** (PR을 합치면 바로 열려요)
   - 지원 URL(필수): `https://fridzip.com/about.html`
   - 마케팅 URL(선택): `https://fridzip.com/about.html`
   - 개인정보 처리방침 URL(필수): `https://fridzip.com/privacy.html`
   - 이용약관(EULA): `https://fridzip.com/terms.html` → App Store Connect 앱 설명 맨 아래에 이 주소를 한 줄 적어요.

## 1. 애플 (developer.apple.com, App Store Connect)

### 1-1. 앱 ID에 기능 켜기
Certificates, Identifiers & Profiles → Identifiers → `kr.naengkeum.app`
- **Sign In with Apple** 체크 (Enable as a primary App ID)
- **In-App Purchase**는 처음부터 켜져 있어요
- 저장하면 Codemagic이 쓰는 프로필을 다시 만들어야 해요 (Codemagic → Code signing → 프로필 다시 가져오기)

### 1-2. 애플 로그인용 키 (Supabase에 넣을 것)
1. Identifiers → **+** → **Services IDs** → 이름 `냉큼 로그인`, ID `kr.naengkeum.app.login`
   - Sign In with Apple 켜고 Configure: Primary App ID `kr.naengkeum.app`,
     Domains `suigjjecubdwhzgyqfss.supabase.co`, Return URL `https://suigjjecubdwhzgyqfss.supabase.co/auth/v1/callback`
2. Keys → **+** → 이름 `냉큼 애플 로그인`, **Sign in with Apple** 체크 → Configure에서 `kr.naengkeum.app` → 만들기
   - `.p8` 파일을 **한 번만** 받을 수 있어요. 잘 보관해요 (채팅·저장소에 올리지 않아요).
   - **Key ID**(10글자)와 오른쪽 위 **Team ID**(10글자)를 적어 둬요.

### 1-3. 구독 상품 만들기 (App Store Connect → 앱 → 구독)
1. **구독 그룹** 만들기: 이름 `냉장고 구독`
2. 그 안에 **구독** 만들기
   - 참조 이름 `냉장고 구독 1개월`, 제품 ID **`naengkeum_monthly`**
   - 기간 **1개월**, 가격 **₩4,900** (대한민국 기준, 나머지 나라는 자동. 2026-12-26에 5,900원에서 바꿈)
   - 현지화(한국어): 표시 이름 `냉장고 구독`, 설명 `가족 모두 사진으로 넣기·레시피 담기를 넉넉하게`
   - 심사용 사진: 앱의 三 메뉴 → 냉장고 구독 화면을 찍어서 올려요
3. **프로모션 오퍼**(구독 중인 사람의 포인트 쿠폰용): 구독 → 프로모션 오퍼 → **+**
   - 참조 이름 `포인트 한 달 무료`, **오퍼 ID `free_month`** (앱이 이 이름을 찾아요), 무료 1개월
4. **오퍼 코드**(아직 구독 안 한 사람의 포인트 쿠폰용): 구독 → 오퍼 코드 → **+**
   - 이름 `POINT_FREE_MONTH`, 대상 **신규 구독자**, 무료 1개월, **1회용 코드** 500개
   - **코드 끝나는 날은 만든 날부터 60일 안으로** 잡아요. (앱은 코드를 받고 60일이 지나도록 못 쓴 쿠폰을 포인트로 돌려줘요. 그때 코드가 살아 있으면 두 번 받을 수 있어서요)
   - 예전에 구독한 적 있는 애플 계정은 코드 대신 3번 프로모션 오퍼로 저절로 가요.
   - 받은 CSV의 코드를 Supabase **Table Editor → store_offer_codes** 의 `code` 칸에 넣어요 (Import data from CSV).
   - 코드가 다 떨어지면 앱이 "쿠폰 코드를 준비하고 있어요"라고 말해요. 코드는 분기마다 새로 만들 수 있어요.
5. **결제 유예 기간(Billing Grace Period)은 꺼 둬요.** (결정: 결제가 실패하면 바로 구독이 아니에요)
6. **App Store 서버 알림 V2** 주소는 RevenueCat이 알려 주는 주소를 넣어요 (2-3).
7. 사용자 및 액세스 → 통합 → **인앱 구매 키(In-App Purchase Key)** 만들기 → `.p8` 받기 (RevenueCat에 넣을 것)
8. 계약·세금·은행 정보 → **유료 앱 계약**에 서명하고 계좌를 넣어요. 이게 없으면 결제가 안 돼요.

## 2. RevenueCat (app.revenuecat.com)

1. fridzip.help@gmail.com 으로 가입 → 프로젝트 `냉큼` 만들기
2. **Apps → + App Store**: 번들 ID `kr.naengkeum.app`, 1-3의 7번 인앱 구매 키(.p8)·Key ID·Issuer ID 넣기
   - 앱 공유 비밀(App-Specific Shared Secret)도 App Store Connect에서 만들어 넣어요
3. **App Store 서버 알림**: RevenueCat 화면에 나온 주소를 App Store Connect → 앱 정보 → App Store 서버 알림(운영·샌드박스 둘 다)에 넣어요
4. **Products**: `naengkeum_monthly` 가져오기
5. **Entitlements**: + → 이름 **`fridge`** → `naengkeum_monthly` 붙이기 (앱과 서버가 이 이름을 봐요)
6. **Offerings**: `default` 만들고 **Monthly** 자리에 `naengkeum_monthly` 넣기 → Current로
7. **Project settings → Transfer behavior**: **`Keep with original App User ID`** 로 바꿔요.
   - 구독이 냉장고에 붙어 있어서, 같은 애플 계정으로 다른 냉장고를 열었을 때 구독이 몰래 옮겨 가지 않게 해요.
   - 휴대폰을 바꿔도 같은 냉장고에서 [구독 다시 불러오기]를 누르면 그대로 돌아와요.
8. **API keys**
   - 앱용 공개 키(`appl_`로 시작) → 4번에서 config.js에 넣어요
   - **Secret API key**(`sk_`로 시작, V1) 하나 만들기 → 3번에서 Supabase에 넣어요. 저장소·채팅에 올리지 않아요.
9. **Integrations → Webhooks → +**
   - URL: `https://suigjjecubdwhzgyqfss.supabase.co/functions/v1/store-webhook`
   - Authorization header value: 아무 긴 글자(예: 비밀번호 만들기로 40자) → 3번에서 같은 값을 넣어요
   - 환경: Production and Sandbox 둘 다 (애플 심사는 샌드박스 결제예요)
   - 저장 뒤 **Send test event** → `{"ok":true,"test":true}`가 오면 연결 성공

## 3. Supabase

1. **Edge Functions → store-webhook 배포** (클로드가 파일을 드려요: `naengkeum-functions-1217/store-webhook_index.ts`)
   - **Verify JWT 끄기** (RevenueCat은 로그인 토큰이 없어요)
2. **Edge Functions → Secrets**
   - `REVENUECAT_WEBHOOK_AUTH`: 2-9의 Authorization header value와 같은 값
   - `REVENUECAT_SECRET_KEY`: 2-8의 `sk_` 키
3. **Authentication → Sign In / Providers → Apple → Enable**
   - Client IDs: `kr.naengkeum.app,kr.naengkeum.app.login` (쉼표로 둘 다)
   - Secret Key: 1-2의 .p8·Key ID·Team ID로 만든 값 (Supabase 화면의 안내대로 만들어요. **6개월마다 새로** 만들어 넣어야 웹 애플 로그인이 안 끊겨요. 아이폰 앱 안 애플 로그인은 이 값이 없어도 돼요)
   - 켜면 시작 화면에 [Apple로 시작하기]가 저절로 나타나요 (안드로이드에서는 숨겨요)

## 4. 앱 키 넣고 빌드

1. 클로드에게 2-8의 `appl_` 공개 키를 알려 주면 `config.js`의 `REVENUECAT_IOS_KEY`에 넣어 PR을 올려요.
   (공개 키라서 앱에 들어가도 괜찮아요. `sk_` 비밀 키는 절대 알려 주지 마세요.)
2. Codemagic → **아이폰 앱 → TestFlight** 빌드.

## 5. 시험 결제 (샌드박스, 돈 안 나가요)

1. App Store Connect → 사용자 및 액세스 → **Sandbox → 테스터 +** (새 메일 주소로)
2. 아이폰 설정 → App Store → 맨 아래 **샌드박스 계정**에 로그인
3. TestFlight 냉큼 → 三 메뉴 → **냉장고 구독** → [월 ₩4,900로 구독하기]
4. 몇 초 뒤 "이 냉장고는 구독 중이에요"가 보이면 성공. 같은 냉장고 가족 폰에서도 구독 중으로 보여요.
5. 샌드박스에서는 한 달이 5분이라 5분마다 갱신돼요. 해지하면 몇 분 뒤 "무료"로 돌아오는지 봐요.

## 6. 스토어에 올라간 뒤: 후기 쓰기 줄 켜기

- `config.js`의 `STORE_REVIEW_URL_IOS`에 `https://apps.apple.com/app/id앱번호?action=write-review`를 넣고 새로 빌드해요.
  앱번호는 App Store Connect → 앱 정보 → Apple ID(숫자)예요. 안드로이드는 `STORE_REVIEW_URL_ANDROID`예요.
- 그러면 스토어 앱의 三 메뉴 맨 아래에 [스토어에 후기 쓰기]가 나타나요. 후기에는 포인트를 주지 않아요(스토어 규칙).

## 앱이 어떻게 동작하나요

- 구독은 **냉장고에 붙어요**. RevenueCat 사용자 번호 = 냉장고 번호. 가족 누구나 결제할 수 있고, 가족 모두 혜택을 받아요.
- 결제 → 애플 → RevenueCat → `store-webhook` → 서버 표 `household_subscriptions`. 앱은 서버 표만 믿어요.
- 구독 중이면 무료 횟수 숫자가 사라지고 사진으로 넣기·레시피 담기를 넉넉하게 써요.
- 구독이 끝나거나 결제가 실패하면 그 시각에 바로 무료로 돌아가요. 재료·기록은 그대로예요.
- 포인트 쿠폰: 구독 중이면 [쿠폰으로 다음 달 0원 만들기](프로모션 오퍼 `free_month`), 구독 전이면 [쿠폰으로 한 달 무료 시작하기](1회용 코드). 0원이 안 되고 돈이 나가면 4,900P를 저절로 돌려줘요.
- 웹(fridzip.com)에서는 구독 안내만 보이고 결제는 아이폰 앱에서만 해요.
- 쿠폰을 쓸 때 서버에서 먼저 쿠폰을 잡아 두고 애플 결제 창을 열어요. 창을 닫으면 쿠폰이 그대로 돌아와요.
- 냉장고에서 나가거나 계정을 지울 때, 구독은 아이폰 설정에서 따로 해지해야 한다고 알려 줘요.
- 샌드박스(시험) 결제도 진짜 냉장고를 구독 중으로 만들어요. 애플 심사가 샌드박스로 결제하기 때문이에요. TestFlight를 아무에게나 공개하지 않으면 괜찮아요.

## 알아 둘 점

- **애플 계정 하나로는 한 번에 냉장고 하나만 구독**할 수 있어요 (애플 규칙: 같은 구독 그룹은 하나만).
  다른 냉장고에서 같은 애플 계정으로 구독하려 하면 앱이 "이 애플 계정은 이미 다른 냉장고를 구독하고 있어요"라고 알려 줘요.
  냉장고 2개를 다 구독하려면 다른 가족의 애플 계정으로 결제하면 돼요. 많이 필요하면 "두 번째 냉장고" 상품을 따로 만들 수 있어요.
  구독을 다른 냉장고로 옮기고 싶다는 문의가 오면 RevenueCat 화면에서 직접 옮겨요.
- **구독자 한도**(영수증 하루 20번, 레시피 한 달 300개)는 아직 서버에 없어요. 지금은 구독하면 운영자 계정처럼 넉넉해요. 출시 전에 따로 넣어요.
- **애플 로그인으로 가입한 사람이 계정을 지울 때** 애플 토큰을 되돌리는(revoke) 일은 아직 없어요. 애플이 권장하는 것이라 출시 전에 넣는 게 좋아요.
- **안드로이드(구글 결제)**는 나중에: RevenueCat에 Play Store 앱 추가, `REVENUECAT_ANDROID_KEY` 넣기, `AndroidManifest.xml`의 `launchMode`를 `singleTop`으로.
- **통신판매업 신고**: 일반과세자라서 출시(구독 판매) 전에 정부24에서 신고해요. 신고번호(사업자등록번호와 다른 번호)를 이용약관·소개 페이지 아래 사업자 정보 줄에 넣어요.
