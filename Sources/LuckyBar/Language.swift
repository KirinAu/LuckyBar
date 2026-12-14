import SwiftUI

enum AppLanguage: String {
    case system, english = "en", chinese = "zh-Hans"

    static let key = "appLanguage"

    static var isChinese: Bool {
        switch AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system {
        case .english: return false
        case .chinese: return true
        case .system: return Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
        }
    }
}

/// Picks the text for the current language. Both versions sit side by side so neither gets forgotten.
/// `PanelView` rebuilds itself when the setting changes, so switching takes effect immediately.
func tr(_ english: String, _ chinese: String) -> String { AppLanguage.isChinese ? chinese : english }

extension View {
    /// Keeps Simplified Chinese glyphs and punctuation even when macOS prefers Traditional Chinese.
    @ViewBuilder func typesetForAppLanguage() -> some View {
        if #available(macOS 14, *) {
            typesettingLanguage(.init(identifier: "zh-Hans"), isEnabled: AppLanguage.isChinese)
        } else {
            self
        }
    }
}
