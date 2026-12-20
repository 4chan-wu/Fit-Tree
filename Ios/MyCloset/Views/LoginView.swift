import SwiftUI
import Combine

struct LoginView: View {
    @EnvironmentObject private var authenticationManager: AuthenticationManager

    @State private var isSignUpMode = false
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var phoneNumber = ""
    @State private var passwordConfirm = ""
    @State private var errorMessage = ""
    @State private var failedLoginCount = 0
    @State private var lockoutEndDate: Date?
    @State private var now = Date()
    @State private var isSubmitting = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let lockoutDuration: TimeInterval = 60

    private var isLocked: Bool {
        guard let lockoutEndDate else { return false }
        return now < lockoutEndDate
    }

    private var lockoutRemainingSeconds: Int {
        guard let lockoutEndDate else { return 0 }
        return max(Int(ceil(lockoutEndDate.timeIntervalSince(now))), 0)
    }

    private var isEmailValid: Bool {
        email.contains("@")
    }

    private var isNameValid: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return false }
        return name.range(of: #"^[\p{L}\p{M} ]+$"#, options: .regularExpression) != nil
    }

    private var phoneDigits: String {
        phoneNumber.filter { $0.isNumber }
    }

    private var isPhoneNumberValid: Bool {
        phoneDigits.range(of: "^010[0-9]{8}$", options: .regularExpression) != nil
    }

    private var passwordRuleCount: Int {
        [
            password.range(of: "[A-Z]", options: .regularExpression) != nil,
            password.range(of: "[a-z]", options: .regularExpression) != nil,
            password.range(of: "[0-9]", options: .regularExpression) != nil,
            password.range(of: "[^A-Za-z0-9]", options: .regularExpression) != nil
        ].filter { $0 }.count
    }

    private var isPasswordValid: Bool {
        password.count >= 8 && passwordRuleCount >= 3
    }

    private var isPasswordConfirmationValid: Bool {
        !passwordConfirm.isEmpty && password == passwordConfirm
    }

    private var canSubmit: Bool {
        guard !isLocked, !isSubmitting, isEmailValid, !password.isEmpty else { return false }

        if isSignUpMode {
            return isNameValid && isPhoneNumberValid && isPasswordValid && isPasswordConfirmationValid
        }

        return true
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                header

                fields
                    .padding(.top, 24)

                feedbackArea

                Button(action: submitCredentials) {
                    Text(isSubmitting ? "처리 중..." : (isSignUpMode ? "이메일로 회원가입" : "이메일로 로그인"))
                }
                .buttonStyle(FitPrimaryButtonStyle())
                .disabled(!canSubmit)
                .padding(.top, 16)

                modeSwitchLink

                Link(destination: PrivacyPolicyView.publicURL) {
                    Text("개인정보처리방침 보기")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 46)
            .padding(.bottom, 36)
            .fitResponsiveContent()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(FitcommitDesign.canvas.ignoresSafeArea())
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { date in
            now = date
            if let lockoutEndDate, date >= lockoutEndDate {
                self.lockoutEndDate = nil
                failedLoginCount = 0
                if errorMessage.contains("잠깁니다") {
                    errorMessage = ""
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            Image("FittreeLoginMark")
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
                .clipShape(Circle())
                .accessibilityHidden(true)

            Text("당신의 옷장,\n더 똑똑하게.")
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 22)

            Text(isSignUpMode
                 ? "기본 정보를 입력하고 나만의 스마트 옷장을 시작하세요."
                 : "내 체형과 옷장을 연결해 매일 더 나은 코디를 만나보세요.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var fields: some View {
        VStack(spacing: 10) {
            if isSignUpMode {
                AuthTextField(
                    title: "이름", text: $name, contentType: .name,
                    validationText: name.isEmpty || isNameValid ? nil : "문자와 공백만 입력할 수 있습니다."
                )
            }

            AuthTextField(
                title: "이메일", text: $email, contentType: .username,
                keyboardType: .emailAddress, textInputAutocapitalization: .never,
                validationText: email.isEmpty || isEmailValid ? nil : "@가 포함된 이메일을 입력해주세요."
            )

            if isSignUpMode {
                AuthTextField(
                    title: "휴대전화", text: $phoneNumber, contentType: .telephoneNumber, keyboardType: .phonePad,
                    validationText: phoneNumber.isEmpty || isPhoneNumberValid ? nil : "010으로 시작하는 11자리 번호를 입력해주세요."
                )
                .onChange(of: phoneNumber) { _, value in
                    let formatted = formatPhoneNumber(value)
                    if formatted != value {
                        phoneNumber = formatted
                    }
                }
            }

            AuthSecureField(
                title: "비밀번호", text: $password,
                contentType: isSignUpMode ? .newPassword : .password
            )
            .id(isSignUpMode)

            if isSignUpMode {
                Text("8자 이상, 대/소문자/숫자/특수문자 중 3가지 이상")
                    .font(.caption)
                    .foregroundStyle(password.isEmpty || isPasswordValid ? Color.secondary : .red)
                    .multilineTextAlignment(.center)

                AuthSecureField(
                    title: "비밀번호 확인", text: $passwordConfirm, contentType: .newPassword,
                    validationText: passwordConfirm.isEmpty || isPasswordConfirmationValid ? nil : "비밀번호가 일치하지 않습니다."
                )
            }
        }
    }

    @ViewBuilder
    private var feedbackArea: some View {
        if isLocked {
            AuthFeedbackMessage(
                text: "1분간 계정이 잠깁니다. \(lockoutRemainingSeconds)초 후 다시 시도해주세요.",
                systemImage: "exclamationmark.lock",
                color: .red
            )
        } else if !errorMessage.isEmpty {
            AuthFeedbackMessage(
                text: LocalizedStringKey(errorMessage),
                systemImage: "exclamationmark.circle",
                color: .red
            )
        } else if isSignUpMode && isPasswordConfirmationValid {
            AuthFeedbackMessage(
                text: "입력한 비밀번호가 일치합니다.",
                systemImage: "checkmark.circle",
                color: .green
            )
        }
    }

    private var modeSwitchLink: some View {
        Button {
            withAnimation(reduceMotion ? nil : FitcommitMotion.tabVisibility) {
                isSignUpMode.toggle()
                errorMessage = ""
            }
        } label: {
            Text(isSignUpMode ? "이미 계정이 있나요?  로그인" : "처음이신가요?  회원가입")
                .font(.subheadline.bold())
                .foregroundStyle(FitcommitDesign.primary)
                .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.plain)
        .disabled(isSubmitting)
    }

    private func submitCredentials() {
        errorMessage = ""
        isSubmitting = true

        Task {
            do {
                if isSignUpMode {
                    let requiresConfirmation = try await authenticationManager.signUp(
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                        phoneNumber: phoneDigits,
                        password: password
                    )
                    await MainActor.run {
                        isSubmitting = false
                        if requiresConfirmation {
                            errorMessage = "인증 메일을 확인한 뒤 로그인해주세요."
                        } else {
                            isSignUpMode = false
                            errorMessage = "회원가입이 완료되었습니다. 로그인해주세요."
                        }
                    }
                    return
                }

                try await authenticationManager.signIn(
                    email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                    password: password
                )
                await MainActor.run {
                    failedLoginCount = 0
                    isSubmitting = false
                }
            } catch {
                await MainActor.run {
                    isSubmitting = false
                    failedLoginCount += 1
                    if failedLoginCount >= 10 {
                        lockoutEndDate = Date().addingTimeInterval(lockoutDuration)
                        errorMessage = "1분간 계정이 잠깁니다."
                    } else {
                        errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }

    private func formatPhoneNumber(_ value: String) -> String {
        let digits = String(value.filter { $0.isNumber }.prefix(11))

        if digits.count <= 3 {
            return digits
        }

        let firstBreak = digits.index(digits.startIndex, offsetBy: 3)
        let firstPart = String(digits[..<firstBreak])
        let remaining = String(digits[firstBreak...])

        if digits.count <= 7 {
            return "\(firstPart)-\(remaining)"
        }

        let secondBreak = remaining.index(remaining.startIndex, offsetBy: 4)
        let secondPart = String(remaining[..<secondBreak])
        let thirdPart = String(remaining[secondBreak...])
        return "\(firstPart)-\(secondPart)-\(thirdPart)"
    }
}

private struct AuthTextField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    let contentType: UITextContentType
    var keyboardType: UIKeyboardType = .default
    var textInputAutocapitalization: TextInputAutocapitalization?
    var validationText: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(title, text: $text)
                .textContentType(contentType)
                .keyboardType(keyboardType)
                .textInputAutocapitalization(textInputAutocapitalization)
                .autocorrectionDisabled()
                .padding(.horizontal, 16)
                .modifier(AuthInputStyle())

            if let validationText {
                Text(validationText)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }
}

private struct AuthSecureField: View {
    private enum FocusedInput: Hashable {
        case masked, visible
    }

    let title: LocalizedStringKey
    @Binding var text: String
    let contentType: UITextContentType
    var validationText: LocalizedStringKey?

    @State private var isPasswordVisible = false
    @FocusState private var focusedInput: FocusedInput?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                Group {
                    if isPasswordVisible {
                        TextField(title, text: $text)
                            .focused($focusedInput, equals: .visible)
                    } else {
                        SecureField(title, text: $text)
                            .focused($focusedInput, equals: .masked)
                    }
                }
                .textContentType(contentType)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.leading, 16)

                Button {
                    let shouldKeepFocus = focusedInput != nil
                    isPasswordVisible.toggle()
                    if shouldKeepFocus {
                        focusedInput = isPasswordVisible ? .visible : .masked
                    }
                } label: {
                    Image(systemName: isPasswordVisible ? "eye" : "eye.slash")
                        .foregroundStyle(.secondary)
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPasswordVisible ? "비밀번호 숨기기" : "비밀번호 표시")
            }
            .modifier(AuthInputStyle())

            if let validationText {
                Text(validationText)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }
}

private struct AuthInputStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content
            .padding(.vertical, 3)
            .frame(minHeight: 54)
            .background(colorScheme == .dark ? FitcommitDesign.surface : Color(red: 241 / 255, green: 243 / 255, blue: 248 / 255), in: shape)
            .overlay {
                shape.strokeBorder(FitcommitDesign.border)
                    .allowsHitTesting(false)
            }
    }
}

private struct AuthFeedbackMessage: View {
    let text: LocalizedStringKey
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.caption)

            Text(text)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }
}

#Preview {
    LoginView()
        .environmentObject(AuthenticationManager())
}
