import Foundation

/// LLM service for refining speech recognition output via OpenAI-compatible API.
class LLMService {
    var isConfigured: Bool {
        let key = UserDefaults.standard.string(forKey: "llmAPIKey") ?? ""
        let url = UserDefaults.standard.string(forKey: "llmBaseURL") ?? ""
        return !key.isEmpty && !url.isEmpty
    }

    private let systemPrompt = """
    You are a speech recognition post-processor. Your ONLY job is to fix obvious speech recognition errors.

    Rules:
    1. Fix clear homophones/misrecognitions in Chinese (e.g., 配森→Python, 杰森→JSON, 艾屁爱→API)
    2. Fix English technical terms that were incorrectly transcribed into Chinese characters
    3. Fix obvious typos and misheard words
    4. NEVER rewrite, rephrase, polish, or restructure the text
    5. NEVER add or remove content
    6. NEVER change punctuation style or add extra punctuation
    7. If the input looks correct, return it EXACTLY as-is
    8. Preserve the original language mix (Chinese+English) as the speaker intended
    9. Return ONLY the corrected text, no explanations

    Be extremely conservative. When in doubt, keep the original.
    """

    func refine(text: String, completion: @escaping (String?) -> Void) {
        guard isConfigured else {
            completion(nil)
            return
        }

        let baseURL = (UserDefaults.standard.string(forKey: "llmBaseURL") ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let apiKey = UserDefaults.standard.string(forKey: "llmAPIKey") ?? ""
        let model = UserDefaults.standard.string(forKey: "llmModel") ?? "gpt-4o-mini"

        guard let url = URL(string: "\(baseURL)/chat/completions") else {
            completion(nil)
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text],
            ],
            "temperature": 0.1,
            "max_tokens": 2048,
        ]

        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { data, response, error in
            guard let data = data, error == nil else {
                print("⚠️ LLM request failed: \(error?.localizedDescription ?? "unknown")")
                completion(nil)
                return
            }

            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any],
                  let content = message["content"] as? String
            else {
                print("⚠️ LLM response parse failed")
                completion(nil)
                return
            }

            completion(content.trimmingCharacters(in: .whitespacesAndNewlines))
        }.resume()
    }

    /// Test the LLM connection with a simple request
    func testConnection(baseURL: String, apiKey: String, model: String, completion: @escaping (Bool, String) -> Void) {
        let cleanURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(cleanURL)/chat/completions") else {
            completion(false, "Invalid URL")
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10

        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "Hi"]],
            "max_tokens": 5,
        ]

        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(false, "Connection failed: \(error.localizedDescription)")
                return
            }
            guard let httpResponse = response as? HTTPURLResponse else {
                completion(false, "Invalid response")
                return
            }
            if httpResponse.statusCode == 200 {
                completion(true, "Connection successful ✓")
            } else {
                let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                completion(false, "HTTP \(httpResponse.statusCode): \(body.prefix(200))")
            }
        }.resume()
    }
}
