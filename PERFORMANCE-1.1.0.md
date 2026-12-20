# Fit-Tree 1.1.0 (2) 배포 전 성능 검증

2026-12-20 기준. 변경 전 기준은 주소 변경이 반영된 d6a4375와 보관된 1.1.0 (2) AAB·Archive다. 양 플랫폼 모두 패키지 식별자, 서명 설정, 버전, 저장 스키마, 신체 측정 계산 및 AI 모델·프롬프트·추천 로직을 유지했다. 새로운 라이브러리는 추가하지 않았다.

## 용량

파일 크기는 바이트 단위다. AAB는 서명된 파일 전체, DEX는 ZIP 안의 모든 .dex 합계, iOS는 Archive 내 Products/Applications/MyCloset.app의 일반 파일 합계로 비교했다. dSYM은 앱 크기에서 제외했다. 스토어의 기기별 다운로드·설치 용량 및 IPA 크기는 미측정이다.

| 대상 | 변경 전 | 변경 후 | 결과 |
|---|---:|---:|---:|
| Android AAB | 43,865,171 | 40,981,038 | 6.57% 감소 |
| DEX 압축 전 | 14,761,740 | 2,310,792 | 84.35% 감소 |
| DEX 압축 후 | 5,424,084 | 1,065,501 | 80.36% 감소 |
| DEX 파일 수 | 3 | 1 | 2개 감소 |
| AAB base/res/ 파일 항목 수 | 550 | 325 | 225개 감소 |
| iOS .app | 3,977,299 | 3,801,107 | 4.43% 감소 |
| iOS 실행 파일 | 2,684,224 | 2,508,032 | 6.56% 감소 |
| iOS Assets.car | 1,224,712 | 1,224,712 | 동일 |

## 실행과 메모리

전후 각 5회 측정했다. 에뮬레이터·시뮬레이터에서는 호스트 부하, 파일 캐시, 실행 순서가 결과에 영향을 준다. 플랫폼 간 메모리 지표는 직접 비교할 수 없다. 기동 측정은 로그인 전 화면에 한정되며 캐시 변경의 단독 효과나 실기기 성능을 의미하지 않는다.

| 대상과 조건 | 변경 전 | 변경 후 | 해석 |
|---|---:|---:|---|
| Android Release 에뮬레이터, am start -W -S, TotalTime 중앙값 | 223 ms | 193 ms | Splash 첫 화면까지 30 ms 단축. 의도된 대기와 홈 로딩은 제외 |
| Android 시작 후 4초, dumpsys meminfo TOTAL PSS 중앙값 | 33,027 KiB | 28,324 KiB | 4,703 KiB 감소 |
| iPhone 17 Pro 시뮬레이터 Debug, XCTApplicationLaunchMetric 평균 | 1.006 s | 0.854 s | 0.152 s 단축. 상대 표준편차 4.733%와 1.276% |
| iOS 시뮬레이터 시작 4초 후 ps RSS 중앙값 | 251,888 KiB | 250,816 KiB | 1,072 KiB 차이. 유의미한 개선 여부 미확인 |
| Android 단일 이미지 시험, getAllocationByteCount | 전체 48,000,000 B | 500×375에서 750,000 B | 최종 APK의 PreviewImages와 일반 전체 디코딩을 동일 JPEG로 비교 |
| iOS 단일 이미지 시험, bytesPerRow × height | 전체 48,000,000 B | 400×300에서 480,000 B | preparingForDisplay와 ImageIO를 동일 JPEG로 비교 |
| Android 시작 직후 gfxinfo | 미측정 | 22프레임 중 지연 8개, p50 23 ms, p95 85 ms | 별도 1회 측정. 시작 화면에 한정 |
| 실제 대량 옷장 스크롤 FPS, 로그인 후 장시간 최대 메모리, 누수 수, 카메라·AR 실측 | 미측정 | 미측정 | 실기기 필요 |

이미지 시험은 4000×3000 합성 JPEG의 디코딩된 한 장만 비교했다. 앱 전체 피크나 구버전의 실사용 측정값으로 해석할 수 없다. Android Studio Profiler의 힙 할당은 미측정이다. Android에서 Perfetto 시스템 추적을 저장했다. Instruments Time Profiler는 iOS 앱을 직접 실행해 493개 샘플을 확인했다. 추적 중 입력 소스가 없는 테이블 1개 경고가 있었으며 Allocations·Leaks는 미측정이다.

## 발견한 문제와 수정 파일

경로는 Android/app/src/main/java/com/fitcommit/app 및 Ios/MyCloset 기준으로 줄여 썼다. Java 파일은 .java 확장자를 생략했다.

| 문제 | 수정 파일 | 처리 |
|---|---|---|
| Release 축소 비활성화 | Android/app/build.gradle, Android/gradle.properties, Android/app/proguard-rules.pro | R8 최적화·난독화, minifyEnabled, shrinkResources, 최적화된 리소스 축소 활성화. AGP 8.13.2에서 마지막 옵션은 experimental 경고가 남음 |
| Gson 필드명 및 MediaPipe JNI·Protobuf 런타임 오류 | Android/app/proguard-rules.pro | 인증 DTO의 반사 필드와 생성자, 네이티브 진입점, 사용되는 protobuf-lite 메시지 인스턴스 필드와 MediaPipe 메시지 생성자만 보호. Retrofit 2.11의 인터페이스·제네릭 규칙과 ARCore 1.56의 JNI, ML Kit 구성 요소 등록 규칙은 병합 설정을 확인. 라이브러리 전체를 보존하는 앱 규칙은 추가하지 않음 |
| 표시용 원본 디코딩·메인 스레드 처리 | services/PreviewImages, BackgroundRemover, ClothesBackendService, ProfileStorage, activities/ProfileEditActivity, ClothingSaveActivity, AnalysisResultActivity, AddClothingActivity, MainActivity, views/HomeWeatherPanel | 화면 크기와 경계값을 이용해 샘플 크기 계산. 프로필과 미리보기, 색상 계산, ML Kit 결과 저장을 작업 스레드로 이동. 원본 저장과 분석의 기존 해상도·압축 설정 유지 |
| 중복 이미지 요청과 계정 전환, 화면 종료 후 작업 | adapters/ClosetThumbnailLoader, FitcommitApplication, services/TokenManager, activities/MainActivity, views/PatriOutfits | 계정·경로·파일 변경 정보·크기별 LRU. 힙의 1/12 및 24 MiB 중 작은 값이 상한. 동시 캐시 미스 직렬화, 화면 이탈 시 요청 취소, 메모리 압박·로그아웃 시 정리 |
| 대화 길이에 따라 모든 뷰와 사진 비트맵 유지 | activities/AIChatActivity, adapters/ChatMessageAdapter, models/ChatMessage, res/layout/activity_ai_chat.xml | RecyclerView로 보이는 행 위주로 구성. 전송한 사진은 기존 전송용 JPEG를 사용하고 표시할 때 디코딩. 대화 내용과 전송용 사진 바이트는 대화가 열린 동안 남음 |
| 종료 후 카메라 연결 콜백 | activities/BaseCameraActivity, ClothingCameraActivity, BodyMeasureActivity | 종료 중인 Activity에 다시 연결하지 않도록 차단. 기존 CameraX 수명 주기와 종료 시 분석기·세션·실행기 정리 경로 점검 |
| iOS Release 코드 크기 | Ios/MyCloset.xcodeproj/project.pbxproj | 기존 wholemodule과 dwarf-with-dsym 유지, -Osize 적용, DEAD_CODE_STRIPPING 명시. Archive에 별도 임베디드 프레임워크가 없고 원본 리소스 삭제 근거가 없어 임의 삭제하지 않음 |
| iOS 옷장 전용 캐시와 코디 카드 중복 다운로드 | Services/ImagePreviews.swift, Views/ClosetWorkspace.swift, AICodiLandingView.swift, MyClosetApp.swift, Models/AuthenticationManager.swift | ImageIO 미리보기 공통화. NSCache 64개·28 MiB 비용 한도, 동일 원본 전송 공유와 동일 키 디코딩 통합, 마지막 소비자 취소 시 작업 취소. 백그라운드·메모리 경고 시 캐시 정리, 인증 전환 시 이전 결과 차단 |
| SwiftUI 갱신 때 이미지 재생성, 상세 화면 원본 누적 | Views/ClosetView.swift, AIChatView.swift, Profile/MyProfileView.swift, UserInfoDetailView.swift, MeasurementDetailView.swift | 표시 크기와 디스플레이 배율에 맞춘 로딩. 원격 원본은 상세 화면에서만 유지. 프로필 사진을 바꾸지 않으면 JPEG 재압축 생략. 선택 작업 취소와 화면 이탈 정리 |
| 사진 저장·색상 계산 및 반복 API 요청 | Services/AnalysisService.swift, BackendClothesService.swift, PatriChatService.swift, Android services/ClothesBackendService, activities/MainActivity | 인코딩 및 색상 계산을 백그라운드로 이동. 초기 중복 새로고침 방지. 옷장 조회는 100개 미만 페이지에서 종료. 대화 페이지 로딩 중 취소·계정 변경 확인 |
| AR 세션 비활성 전환 | Views/BodyMeasurement/BodyMeasurementView.swift | scenePhase가 active일 때만 세션을 실행. 기존 ARBodyTrackingView의 세션 pause, delegate·카메라 참조 해제 유지 |
| 회귀 검증 | Android 테스트 PreviewImagesTest.java, LoginJsonTest.java, Ios/MyClosetTests/MyClosetTests.swift, Ios/MyClosetUITests/MyClosetUITests.swift | 샘플 크기, 로그인 JSON, 계정 분리, 캐시 요청 통합·취소, 잘못된 이미지, 분석 응답·코디 카드·측정 기록, 로그인 UI 검사 |

Android 앱 소스에서 BitmapFactory를 직접 호출하는 곳은 BackgroundRemover, PreviewImages, ClothesBackendService, ProfileEditActivity다. 경계 조회에는 inJustDecodeBounds를 사용하고 실제 디코딩에는 Options와 샘플 크기를 적용한다. 작은 파일과 보통의 2000px 이하 색상 분석 원본은 1이 될 수 있다. iOS에서 남은 UIImage(data:)는 저장·분석·Vision·채팅 전송용 입력에 사용한다. 표시용 축소본을 분석이나 업로드에 재사용하지 않는다.

## 검증과 배포 판단

| 확인 항목 | 결과 | 남은 확인 |
|---|---|---|
| Android | assembleDebug, assembleRelease, bundleRelease, lintRelease 성공. Debug·Release 단위 테스트 각 20개 통과. lint 오류 0개, 경고 109개 중 UnusedResources 61개 | 경고에는 접근성·RTL·자동완성 등도 포함. 실제 화면 및 다국어 확인 필요 |
| 서명 AAB | bundletool 1.18.1 validate 성공. ZIP 무결성, jarsigner 검증, 기존 인증서 일치, JarFile로 META-INF 외 439개 항목 동일 서명 확인. APK v2 검증 성공 | 자체 서명 체인·타임스탬프·POSIX 속성 및 JarInputStream 매니페스트 경고가 있음. 기존 AAB에도 스트림 경고가 있음. Play 업로드 검증은 미실시 |
| Release 런타임 | 난독화 APK에서 합성 이미지 디코딩, Gson 로그인 응답 및 좌표가 포함된 MediaPipe NormalizedLandmarkList 파싱 성공 | 실제 영상·모델 JNI 실행은 별도 필요. 검사 과정에서 발견한 landmark_ 필드명 변경과 하위 메시지 추상 클래스화 오류는 규칙 적용 후 재검사 통과 |
| iOS | Debug·Release 빌드 및 Archive 성공. 단위 5개, UI 10개와 추가 로그인 UI 1개 통과. codesign --deep --strict 검증 및 dSYM UUID 일치, 팀·버전·Bundle ID 유지 | Swift 6 전환 관련 ActivityAttributes 격리 경고와 기존 미사용 userID 경고가 남음. App Store 배포 검증·실제 크래시 심볼리케이션 미실시 |
| 로그인·계정 전환 | Android 온보딩 건너뛰기와 잘못된 이메일 차단, iOS 로그인 입력란·빈 값 비활성 확인. 인증 JSON과 로컬 데이터·캐시 분리 테스트 | 두 실제 계정에서 로그인·로그아웃·토큰 갱신 및 이전 이미지 노출 여부 확인 |
| 옷장·등록·분석·채팅·코디 | 이미지 처리와 응답 호환성 시험, AI 대화·추천 분기 Deno 테스트 5개 통과 | 실제 계정 등록·갤러리·카메라·분석·추천·대화 저장까지의 통합 흐름은 미검증. 서버의 응답 상한이 요청 페이지 크기 100 이상인지 확인하고 99·100·101개와 대량 데이터에서 누락·스크롤 점검 |
| 측정·메모리 | Android 체형 계산·기록 테스트, iOS 기록 단위 호환성 확인 | ARCore·ARKit 지원 기기에서 측정, 전환·재진입, 원본 및 분석 결과, 장시간 누수와 프레임 지연 확인 |
| Play DEX 난독화 | R8과 매핑 생성 확인. 개선 예상. 실제 적용률 미측정 | 전달받은 1%와 25% 기준은 Play Console 재분석에서 확인. DEX 용량 감소율로 난독화율을 산정할 수 없음 |
| Play BitmapFactory | 직접 호출부 전체에 크기·용도별 옵션 적용. 개선 예상 | 종속 SDK를 포함한 최종 Play 판정은 미확인. 전달받은 기한 2027-02-15 전에 두 경고 모두 재확인 |

## 산출물과 심볼 관리

- Android 서명본은 `Android/app/build/outputs/bundle/release/app-release.aab`이며 SHA-256은 `f761e8e7f93465c9979a039e5ef7c9afec59bf32db114e0496b7bf84bf27c785`이다.
- `Android/app/build/outputs/mapping/release/mapping.txt`와 AAB 내부 `BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map`의 내용이 동일하다. 로컬 사본과 체크섬은 `build/Fittree-1.1.0-2-f761e8e7f934/`에 있다. 같은 위치에 Perfetto·Instruments 추적과 메모리 측정 기록도 있다.
- iOS 서명 Archive는 `Ios/build/Fittree-1.1.0-2-optimized.xcarchive`다. 앱과 dSYM UUID는 `B77306FF-ABE5-3425-8DD4-701C710C9F80`으로 같다. 기존 Archive도 보존했다.
- 빌드 폴더는 Git에서 제외되어 있고 정리 시 삭제될 수 있다. 배포 시 실제 제출본의 AAB·mapping.txt·체크섬과 dSYM 포함 전체 Archive를 버전·빌드 번호·해시별 비공개 장기 보관소에 함께 보관한다. 다음 빌드의 매핑은 현재 APK의 난독화 복원에 사용할 수 없다. 이번 작업에서는 외부 전송이나 업로드를 하지 않았다.

## 적용 기준

Android의 [R8 빌드 설정](https://developer.android.com/topic/performance/app-optimization/enable-app-optimization), [유지 규칙 범위](https://developer.android.com/topic/performance/app-optimization/keep-rules-best-practices), [매핑과 오류 진단](https://developer.android.com/topic/performance/app-optimization/troubleshoot-the-optimization), [비트맵 메모리 최적화](https://developer.android.com/topic/performance/graphics/cache-bitmap)를 기준으로 빌드와 디코딩 경로를 검토했다.

Apple의 [ImageIO 썸네일 API](https://developer.apple.com/documentation/imageio/cgimagesourcecreatethumbnailatindex%28_%3A_%3A_%3A%29), [iOS 이미지 메모리 관리](https://developer.apple.com/videos/play/wwdc2018/219/), [Xcode 빌드 설정](https://developer.apple.com/documentation/xcode/build-settings-reference), [앱 크기 최적화](https://developer.apple.com/documentation/xcode/reducing-your-app-s-size), [디버그 심볼 관리](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)를 참고했다.
