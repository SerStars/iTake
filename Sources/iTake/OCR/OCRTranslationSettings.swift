import Foundation

enum OCRTranslationSettings {
    static let autoCopyTranslationKey = "iTake.ocr.autoCopyTranslation"
    static let defaultTargetLanguageKey = "iTake.ocr.defaultTargetLanguage"

    static var defaultTargetLanguageCode: String {
        let stored = UserDefaults.standard.string(forKey: defaultTargetLanguageKey)
        if let stored, !stored.isEmpty {
            return stored
        }
        return Locale.current.language.languageCode?.identifier ?? "en"
    }
}
