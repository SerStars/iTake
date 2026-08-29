import Foundation

enum GoogleTranslateError: Error {
    case invalidResponse
}

enum GoogleTranslateService {
    struct Result {
        let text: String
        let detectedSourceLanguageCode: String?
    }

    private struct Response: Decodable {
        let translation: String?
        let sourceLanguage: String?
    }

    // Public key Google's own Chrome "Translate" feature uses for this endpoint; widely relied on
    // by other open-source translate clients since it isn't tied to a personal/billable project.
    private static let apiKey = "AIzaSyDLEeFI5OtFBwYBIoK_jj5m32rZK5CkCXA"

    static func translate(
        _ text: String, from sourceLanguageCode: String = "auto",
        to targetLanguageCode: String = Self.deviceLanguageCode
    ) async throws -> Result {
        var components = URLComponents(
            string: "https://translate-pa.googleapis.com/v1/translate"
        )!
        components.queryItems = [
            URLQueryItem(name: "params.client", value: "gtx"),
            URLQueryItem(name: "dataTypes", value: "TRANSLATION"),
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "query.sourceLanguage", value: sourceLanguageCode),
            URLQueryItem(name: "query.targetLanguage", value: targetLanguageCode),
            URLQueryItem(name: "query.text", value: text),
        ]
        guard let url = components.url else { throw GoogleTranslateError.invalidResponse }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200,
            (httpResponse.value(forHTTPHeaderField: "Content-Type") ?? "").contains("json")
        else {
            throw GoogleTranslateError.invalidResponse
        }

        let decoded = try JSONDecoder().decode(Response.self, from: data)
        guard let translated = decoded.translation, !translated.isEmpty else {
            throw GoogleTranslateError.invalidResponse
        }
        return Result(text: translated, detectedSourceLanguageCode: decoded.sourceLanguage)
    }

    private static var deviceLanguageCode: String {
        Locale.current.language.languageCode?.identifier ?? "en"
    }
}
