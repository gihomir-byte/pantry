// Supabase Dashboard > Project Settings > API에서 값을 복사하세요.
// anon/publishable key는 브라우저 공개용 키입니다. service_role 키는 절대 넣지 마세요.
window.APP_CONFIG = {
  SUPABASE_URL: "https://suigjjecubdwhzgyqfss.supabase.co",
  SUPABASE_ANON_KEY: "sb_publishable_G9bdb8IVNpV6Ai5I-iuj0w_TY4ajU2X",
  // 카카오·애플·구글 로그인 버튼은 Supabase(Authentication > Sign In / Providers)에서 켜면 저절로 나타나요.
  // 스토어 앱 안에서 초대 링크·메일 링크·개인정보 처리방침을 열 웹 주소예요.
  // 도메인을 사면 여기만 바꾸면 돼요. (끝에 / 없이)
  WEB_URL: "https://fridzip.com",
  // 카카오톡 공유에 쓰는 JavaScript 키 (공개용). 비어 있으면 [카카오톡으로 공유하기] 대신 [공유하기]가 보여요. 켜는 법: docs/login-setup.md
  KAKAO_JS_KEY: "91587f4fc58b37645140b0af70de568c",
  // 구독 켜기. 구독 없이 출시해서(2026-12-31 사용자 결정) 꺼 뒀어요. 켜면 三 메뉴에 냉장고 구독이 다시 보여요. 약관·소개·개인정보 글도 같이 되돌려야 해요.
  SUBSCRIPTION_ON: false,
  // 구독 결제(RevenueCat) 공개 키. RevenueCat > Project settings > API keys 의 앱별 Public API key (appl_ 로 시작).
  // 비어 있으면 앱 구독 화면에 "곧 열려요"로 보여요. 비밀 키(sk_)는 절대 여기 넣지 않아요.
  REVENUECAT_IOS_KEY: "",
  REVENUECAT_ANDROID_KEY: "",
  // 스토어 후기 쓰기 주소. 앱이 스토어에 올라간 뒤 넣으면 그 앱의 三 메뉴에 [스토어에 후기 쓰기]가 나타나요. 비어 있으면 안 보여요.
  // 아이폰: https://apps.apple.com/app/id앱번호?action=write-review
  // 안드로이드: https://play.google.com/store/apps/details?id=kr.naengkeum.app
  STORE_REVIEW_URL_IOS: "",
  STORE_REVIEW_URL_ANDROID: "",
  // 웹 알림(웹 푸시) 공개 키. 짝이 되는 비밀 키는 Supabase Secrets(VAPID_PRIVATE_KEY)에만 있어요.
  VAPID_PUBLIC_KEY: "BL4CoE29lydtIXGtj77K1F_Cc5P3VyKNErVTFroUzGPmNUY9RIwpzw8s85vNhvA0cewrbu450gWIYXAJY1uWk3w"
};
