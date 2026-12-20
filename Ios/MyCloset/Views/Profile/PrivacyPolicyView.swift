import SwiftUI

struct PrivacyPolicyView: View {
    private static let site = URL(string: "https://4chan-wu.github.io/Fit-Commit/")!
    static let publicURL = site.appendingPathComponent("privacy-policy.html")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("시행일 2026.10.14")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                policySection("수집 및 이용하는 정보") {
                    Text("핏트리는 회원 인증과 디지털 옷장 제공에 필요한 정보만 처리합니다.")
                    Text("계정 정보는 이메일 주소, 이름, 휴대전화 번호 및 사용자 식별자를 포함합니다. 옷장 정보는 사용자가 등록한 의류 정보와 사진을 포함합니다.")
                    Text("홈에서 위치 권한을 허용하면 현재 위치를 조회합니다. 지역 이름을 표시할 때는 운영체제의 주소 변환 기능을 사용합니다.")
                }

                policySection("이용 목적") {
                    Text("계정 생성·로그인·관리, 사용자별 옷장 저장·조회, 고객 문의 대응 및 서비스 안정성 확보에 이용합니다. 개인정보를 광고 목적으로 판매하지 않습니다.")
                }

                policySection("처리 및 보관") {
                    Text("계정과 사용자 콘텐츠는 Supabase의 인증, 데이터베이스 및 비공개 스토리지에 저장됩니다. 법령상 보존 의무가 없는 한 계정 삭제 시 연결된 데이터와 업로드한 사진을 함께 삭제합니다.")
                    Text("신체 비율 측정 기록을 저장하면 키, 어깨·골반 너비, 팔·다리 길이와 측정 시각, 체형, 측정 방식이 계정에 연결되어 Supabase에 저장됩니다. 측정 사진은 기기에만 저장됩니다. 기록은 스캔 히스토리에서 삭제할 수 있습니다.")
                    if FitcommitTab.isAIChatEnabled {
                        Text("패트리의 자유 질문과 사진 분석에 동의하면 입력한 메시지, 첨부 사진과 최근 일반 대화를 OpenAI에 보냅니다. 첨부 사진은 채팅 기록에 저장하지 않습니다. 대화와 추천 의류 정보는 Supabase에 계정별로 저장하며, 최근 저장한 스타일을 다음 추천에 활용합니다. 체형별 핏 조언을 요청하면 저장된 체형 유형만 조회합니다. 홈 일정과 날씨에 따른 선택지는 기기에서 만들며 선택한 문구만 전송합니다.")
                    }
                    Text("홈 날씨 조회에 사용한 좌표는 반올림해 서버와 Apple Weather에 전달하며 계정 데이터베이스에 저장하지 않습니다. 마이페이지의 서비스 연동에서 날씨 조회를 끄거나 기기 설정에서 위치 권한을 변경할 수 있습니다.")
                    Text("홈에서 캘린더를 연결하면 기기에 동기화된 오늘 일정의 제목과 시간을 보여줍니다. 사용자가 요청한 일정 추가·편집·삭제는 기기 캘린더에 반영되며, 캘린더 동기화 설정에 따라 해당 서비스와 동기화될 수 있습니다. 핏트리 서버에는 일정 내용을 전송하거나 별도로 저장하지 않습니다. 마이페이지의 서비스 연동에서 연결을 해제하거나 기기 설정에서 캘린더 권한을 변경할 수 있습니다.")
                }

                policySection("삭제 및 문의") {
                    Text("마이페이지에서 계정 삭제를 선택하면 계정을 직접 삭제할 수 있습니다. 공개 지원 요청에는 비밀번호나 사진 등 민감한 정보를 작성하지 마세요.")
                    Link("계정 삭제 안내", destination: Self.site.appendingPathComponent("account-deletion.html"))
                    Link("핏트리 지원 요청", destination: URL(string: "https://github.com/4chan-wu/Fit-Commit/issues/new")!)
                }
                Link("웹에서 개인정보처리방침 보기", destination: Self.publicURL)
            }
            .padding(.horizontal, FitcommitDesign.horizontalPadding)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fitResponsiveContent()
        }
        .background(FitcommitDesign.canvas.ignoresSafeArea())
        .fitLocalizedNavigationTitle("개인정보처리방침")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func policySection<Content: View>(
        _ title: LocalizedStringKey, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(FitcommitDesign.cardTitle)
                .accessibilityAddTraits(.isHeader)
            content()
                .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .fitSurfaceCard(cornerRadius: 18)
    }
}
