# 앱 심사 준비 (애플 먼저)

## 1. 심사용 계정 만들기
1. 심사용 이메일을 하나 정해요. (예: fridzip.help+review@gmail.com — 받은 메일은 원래 메일함으로 와요)
2. fridzip.com 에서 그 이메일로 가입하고, 메일로 온 인증을 눌러요.
3. `supabase/review/demo_fridge.sql` 맨 위 이메일을 바꾸고 Supabase SQL Editor 에서 Run 해요.
4. 로그인해서 "심사용 냉장고"에 재료 11개, 장보기 3개가 보이는지 확인해요.
5. App Store Connect > 앱 심사 정보 > 로그인 정보에 이메일과 비밀번호를 적어요.

비밀번호는 저장소나 채팅에 적지 말고 App Store Connect 에만 적어요.

## 2. 심사 메모 (App Store Connect "메모"에 붙여 넣기)

```
Naengkeum (Fridzip) is a shared fridge app for families in Korea. The UI is in Korean.

Demo account: (email/password above). It already has a fridge named "심사용 냉장고"
with sample ingredients and a shopping list.

Main features
- Fridge tab: ingredients sorted by what to eat first.
- Shopping tab (장보기): checked items move into the fridge.
- Recipes tab (레시피): recipes using what is in the fridge.
- Add by photo (사진으로 넣기): reads a receipt photo with Google's AI.
  Before the first photo or recipe link is sent, the app shows a consent screen
  naming the recipient (Google LLC, USA). Consent can be withdrawn in
  내 정보 > 내 계정 > 동의 거두기.
- Baby food (이유식): optional. Baby allergy/reaction info is health data, so the app
  asks for separate consent before saving it.

Account deletion: 내 정보 > 내 계정 > 계정 지우기 (deletes immediately).
Privacy policy: https://fridzip.com/privacy.html
Sign-up is for ages 14+ (checkbox on the sign-up screen).
No in-app purchases in this version.
```

## 3. 심사 때 확인하는 것과 앱에 넣은 것

| 애플이 보는 것 | 앱에 넣은 것 |
|---|---|
| 정보를 다른 회사 AI로 보내기 전 동의 (5.1.2) | 사진으로 넣기·링크로 가져오기 처음 쓸 때 동의 화면, 내 계정에서 거두기 |
| 건강 정보 따로 동의 | 아기 정보를 처음 넣을 때 따로 동의 |
| 나이 | 가입할 때 "만 14세 이상" 칸 |
| 계정 지우기 (5.1.1(v)) | 내 계정 > 계정 지우기 |
| 개인정보 처리방침 | 가입 화면·서비스 정보에 링크, 국외 이전 표 포함 |
| 인터넷이 없을 때 빈 화면이 아니어야 함 (4.2) | "인터넷이 끊겼어요" 화면과 위쪽 알림 줄 |
