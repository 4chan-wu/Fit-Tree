# Fittree Android

## Supabase 인증

- 이메일 회원가입/로그인은 AWS/FastAPI 없이 Supabase Auth를 직접 사용함
- 로그인 응답의 access token, refresh token, 만료 시각을 저장함
- 만료 1분 전에는 Supabase Auth token endpoint로 세션을 갱신함
- 고정 테스트 UUID와 `X-Test-User-Id`는 제거함
- Google/Kakao/Naver/Apple 버튼은 각 개발자 콘솔의 OAuth 설정을 마친 뒤 활성화해야 함

옷·옷장 데이터는 Supabase PostgREST, 사진은 Supabase Storage로 직접 전송함. 앱에는 공개 가능한 anon/publishable key만 포함하며 `service_role`은 포함하지 않음.

Fittree Android는 Java/XML 기반 Android 앱임. 현재 흐름은 iOS와 동일하게 카테고리를 먼저 선택하고, 아이템 단독 사진을 로컬 옷장에 먼저 저장한 뒤 Backend 동기화와 AI 분석을 후처리로 시도하는 구조임.

## 역할

- 사용자가 의류 큰 카테고리를 선택함
- 아이템 단독 사진 촬영/업로드 흐름을 제공함
- AI 서버 호출 전에 `ClothingStorage` 로컬 옷장에 먼저 저장함
- 로컬 저장 후 Backend `/clothes` 동기화를 시도함
- `ENABLE_AI_ANALYSIS=false`이면 AI 서버 `/predict`를 호출하지 않음
- `ENABLE_AI_ANALYSIS=true`일 때만 AI 서버 `/predict`에 `file`과 `category_hint`를 multipart로 전송함
- AI 성공 시 로컬 데이터를 `completed`로 업데이트하고, remote id가 있으면 같은 row를 업데이트함
- AI 실패 시 로컬 데이터를 `failed`로 유지하고, remote id가 있으면 `analysis_error`를 저장함
- 분석 결과 화면에서 종류, 세부 종류, 대표 색상, 계절, 스타일 태그, 신뢰도를 확인/수정함
- 저장 버튼을 누르면 사용자가 확정한 값을 `ClothingStorage`에 먼저 반영하고, remote id가 있으면 Backend `PUT /clothes/{clothing_id}`로 저장함
- AI 서버 없이도 사용자가 카테고리, 세부 종류, 대표 색상, 계절을 직접 수정할 수 있음
- 대표색은 Android 로컬 이미지 처리로 추천값을 계산하고, 사용자가 직접 바꿀 수 있음
- 수동 수정은 `analysis_method=manual`로 저장하고 `analysis_status=pending`을 유지할 수 있음
- 사진 촬영은 앱 내부 CameraX 화면에서 고품질 JPEG로 저장하며 갤러리 선택도 지원함
- 등록 전에 ML Kit Subject Segmentation으로 기기 안에서 배경 제거를 시도함. 실패하면 안내 후 원본으로 계속 진행하며, WebP 업로드만 실패한 경우에도 원본으로 등록함
- 배경 제거본은 투명 WebP로 저장하고 원본 JPEG와 함께 Supabase Storage의 사용자 UUID 폴더에 업로드함
- 옷장 목록은 배경 제거본을 우선 내려받아 표시하고, 이전 데이터에는 원본 이미지를 fallback으로 사용함
- Backend 저장 실패 시에도 `ClothingStorage` 로컬 item은 유지됨
- 옷장 화면은 Backend 조회 결과와 로컬 저장소를 remote id/local id 기준으로 병합함
- 신체 비율 측정은 MediaPipe Pose Landmarker를 이용해 기기 안에서 전신 관절과 예상 신체 치수를 분석함
- 측정 결과는 사용자별 로컬 저장소에 최대 20개까지 보관하고 마이 화면에 최근 결과를 표시함
- 3D 공간 스캔과 신체 비율 측정 진입점은 옷장 화면에 계속 유지함

## 구조

```text
Android/
├── app/
│   ├── build.gradle
│   └── src/main/
│       ├── AndroidManifest.xml
│       ├── java/com/fitcommit/app/
│       │   ├── activities/
│       │   │   └── AnalysisResultActivity.java
│       │   ├── models/
│       │   ├── services/
│       │   │   ├── ApiClient.java
│       │   │   ├── ClothesBackendService.java
│       │   │   ├── ClothingStorage.java
│       │   │   └── FashionAiService.java
│       │   └── utils/
│       └── res/
│           └── layout/
├── gradlew
└── README.md
```

## 실행 방법

Android Studio에서 `Android/` 폴더를 열고 Gradle Sync 후 `app` 실행 구성을 실행함.

로컬에서 Gradle로 확인하려면 JDK가 필요함.

```bash
cd Android
sh gradlew assembleDebug
```

Android Studio가 설치한 JDK 또는 별도 JDK 17 이상을 사용하면 됨. 신체 분석 모델이 없으면 첫 빌드 시 공식 Google 저장소에서 내려받고 SHA-256을 검증함.

## Supabase 설정

`Android/local.properties`, 셸 환경변수, 로컬 `Backend/.env` 순서로 아래 값을 읽어 BuildConfig에 주입함. `local.properties`와 `.env`는 Git에 커밋하지 않음.

팀원 실제 기기 테스트용 기본값은 아래와 같음.

```text
SUPABASE_URL=https://iuplvspexcgvhonqgfag.supabase.co
SUPABASE_ANON_KEY=Supabase의_공개키
SUPABASE_CLOTHING_BUCKET=clothing-images
```

로그인 세션의 `Authorization: Bearer <token>`과 RLS로 사용자 데이터를 분리함. 원본은 최대 1600px JPEG 품질 82, 배경 제거본은 알파 채널을 유지하는 WebP로 사용자 UUID 폴더에 업로드함. ML Kit Subject Segmentation 모델은 Google Play services를 통해 기기에 내려받으므로 최초 실행 시 인터넷 연결이 필요할 수 있음.

## Google Play 출시 빌드

1.1.0부터 AI 코디와 패트리 채팅을 출시 빌드에서도 기본으로 표시함. 배포 전 Supabase의 `ai-chat` 함수와 `AI_CHAT_ENABLED=true` 설정을 확인함. 신체 측정값은 카메라 기반 추정치이므로 의료·재단용 실측값으로 안내하지 않음.

출시 전 다음 작업이 필요함.

1. `Backend/app/db/make_clothing_storage_private.sql`을 Supabase SQL Editor에서 실행함.
2. 계정 삭제 Edge Function을 배포함.

   ```bash
   supabase functions deploy delete-account --project-ref iuplvspexcgvhonqgfag
   ```

3. GitHub Pages에서 `/docs` 폴더를 공개하고 Play Console에 아래 주소를 등록함.
   - 개인정보처리방침: `https://4chan-wu.github.io/Fit-Tree/privacy-policy.html`
   - 계정 삭제: `https://4chan-wu.github.io/Fit-Tree/account-deletion.html`
4. 업로드 키를 준비함. 현재 로컬에서는 `fitcommit-upload.jks`와 `upload-key.password`를 자동으로 읽어 서명함. 두 파일은 Git에서 제외되며, 앱 업데이트에 계속 필요하므로 반드시 별도의 안전한 위치에 함께 백업함. 다른 환경에서는 `keystore.properties.example`을 `keystore.properties`로 복사해 기존 키를 연결할 수 있음.
5. 다음 명령으로 lint와 서명된 AAB를 생성함.

   ```bash
   JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home" bash gradlew :app:lintRelease :app:bundleRelease
   ```

로컬 업로드 키나 `keystore.properties`가 없으면 개발 확인용 unsigned AAB만 생성됨. Google Play 업로드 전 `jarsigner -verify`로 서명을 확인해야 함.

앱과 라이브러리의 언어 리소스는 한국어와 영어를 포함함. 지원 언어를 늘릴 때 `res/xml/locales_config.xml`과 `app/build.gradle`의 `resourceConfigurations`를 함께 변경함.
AGP 8.13.2에서 통합 리소스 축소를 사용하면 R8 오류가 재현되어 기본 리소스 축소를 사용함. 릴리스의 코드 난독화와 리소스 축소는 유지함. Gradle JVM의 최대 힙은 4GB로 설정함.

## 사용자별 옷장 구조

Android 앱은 현재 `wardrobe_id`를 몰라도 옷 등록이 가능함. Backend가 `POST /clothes` 저장 시 사용자 기본 옷장을 자동 생성 또는 조회해서 `clothes.wardrobe_id`에 연결함.

- 사용자는 여러 옷장을 가질 수 있음
- 기본 옷장은 사용자당 1개만 가능함
- 추가 옷장은 여러 개 가능함
- 같은 사용자 안에서 같은 옷장 이름은 중복될 수 없음
- 옷장 화면에서 “전체”와 서버 옷장 목록을 필터 버튼으로 표시함
- 로그인 사용자가 특정 옷장을 선택하면 Backend `GET /clothes/me?wardrobe_id=...`로 해당 옷장 옷만 조회함
- Debug 테스트 사용자는 기존 `GET /clothes?user_id=...&wardrobe_id=...` 경로를 사용함
- “옷장 관리” 버튼으로 추가 옷장을 생성할 수 있음
- 옷장 필터 버튼을 길게 누르면 해당 옷장 수정/삭제 액션을 열 수 있음
- `ClothesBackendService`에는 옷장 목록 조회, 생성, 수정, 삭제 API 호출 구조를 준비함
- 등록/수정 화면의 `wardrobeSpinner`에서 저장할 옷장을 선택할 수 있음
- 선택값이 없으면 `wardrobe_id` 없이 저장하고 Backend가 기본 옷장을 자동 연결함
- 기본 옷장은 삭제할 수 없음
- 추가 옷장 삭제 시 Backend가 해당 옷장의 clothes를 기본 옷장으로 이동함
- 웹도 같은 Backend wardrobe API를 사용해야 함

Android 에뮬레이터에서 로컬 Mac Backend를 테스트할 때는 `10.0.2.2`를 사용해야 함.

```text
Android Emulator -> http://10.0.2.2:8000 -> Backend FastAPI
```

실제 Android 기기에서는 Mac과 같은 Wi-Fi에 연결한 뒤 Backend 주소를 Mac의 로컬 IP로 바꿔야 함.

```text
예시: http://192.168.0.10:8000
```

현재 EC2 Backend 주소는 아래와 같음.

```text
http://54.180.79.90:8000
```

Mac의 로컬 IP는 아래 명령으로 확인할 수 있음.

```bash
ipconfig getifaddr en0
```

## 저장 및 조회 흐름

저장 흐름은 아래 순서로 동작함. AI 분석 성공과 서버 저장 성공은 로컬 저장의 필수 조건이 아님.

```text
AddClothingActivity
  -> 앱 내부 CameraX 촬영 또는 시스템 Photo Picker로 갤러리 선택
  -> 원본 JPEG를 앱 내부 저장소에 저장
  -> ML Kit Subject Segmentation으로 온디바이스 배경 제거
  -> 알파 채널을 유지한 투명 WebP 생성
AnalysisResultActivity
  -> ClothingStorage에 local item 먼저 저장
  -> 원본 JPEG와 투명 WebP를 Supabase Storage에 직접 업로드
  -> image_path와 background_removed_image_path를 clothes row에 저장
  -> 성공 시 remote_id 저장 + sync_status=synced
  -> 실패 시 로컬 유지 + sync_status=sync_failed
  -> ENABLE_AI_ANALYSIS=false이면 AI 서버 호출 건너뜀
  -> ENABLE_AI_ANALYSIS=true이면 FashionAiService.analyze()
  -> 성공 시 로컬 completed 업데이트 + remote id가 있으면 PUT /clothes/{id}
  -> 실패 시 로컬 failed 업데이트 + remote id가 있으면 PUT /clothes/{id}
  -> 저장 버튼에서 확정값을 로컬/서버에 업데이트
```

조회 흐름은 아래 순서로 동작함.

```text
Closet 화면
  -> ClothingStorage 로컬 데이터 조회
  -> ClothesBackendService.fetchClothes()
  -> Supabase 세션으로 PostgREST clothes 조회
  -> private Storage에서 background_removed_image_path를 인증 다운로드
  -> 배경 제거본이 없는 기존 데이터는 image_path 원본으로 대체
  -> 성공 시 Supabase 데이터와 로컬 데이터를 중복 없이 병합
  -> 실패 시 ClothingStorage 로컬 데이터만 표시
```

AI 실패 item과 서버 동기화 실패 item도 옷장 화면에 표시됨. 실패 item은 “분석 실패 · 다시 분석 가능”, 서버 실패 item은 “서버 동기화 실패” 상태로 표시됨.

## 이미지 경로

Android는 사진과 배경 제거본을 `ClothingStorage`에 먼저 저장한 뒤 Supabase Storage로 직접 업로드함. 공개 URL은 만들지 않고 private bucket의 object path만 DB에 저장함.

Storage 경로는 아래 형태를 사용함.

```text
{user_id}/{main_category}/{filename}.jpg
{user_id}/{main_category}/background_removed/{filename}.webp
```

업로드 실패 시에도 옷 등록은 계속 진행함. 이때 `local://...` 또는 앱 내부 로컬 경로를 fallback으로 저장함. `local://` 경로는 Supabase Dashboard에서 볼 수 없는 앱 내부 참조임.

## AI 서버 연동

AI 서버 `/predict` 요청은 multipart로 구성함.

```text
file=image
category_hint=top
```

허용 카테고리는 `top`, `bottom`, `outer`, `shoes`, `hat`, `bag`, `dress` 사용함.
현재 Supabase 저장 테스트 단계에서는 `ENABLE_AI_ANALYSIS=false`로 두고 AI 서버를 실행하지 않아도 됨.

## Supabase 저장 테스트 순서

1. EC2 Backend `http://54.180.79.90:8000`을 사용함
2. AI 서버는 실행하지 않아도 됨
3. Android 앱에서 옷 추가를 진행함
4. EC2 Backend에 `POST /clothes` 요청이 성공하는지 확인함
5. Supabase `public.clothes` 테이블에 row가 생성되는지 확인함
6. AI 분석은 나중에 `ENABLE_AI_ANALYSIS=true`로 바꿔 별도 검증함

## Backend API 연동

Android 앱에서 사용하는 Backend 의류 API는 아래와 같음.

```text
POST /clothes/upload
POST /clothes
GET /clothes?user_id={uuid}
GET /clothes/{clothing_id}
PUT /clothes/{clothing_id}
DELETE /clothes/{clothing_id}
POST /clothes/{clothing_id}/analyze
```

## 검증 상태

- Android 저장/조회 코드는 `ClothingStorage` 로컬 우선, Backend 동기화 후처리 구조로 구성됨
- 팀원 테스트 기본 URL은 `http://54.180.79.90:8000` 사용함
- Android 에뮬레이터 로컬 테스트는 `http://10.0.2.2:8000` 사용함
- 실제 Android 기기 로컬 Mac 테스트는 `http://{Mac의_로컬_IP}:8000` 사용해야 함
- AI 분석 전에 로컬 item을 만들고, 서버 가능 시 pending row를 만든 뒤 성공/실패를 같은 row에 업데이트하도록 구성됨
- 현재 Codex 환경에는 Java Runtime이 없어 Gradle 빌드는 검증하지 못함

## 남은 작업

- 실제 AI 서버를 배포하고 Android 후처리 흐름과 연결해야 함
- 업로드된 이미지 기반 AI 재분석과 벡터화를 연결해야 함
- Google/Kakao/Naver OAuth 결과를 `TokenManager.saveSupabaseSession(...)`에 연결하고 refresh token 갱신을 구현해야 함
- 재분석 버튼에서 Backend `POST /clothes/{clothing_id}/analyze`를 호출하는 UI를 완성해야 함
