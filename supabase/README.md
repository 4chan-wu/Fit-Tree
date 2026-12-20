# Fitcommit Supabase

AWS/FastAPI를 제거한 뒤 사용하는 Supabase 서버 코드임.

- 앱 CRUD: Auth JWT + PostgREST + RLS
- 이미지: Storage의 `{auth.uid()}/{category}/{uuid}.jpg`
- AI 채팅: `ai-chat` Edge Function
- 결제 준비/승인: `toss-payments` Edge Function

## Edge Function 배포

Supabase CLI에 로그인한 뒤 프로젝트 루트에서 실행함.

```bash
supabase login
supabase link --project-ref iuplvspexcgvhonqgfag
supabase secrets set --env-file supabase/functions/.env
supabase functions deploy ai-chat
supabase functions deploy toss-payments
supabase functions deploy delete-account
```

`supabase/functions/.env`는 Git에 올리지 않으며 다음 키만 넣음.

```env
OPENAI_API_KEY=...
TOSS_CLIENT_KEY=...
TOSS_SECRET_KEY=...
```

Supabase가 제공하는 `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`는 Edge Function 런타임에서 자동으로 사용할 수 있으므로 위 파일에 복사하지 않음.

로그인, 옷장, 의류, 이미지 기능은 Edge Function 없이 동작함. `delete-account`는 Google Play 계정 삭제 요건을 위해 배포해야 하며, 로그인 사용자의 Storage 사진을 삭제한 뒤 Auth 사용자를 삭제함. AI 채팅과 결제 함수는 해당 기능을 실제 앱에 다시 노출할 때 배포함.

공개 배포 전 운영 Supabase에서 사용자별 RLS와 Storage 정책, Auth 사용자 삭제 시 연결 데이터의
CASCADE 마이그레이션을 확인함. 테스트 계정 두 개로 다른 계정의 의류·사진에 접근할 수 없는지 확인하고,
별도 테스트 계정 삭제 후 DB 행과 Storage 파일이 함께 사라지는지 검증함.
실제 사용자 가입에 이메일 인증을 사용한다면 운영 SMTP를 연결한 뒤 팀 외부 주소로 메일 수신을 검증함.

AI 채팅은 서버에서 기본적으로 비활성화됨. 공개하기 전에
`Backend/app/db/ai_chat_launch_hardening_migration.sql`과 `Backend/app/db/patri_conversation_migration.sql`을 순서대로 적용하고, 클라이언트의 메시지 직접 쓰기가
거부되는지 확인함. 활성화는 `AI_CHAT_ENABLED=true`를 별도로 설정했을 때에만 이뤄짐.
iOS의 AI 코디 탭은 Debug 빌드에서 표시됨. 테스트 계정으로 대화 전송과 기록 재열기를 확인한 뒤 배포용 빌드 설정에서 `FITCOMMIT_AI_CHAT_ENABLED=YES`로 활성화함.
Android에서도 Debug 빌드에서 패트리 채팅과 기록을 확인할 수 있으며, 배포 빌드에서는 Gradle 옵션 `-PenableAiChat=true`로 활성화함.
OpenAI 호출 한도는 계정당 분당 5회, 전체 UTC 하루 500회이며 초과 시 OpenAI에 요청을 보내지 않음.

### 패트리 대화 흐름

새 클라이언트는 `guided: true`와 마지막 메시지의 `previous_id`를 보냄. 빈 방은 0을 사용함.
서버가 사용자 소유의 최신 메시지에서 상태를 읽고 LangGraph로 다음 단계를 선택함.
`save_patri_turn`이 한 트랜잭션에서 두 메시지와 추천 카드를 기록함. 다른 요청이 먼저 완료된 경우 HTTP 409를 반환하므로 방을 다시 열어 기록을 갱신함.
기존 클라이언트는 계속 텍스트 응답을 받음.

옷장 추천, 교체, 저장, 체형 팁과 기본 퀴즈는 OpenAI 호출을 사용하지 않음.
자유 질문과 사진 분석은 최근 일반 대화 최대 8개를 메시지당 600자로 잘라 전달함.
홈 일정과 날씨는 연결된 기기에서 선택 문구만 만들고, 사용자가 선택한 경우에만 대화에 포함함.
저장한 코디의 스타일은 다음 스타일 선택지 순서에 반영함. 홈의 오늘 코디는 저장한 기기에 반영됨.

프로젝트 루트에서 Deno로 대화 테스트를 실행함. 모의 옷장과 모델을 사용하므로 Supabase 계정이나 API 키는 필요하지 않음.

```bash
deno test --allow-sys=homedir --allow-env --no-lock supabase/functions/ai-chat/conversation_test.ts
```

## 이메일 가입 인증

GitHub Pages에 `docs/auth/callback.html`을 배포한 뒤, 운영 Supabase의
**Authentication → URL Configuration**에서 **Site URL**과 **Redirect URLs**에
`https://4chan-wu.github.io/Fit-Commit/auth/callback.html`을 설정함. Site URL은
이동 주소를 보내지 않는 예전 앱 버전의 기본 주소로 사용됨.
Confirm sign up 메일은 Supabase가 이동 주소를 포함해 생성하는 `{{ .ConfirmationURL }}`을 사용함.
설정 후 새 인증 메일을 발급해 브라우저에서 결과를 확인하고 앱에서 로그인함.

## 홈 날씨

iOS와 Android는 동일한 `home-weather` Edge Function을 호출함. Apple Developer에서 WeatherKit
Service ID와 키를 만든 후 Supabase Secrets에 `WEATHERKIT_TEAM_ID`, `WEATHERKIT_SERVICE_ID`,
`WEATHERKIT_KEY_ID`, `WEATHERKIT_PRIVATE_KEY`를 설정하고 `supabase functions deploy home-weather`로 배포함.
개인 키는 PEM 형식으로 서버에만 저장함.

홈이 열리면 운영체제에 위치 권한을 요청하고 허용된 범위 내에서 위치를 조회함.
읍·면·동 표시에는 운영체제의 주소 변환을 사용함. 날씨 요청은 소수점 둘째 자리로 반올림한 좌표만 보내며,
좌표와 계정을 운영 DB에 기록하지 않음. 서버는 Apple 응답의 만료 시각을 넘기지 않는 짧은 메모리 캐시와
인스턴스별 호출 제한을 사용함.
