# Fit-Tree 1.1.1 (3) 패트리 평가·신고 및 안전 검사

2026-12-21 확인. 사용자가 지정한 최종 버전은 Android와 iOS 모두 1.1.1 (3)이다. 운영 Supabase에 추가 마이그레이션을 적용하고 JWT 검증을 유지한 ai-chat v7을 배포했다. 앱 업로드, 공개 웹사이트 게시, Git 커밋·Push·PR은 하지 않았다.

## 1. 구현과 코드 위치

| 기능 | 파일 | 구현 |
|---|---|---|
| Android 메시지 하단 | AIChatActivity.java, ChatMessageAdapter.java, ReplyActions.java, ChatMessage.java | 서버 ID가 있는 assistant 답변에만 48dp 버튼을 표시한다. 항목별 갱신으로 기존 RecyclerView와 이미지 캐시를 유지한다. 아쉬움 사유는 선택 사항이다. 더보기에서 신고 후 별도 확인을 거친다. |
| Android 통신 및 현지화 | ChatService.java, ic_patri_thumb.xml, ic_patri_more.xml, values·values-en의 patri_review.xml 및 strings.xml | 계정 검증, 최초 안내, 채팅 기록과 평가를 한 번에 조회, 기존 브랜드 및 다크 모드 색상을 사용한다. |
| iOS | AIChatView.swift, PatriReplyActions.swift, PatriChatService.swift, Localizable.xcstrings | LazyVStack, 서버 ID별 상태, SwiftUI 시트와 메뉴, 44pt 버튼, 하단 고정 제출, 선택 상태 읽기 및 한영 현지화를 지원한다. |
| 데이터와 운영 | [마이그레이션](Backend/app/db/patri_feedback_migration.sql), [운영 설명서](supabase/README.md) | 계정·메시지 결합 키, FK, RLS, 신고 검토 상태·완료 시각, 인증된 RPC와 제한용 테이블을 추가했다. |
| 안전 검사 | [ai-chat](supabase/functions/ai-chat/index.ts), [안전 모듈](supabase/functions/ai-chat/safety.ts) | 로컬 검사, 외부 모델 경로의 입력·출력 Moderation, 민감정보·내부 지시 노출 완화, 오류 메시지 제한 및 타임아웃 처리. 생성 모델, 추천 로직, CLIP, pgvector 및 신체 측정 계산은 유지했다. |
| 개인정보 | [웹 정책](docs/privacy-policy.html), [계정 삭제](docs/account-deletion.html), PrivacyPolicyView.swift, 각 플랫폼의 채팅 동의 안내 | 처리 주체와 데이터, 안전 검사, 학습 제한, 신고 검토 및 삭제 조건을 설명한다. 공개 웹 버전은 별도 게시가 필요하다. |
| 테스트 | ChatMessageReviewTest.java, PatriReviewTests.swift, [SQL 검사](supabase/tests/patri_feedback.mjs), [안전 검사](supabase/functions/ai-chat/safety_test.ts) | 평가·신고 상태 전환, 접근 제어, 삭제, 오류, 안전 검사 및 대화 상태 호환성을 검증한다. |

## 2. Supabase 및 개인정보 수명

평가와 신고는 별도 테이블이다. 앱이 보낸 사용자 ID를 신뢰하지 않고 JWT의 auth.uid()와 기존 메시지 작성 주체 및 채팅방 소유권을 대조한다. 일반 사용자는 본인 행만 조회하고 쓰기는 제한된 RPC로만 할 수 있다. 동일 요청을 재전송해도 평가가 다시 반전되거나 새 신고가 추가되지 않는다. 클라이언트가 서버 응답을 받지 못하면 이전 확정 상태를 유지하고 재시도할 수 있다.

평가 사유는 6가지, 신고 사유는 7가지다. 신고 설명은 선택 사항이며 최대 500자다. 신고를 최근 10분에 5건까지 등록할 수 있다. 신고 담당자는 Dashboard에서 pending → reviewing → resolved 또는 dismissed로 변경한다. 상세 절차와 필요한 SQL은 [운영 설명서](supabase/README.md)에 있다.

답변 ID로 기존 메시지의 patri.items, style, occasion 및 새 일반 답변의 recommended_ids를 참조한다. 해당 ID와 소유권을 확인한 뒤 기존 의류와 CLIP 벡터를 연결할 수 있다. 구형 카드 없는 메시지는 평가·신고는 가능하지만 추천 메타데이터가 없을 수 있다. 평가를 학습이나 실시간 추천에 사용하지 않는다. 평가·신고에는 사진과 대화 기록을 복제하지 않는다. 사용자가 자유 입력란에 직접 쓴 내용은 저장되므로 신고 안내에 개인정보 입력 금지를 명시했다.

평가 취소 시 평가를 삭제한다. 대화·계정 삭제 시 평가·신고가 연쇄 삭제된다. 신고 제한용 최근 접수 시각은 계정당 최대 5개로 계정 삭제 시 지운다. 미삭제 계정의 신고에 별도 만료는 없다. 운영 담당자는 검토가 끝난 설명의 개인정보와 불필요한 내역을 정기적으로 정리하고 장기 보유 기준을 확정해야 한다.

## 3. API 비용 및 실측

| 경로 | 생성 API | Moderation | 한도와 비용 |
|---|---:|---:|---|
| 평가·변경·취소·신고·상태 복원 | 0 | 0 | Supabase RPC 또는 기존 100개 단위 기록 조회에 관계 포함. 메시지별 별도 요청 없음 |
| 정해진 LangGraph 코디·교체·저장·체형 조언·퀴즈 | 0 | 0 | 로컬 안전 검사와 기존 검색 유지 |
| 일반 질문·사진 분석 정상 경로 | 1 | 2 | 질문과 선택 사진을 한 번에 검사한 뒤 생성 결과를 한 번 더 검사 |
| 로컬에서 차단 | 0 | 0 | 모델 예약 전 종료 |
| 외부 입력 검사 거부·실패 | 0 | 1회 시도 | 남용 방지를 위해 검사 전 기존 요청 한도 1회 예약 |

모델은 gpt-6-luna, max_completion_tokens는 300, 최근 일반 대화 최대 8개 및 각 600자다. 사용자당 분당 5회, 전체 UTC 일 500회 예약 로직을 유지했다. [OpenAI Moderation](https://developers.openai.com/api/docs/guides/moderation)은 무료다. 시스템 안전 지시가 늘어 입력 토큰이 소폭 늘 수 있다. 실제 청구 금액과 토큰 차이는 미측정이다. 각 검사 제한은 4.5초다. 검사 실패 시 검증하지 못한 답변을 저장하거나 반환하지 않는다.

- 로컬에서 OpenAI로 직접 보낸 개별 1회 검사에서 텍스트 1.357초, 합성 사진과 텍스트 0.647초를 관찰했다.
- 배포 후 운영 API의 단일 사례에서 일반 질문 6.082초, 사진 분석 3.562초, 이전 클라이언트 형식 4.514초였다. 서로 다른 질문과 네트워크 조건이므로 순수 추가 지연, 평균 및 p95는 미측정이다.
- [OpenAI 데이터 관리 문서](https://developers.openai.com/api/docs/guides/your-data)에 따르면 API 입력은 별도로 공유에 동의하지 않는 한 기본적으로 모델 학습에 사용되지 않는다. 채팅에서 store를 false로 설정했다. 일반 Chat Completions 악용 감시 로그의 기본 최대 30일 및 법적·아동 안전 관련 예외를 고려해야 한다. 실제 조직의 공유 설정과 보존 예외는 확인하지 못했다.

## 4. 실제 검증

| 범위 | 결과 |
|---|---|
| 운영 Supabase | 임시 사용자 2명 로그인, 평가 등록·중복·수정·취소·재조회, 신고 등록·독립 유지·중복 방지·6번째 제한, 사용자 메시지 및 다른 계정 접근 거부, 관리자 상태 수정 차단, 잘못된 JWT 거부를 확인했다. |
| 운영 대화 | 코디 추천, 상의만 교체, 저장, 체형 조언, 이전 ID의 충돌 응답 409, 정상 일반 질문, 합성 파란 셔츠 JPEG 분석, 구형 카드 없는 답변 평가를 확인했다. 프롬프트 우회 문구와 합성 이메일은 422, 잘못된 이미지는 400이었다. 거부된 턴이 저장되지 않았다. |
| 한도 및 정리 | 롤백한 트랜잭션에서 5번 예약 후 6번째 거부를 확인했다. 전체 일 한도를 소진하는 실험은 하지 않았다. 테스트용 방 삭제와 두 계정 삭제 후 의류·방·평가·신고·신고 제한·요청 기록 잔여 행을 검사했다. 실제 API 사용분은 일일 집계에 반영될 수 있다. |
| 로컬 PostgreSQL·Deno | 격리 DB에서 RLS, 관리자 상태 변경과 검토 시각, 중복·사유·길이·삭제 조건 통과. Deno 10개 통과. 필터 서비스 오류, 차단된 출력, 시간 초과는 모의 응답으로 검사했다. |
| Android | Debug와 R8 Release, bundleRelease, lintRelease 통과. 각 빌드 단위 테스트 22개 통과. lint 오류 0개와 경고 109개. 서명 AAB 40,992,667바이트, bundletool validate, 441개 비메타 항목 서명, R8 매핑 일치 검증. |
| iOS | Debug·Release 및 Archive, 단위 8개, UI 11개 통과. 서명과 dSYM UUID를 확인했다. |
| 추가 UI 확인 | 임시 화면에 실제 컨트롤과 모의 저장을 연결했다. Android 영문 세로 및 iOS 한국어 가로·세로에서 좋아요, 아쉬움 사유, 평가 취소, 신고 메뉴, 확인 후 신고됨 표시를 통과했다. 운영 API 검증과 별도로 실행했다. |

## 5. 스토어 제출 전 항목

| 스토어 | 정책 대응 및 신고 항목 | 콘솔에서 직접 확인할 부분 |
|---|---|---|
| Google Play | [AI 생성 콘텐츠 정책](https://support.google.com/googleplay/android-developer/answer/13985936?hl=en)에 따라 앱 안에서 답변 신고가 가능하다. [사용자 데이터 정책](https://support.google.com/googleplay/android-developer/answer/10144311?hl=en)에 맞춰 외부 AI 처리 안내와 동의 단계를 보완했다. | 사람이 실제 신고를 확인하고 필터 개선에 반영할 운영 체계가 필요하다. 정책 URL, 계정 삭제 경로, 대상 연령과 콘텐츠 등급을 검토한다. |
| Google Play 데이터 보안 | [공식 분류](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en)에 따라 사용자 ID, 기타 앱 내 메시지, 사진, 앱 상호작용, 기타 사용자 생성 콘텐츠를 검토한다. 평가·신고는 선택 사항이다. 신고 설명은 사용자 입력이며 계정에 연결된다. | 앱 기능·분석·안전 목적을 실제 이용에 맞게 선택한다. 서비스 제공자 예외를 포함한 공유 여부, 전송 중 암호화, 일시적 처리와 삭제 답변은 실제 계약과 설정으로 확인한다. |
| Apple App Review | [심사 지침 5.1.2(i)](https://developer.apple.com/app-store/review/guidelines/#data-use-and-sharing)에 따라 OpenAI 전송 전 명시적 동의와 사진별 확인을 제공한다. 1.2의 신고·검토 원칙도 참조했다. | 심사 메모에 AI 패트리 → 답변 더보기 → 답변 신고 경로와 테스트 로그인 방법을 적는다. 공개 사용자 콘텐츠가 추가된다면 1.2의 차단 기능 등 적용 범위도 다시 검토한다. |
| Apple 앱 개인정보 보호 | [App Privacy Details](https://developer.apple.com/app-store/app-privacy-details/)의 User ID, Product Interaction, Other User Content, Photos or Videos, 메시지 및 Customer Support 해당 여부를 검토한다. 서버에 보관하는 평가·신고는 사용자와 연결된 정보다. | App Functionality 및 실제 분석 목적을 확인한다. 외부 업체의 보관, 추적 여부, 기존 체형·위치·연락처 신고 내용까지 앱 전체 기준으로 대조한다. 이번 변경에 광고 추적 코드는 추가하지 않았다. |

## 6. 출시 판단

서버는 적용됐으며 앱은 배포 후보 빌드다. 최신 개인정보처리방침과 삭제 안내가 공개 URL에 게시됐는지 확인하고 스토어 개인정보 답변을 갱신해야 한다. 권한 있는 신고 담당자와 검토 절차, OpenAI 조직 데이터 공유 설정도 확인한다. 실제 기기의 로그인 만료·오프라인 재연결, 다크 모드와 보조 기술, 네이티브 앱부터 운영 DB까지 이어지는 전체 경로 및 실제 심사는 미검증이다. 검사기는 오탐·미탐 가능성이 있으며 OpenAI의 sexual/minors 항목은 텍스트 전용이다. 이미지에서 나이를 확정하거나 모든 위험을 검출한다고 보장할 수 없다.
