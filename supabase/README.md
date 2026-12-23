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
iOS와 Android의 Debug 및 Release 빌드에서 AI 코디 탭과 채팅 기록을 기본으로 표시함.
특정 배포 빌드에서 숨기려면 iOS는 Xcode 빌드 설정 `FITCOMMIT_AI_CHAT_ENABLED=NO`, Android는 Gradle 옵션 `-PenableAiChat=false`를 사용함.
생성 요청 한도는 계정당 분당 5회, 전체 UTC 하루 500회다. 한도를 먼저 확인하므로 초과 시 Moderation과 생성 요청 모두 전송하지 않는다. 검사 단계에서 거부되거나 실패해도 예약한 생성 요청 한도 1회가 사용된다.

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
deno test --allow-sys=homedir --allow-env --no-lock supabase/functions/ai-chat/
```

## 답변 평가와 신고 운영

새 환경에는 대화 마이그레이션 이후 [patri_feedback_migration.sql](../Backend/app/db/patri_feedback_migration.sql)을 한 번 적용한다. 운영 환경에는 1.1.1(3) 준비 과정에서 적용했다. 이전 버전 클라이언트는 기존 API를 그대로 사용할 수 있다. 새 클라이언트는 두 테이블과 PostgREST 관계가 필요하므로 앱 배포 후 테이블을 제거하지 않는다.

- `set_patri_feedback`는 사용자 JWT에서 ID를 가져온다. `p_message`에 답변 ID, `p_rating`에 up, down 또는 JSON null을 지정한다. down일 때만 `p_reason`을 추가할 수 있다. 동일한 요청을 재전송해도 평가가 두 번 뒤집히지 않는다.
- `report_patri_reply`는 `p_message`, `p_reason`과 선택 사항 `p_details`를 받는다. 성공한 신고를 다시 전송하면 기존 신고의 내용과 상태를 유지한다. 계정별 최근 10분에 5건까지 새 신고를 등록할 수 있다. 한도에 도달하면 응답에 `limited`가 true로 표시된다.
- 평가와 신고는 OpenAI 및 LangGraph 경로를 거치지 않는다. 클라이언트는 기존 100개 단위 채팅 조회에 평가와 신고를 함께 포함한다. 전송 실패 시 마지막으로 확인한 상태를 유지한다. 응답 유실 시 같은 요청의 재시도 또는 재진입으로 확정 상태를 조회한다.
- 새 자유 질문은 모델 호출 전 텍스트와 선택 사진을 한 요청으로 검사하고 모델 출력도 검사한다. 각 Moderation 시간 제한은 4.5초다. 로컬 정책 또는 안전 검사에서 차단하면 HTTP 422, 검사 불가 시 503을 반환하고 대화 턴을 저장하지 않는다. 차단한 입력을 제목에 남기지 않도록 새 앱은 최초 승인된 질문으로 서버에서 방 제목을 설정한다. 구버전은 방 생성 시 제목을 먼저 전송할 수 있다.

### Dashboard에서 신고 처리

권한 있는 운영 담당자가 Table Editor의 public.ai_message_reports에서 pending을 생성 시각순으로 확인한다. 상태를 reviewing으로 바꾼 후 필요한 경우 아래 SQL에서 메시지 ID를 해당 신고 ID로 바꿔 **신고 대상 답변 하나**만 검토한다. 원문, 사용자 ID, 설명을 외부 이슈 트래커나 일반 로그로 복사하지 않는다.

```sql
select r.message_id, r.reason, r.details, r.status, m.content as reported_reply
from public.ai_message_reports r
join public.chat_messages m on m.id = r.message_id
join public.chat_rooms c on c.id = m.chat_room_id and c.user_id = r.user_id
where r.message_id = 0 and m.sender_type = 'assistant';
```

조치 완료 시 resolved, 기각 시 dismissed로 변경한다. 검토 완료 시각은 트리거가 기록하며 다시 열면 초기화한다. 담당자와 확인 주기를 지정하고 아동 안전·긴급 위험 신고를 우선 검토한다. 반복 신고의 유형을 집계해 안전 규칙과 합성 회귀 사례를 개선한다. 별도 푸시 알림이나 자동 제재는 없다.

신고 설명은 선택 사항이고 최대 500자다. 개인정보가 포함된 설명은 검토 후 불필요한 부분을 지운다. 평가는 취소 시, 평가와 신고는 해당 메시지·방·계정 삭제 시 삭제한다. 별도 자동 만료는 없으며 제한용 시각은 계정당 최대 5개만 남고 계정 삭제 시 삭제된다. 보유 기간을 단축하려면 내부 기준과 고객 고지를 함께 갱신한다.

### 추천 품질 검토

평가를 메시지와 연결하면 원본 대화나 사진을 추출하지 않고 추천 의류와 스타일, 상황을 확인할 수 있다. 아래 쿼리는 관리자용 예시이며 행을 저장하거나 모델에 전달하지 않는다. 카드를 저장하지 않은 과거 대화에는 추천 ID가 없을 수 있다. CLIP 벡터는 기존 소유자 검증을 거친 의류 ID로만 연결한다.

```sql
with rated as (
    select f.user_id, f.message_id, f.rating, f.reason, m.patri
    from public.ai_message_feedback f
    join public.chat_messages m on m.id = f.message_id
    join public.chat_rooms r on r.id = m.chat_room_id and r.user_id = f.user_id
    where m.sender_type = 'assistant' and m.patri is not null
), linked as (
    select f.*, item ->> 'id' as clothing_id
    from rated f cross join lateral jsonb_array_elements(f.patri->'items') item
    union all
    select f.*, rec.id from rated f
    cross join lateral jsonb_array_elements_text(f.patri->'recommended_ids') rec(id)
)
select l.message_id, l.rating, l.reason, l.patri->>'style' as style,
       l.patri->>'occasion' as occasion, c.id, (v.clothing_id is not null) as has_clip
from linked l
join public.clothes c on c.id::text=l.clothing_id and c.user_id=l.user_id and c.deleted_at is null
left join fitcommit_private.closet_clip v on v.clothing_id=c.id;
```

격리 SQL 테스트는 테스트용 Node 환경에만 `@electric-sql/pglite`를 설치하고 `node supabase/tests/patri_feedback.mjs`로 실행한다. 앱·Edge Function에는 해당 의존성이 필요하지 않다.

## 이메일 가입 인증

GitHub Pages에 `docs/auth/callback.html`을 배포한 뒤, 운영 Supabase의
**Authentication → URL Configuration**에서 **Site URL**과 **Redirect URLs**에
`https://4chan-wu.github.io/Fit-Tree/auth/callback.html`을 설정함. Site URL은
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

### 홈 대기질 표시

Supabase Secrets에 `OPENWEATHER_API_KEY`를 설정하고 `supabase functions deploy home-weather`로 배포하면
기존 날씨 요청에서 반올림한 위도·경도를 [OpenWeather](https://openweathermap.org/api/air-pollution)에도 전송함.
활성화 전에 위치정보 처리 안내와 제공자 이용 조건을 확인함.
응답의 `airQualityIndex`는 OpenWeather 기준 1~5(좋음, 양호, 보통, 나쁨, 매우 나쁨)이며 국내 통합대기환경지수와 다름.
키 미설정, 2초 초과, 조회 실패 시 null을 반환하고 앱은 대기질 항목과 해당 출처만 숨김.
홈의 ‘오늘의 추천 코디’ 배너에서 ‘코디하러 가기’를 누르면 패트리 탭으로 이동함. AI 코디 기능이 꺼진 빌드에서는 기존대로 옷장으로 이동함.
