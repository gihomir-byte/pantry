# 카카오·애플·구글 로그인 켜는 법

앱 코드는 이미 다 들어가 있어요. 아래에서 **Supabase에 키를 넣고 켜기만 하면** 시작 화면에 버튼이 저절로 나타나요. (앱을 다시 고치거나 다시 배포할 필요 없어요.)

모든 작업은 아이패드나 PC의 인터넷 창에서 할 수 있어요. 맥은 필요 없어요.

- Supabase 프로젝트 주소: `https://suigjjecubdwhzgyqfss.supabase.co`
- 로그인 돌려받는 주소(Callback URL): `https://suigjjecubdwhzgyqfss.supabase.co/auth/v1/callback`

---

## 0단계. Supabase 기본 설정 (5분, 지금 바로)

1. supabase.com 에 fridzip.help@gmail.com 으로 들어가서 냉큼 프로젝트를 열어요.
2. 왼쪽 **Authentication → URL Configuration**
   - Site URL: `https://fridzip.com`
   - Redirect URLs에 두 줄을 넣어요.
     - `https://fridzip.com/**`
     - `kr.naengkeum.app://login` (스토어 앱이 로그인 뒤 앱으로 돌아오는 주소)
3. **Authentication → Sign In / Providers → Email**
   - Minimum password length: `8`
   - Password requirements: `Letters and digits`
   - (추천) **Confirm email 끄기**: 끄면 메일 인증 없이 바로 시작해요. 대신 이메일을 잘못 적으면 비밀번호 찾기를 못 해요. 카카오 로그인이 주 버튼이라 끄는 쪽을 추천해요.

## 1단계. 카카오 로그인 (20분, 지금 바로)

1. developers.kakao.com 에 카카오 계정으로 로그인 → **내 애플리케이션 → 애플리케이션 추가하기**
   - 앱 이름: `냉큼` / 회사명: `냉큼` / 아이콘: 앱 아이콘(I3)
2. **앱 키**에서 **REST API 키**를 복사해 둬요.
3. **플랫폼 → Web 플랫폼 등록**: `https://fridzip.com`
4. **카카오 로그인**
   - 활성화 설정: **ON**
   - Redirect URI: `https://suigjjecubdwhzgyqfss.supabase.co/auth/v1/callback`
5. **카카오 로그인 → 동의항목**
   - 닉네임: 필수 동의 / 프로필 사진: 선택 동의
   - 카카오계정(이메일): 사업자 등록증이 나오면 **비즈 앱으로 전환**한 뒤 "선택 동의"로 켜요. 그 전에는 꺼 둬도 돼요.
6. **카카오 로그인 → 보안 → Client Secret 코드 생성**, 활성화 상태를 **사용함**으로. 코드를 복사해 둬요.
7. Supabase로 돌아와서 **Authentication → Sign In / Providers → Kakao**
   - Enable: ON
   - REST API Key (Client ID): 2번의 REST API 키
   - Client Secret: 6번의 코드
   - **Allow users without an email: ON** (이메일 동의를 아직 못 받을 때 꼭 켜기)
   - Save
8. fridzip.com 을 새로 열면 노란 **카카오로 시작하기** 버튼이 보여요.

안 될 때: 화면에 `KOE205`가 보이면 5번 동의항목에서 이메일을 켜지 않았는데 이메일을 요구한 거예요. 7번의 "Allow users without an email"을 켜거나 비즈 앱 전환 뒤 이메일 동의를 켜 주세요.

## 2단계. 애플 로그인 (애플 개발자 계정이 생긴 뒤, 아이폰 출시 전에 꼭)

아이폰 앱에 카카오·구글 로그인을 넣으면 애플 로그인도 꼭 같이 넣어야 심사를 통과해요. 애플 개발자 계정(D-U-N-S 받은 뒤 가입)이 생기면 그때 해요. 이 단계는 그때 같이 해 드릴게요.

필요한 것: Services ID(`kr.naengkeum.app.login`), Sign in with Apple 키(.p8 파일), Team ID, Key ID → Supabase **Providers → Apple**에 넣기. 비밀 값은 6개월마다 새로 만들어 넣어야 해요.

자세한 순서는 `docs/store-setup.md`의 1-1, 1-2, 3-3에 있어요. 아이폰 앱에서는 웹 창 대신 아이폰 기본 애플 로그인 창(Face ID)이 떠요.

## 3단계. 구글 로그인 (선택)

1. console.cloud.google.com → 새 프로젝트 `Fridzip`
2. **API 및 서비스 → OAuth 동의 화면**: 앱 이름 `냉큼(Fridzip)`, 지원 메일 fridzip.help@gmail.com, 앱 도메인 fridzip.com, 개인정보처리방침 `https://fridzip.com/privacy.html`
3. **사용자 인증 정보 → OAuth 클라이언트 ID 만들기 → 웹 애플리케이션**
   - 승인된 리디렉션 URI: `https://suigjjecubdwhzgyqfss.supabase.co/auth/v1/callback`
4. 클라이언트 ID와 보안 비밀번호를 Supabase **Providers → Google**에 넣고 Enable.

구글 버튼은 카카오톡 안 브라우저에서는 구글이 막아서 자동으로 숨겨요.

---

## 앱이 어떻게 동작하나요

- 시작 화면: 카카오 → Apple(아이폰·웹) → Google → 이메일 순서. Supabase에서 켠 것만 보여요. 하나도 안 켜면 지금처럼 이메일 버튼만 보여요.
- 로그인되면 "우리 집 냉장고"를 바로 만들고 홈으로 가요. 이름 짓기·양념 고르기·가족 부르기 화면은 없어졌어요. (양념은 홈의 "시작하려면" 카드, 가족 부르기는 메뉴에서)
- 초대 링크로 들어온 사람은 로그인하면 바로 가족 냉장고 확인 화면으로 가요. 링크가 안 되면 시작 화면의 "초대 코드를 받았어요"로 코드를 넣어요.
- 이메일 가입 비밀번호: 8자 이상, 영문과 숫자 섞기. 예전에 6자로 가입한 사람도 로그인은 그대로 돼요.
- "비밀번호를 잊었어요"를 누르면 메일이 가고, 링크를 누르면 새 비밀번호를 정하는 화면이 떠요.
- 스토어 앱: 로그인 창을 앱 안 브라우저로 열고, 끝나면 `kr.naengkeum.app://login`으로 앱에 돌아와요.

## 카카오톡 공유 켜는 법
초대 화면의 [카카오톡으로 공유하기]를 누르면 카카오톡이 바로 열리게 해요. 로그인할 때 만든 카카오 앱(ID 1674209)을 그대로 써요.
1. developers.kakao.com → 내 앱 → **앱 → 플랫폼 키 → JavaScript 키**를 눌러 **JavaScript SDK 도메인**에 `https://fridzip.com` 을 넣고 저장
2. **앱 → 제품 링크 관리**의 웹 도메인에 `https://fridzip.com` 을 넣고 저장
3. JavaScript 키를 `config.js` 의 `KAKAO_JS_KEY` 에 넣기 (브라우저에 보여도 되는 키예요. REST API 키나 Admin 키, Client Secret 은 넣지 않아요)

키가 비어 있으면 친구 추천은 [공유하기], 가족 초대는 [초대장 보내기]로 보이고 휴대폰의 공유 창이 열려요. 스토어 앱이나 fridzip.com 이 아닌 주소에서도 그래요.
