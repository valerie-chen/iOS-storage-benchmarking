import Foundation

struct AnthropicClient {
    let apiKey: String
    private static let model    = "claude-opus-4-7"
    private static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    func stream(_ userMessage: String, system: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    var req = URLRequest(url: Self.endpoint)
                    req.httpMethod = "POST"
                    req.setValue(apiKey,        forHTTPHeaderField: "x-api-key")
                    req.setValue("2023-06-01",  forHTTPHeaderField: "anthropic-version")
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.httpBody = try JSONSerialization.data(withJSONObject: [
                        "model": Self.model,
                        "max_tokens": 1024,
                        "stream": true,
                        "system": system,
                        "messages": [["role": "user", "content": userMessage]]
                    ] as [String: Any])

                    let (bytes, response) = try await URLSession.shared.bytes(for: req)
                    guard let http = response as? HTTPURLResponse else {
                        throw URLError(.badServerResponse)
                    }
                    guard http.statusCode == 200 else {
                        throw AnthropicError.http(http.statusCode)
                    }

                    for try await line in bytes.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let payload = String(line.dropFirst(6))
                        guard
                            let data  = payload.data(using: .utf8),
                            let obj   = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                            (obj["type"] as? String) == "content_block_delta",
                            let delta = obj["delta"] as? [String: Any],
                            (delta["type"] as? String) == "text_delta",
                            let text  = delta["text"] as? String
                        else { continue }
                        continuation.yield(text)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

enum AnthropicError: LocalizedError {
    case http(Int)
    var errorDescription: String? {
        guard case .http(let code) = self else { return nil }
        switch code {
        case 401: return "Invalid API key (HTTP 401). Check your key at console.anthropic.com."
        case 429: return "Rate limited (HTTP 429). Wait a moment and try again."
        default:  return "API error HTTP \(code)."
        }
    }
}
