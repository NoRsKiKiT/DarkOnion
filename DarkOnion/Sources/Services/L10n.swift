import Foundation

enum AppLanguage: String, CaseIterable, Codable, Identifiable {
    case ru = "ru"
    case en = "en"
    var id: String { rawValue }
    var title: String { self == .ru ? "Русский" : "English" }
}

@MainActor
enum L10n {
    static var isEnglish: Bool { AppSettings.shared.language == .en }

    static func t(_ ru: String, _ en: String) -> String {
        isEnglish ? en : ru
    }
}
