import SwiftUI

enum AppLanguage: String, CaseIterable {
    case system
    case korean = "ko"
    case english = "en"

    static let storageKey = "appLanguage"

    var title: LocalizedStringKey {
        switch self {
        case .system: "시스템 기본값"
        case .korean: "한국어"
        case .english: "English"
        }
    }

    var locale: Locale {
        switch self {
        case .system:
            let language = Bundle.preferredLocalizations(from: ["ko", "en"],
                                                         forPreferences: Locale.preferredLanguages).first
            return Locale(identifier: language ?? "ko")
        case .korean: return Locale(identifier: "ko")
        case .english: return Locale(identifier: "en")
        }
    }

    static func text(_ key: String, locale: Locale) -> String {
        guard let language = locale.language.languageCode?.identifier,
              let path = Bundle.main.path(forResource: language, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return key }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
}

extension View {
    func fitLocalizedNavigationTitle(_ key: String) -> some View {
        modifier(AppLanguageNavigationTitle(key: key))
    }
}

private struct AppLanguageNavigationTitle: ViewModifier {
    @Environment(\.locale) private var locale
    let key: String

    func body(content: Content) -> some View {
        content.navigationTitle(Text(verbatim: AppLanguage.text(key, locale: locale)))
    }
}

struct AppLanguageView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding private var selection: AppLanguage
    @State private var draft: AppLanguage

    init(selection: Binding<AppLanguage>) {
        _selection = selection
        _draft = State(initialValue: selection.wrappedValue)
    }

    var body: some View {
        List {
            ForEach(AppLanguage.allCases, id: \.self) { option in
                Button {
                    draft = option
                } label: {
                    HStack {
                        Text(option.title)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 12)
                        if draft == option {
                            Image(systemName: "checkmark")
                                .foregroundStyle(FitcommitDesign.primary)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(draft == option ? .isSelected : [])
            }
        }
        .scrollContentBackground(.hidden)
        .background(FitcommitDesign.canvas.ignoresSafeArea())
        .fitLocalizedNavigationTitle("앱 언어")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("적용") {
                    selection = draft
                    dismiss()
                }
                .disabled(selection == draft)
            }
        }
    }
}
