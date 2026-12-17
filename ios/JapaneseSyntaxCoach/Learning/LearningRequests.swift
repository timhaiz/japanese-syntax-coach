import Foundation

struct LearningRequests {
    let api: APIClient
    let baseURL: URL

    func makeStudyStateRequest() throws -> URLRequest {
        let url = baseURL.appendingPathComponent("api/study-state")
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw LearningStoreError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "textbookId", value: "builtin-japanese-syntax"), URLQueryItem(name: "course", value: "scenes")]
        guard let requestURL = components.url else { throw LearningStoreError.invalidURL }
        return URLRequest(url: requestURL)
    }

    func makeRecordRequest(_ item: PendingAnswer) throws -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/record-answer"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(RecordAnswerRequest(item))
        return request
    }

    func requestAIGrade(question: TextbookQuestion, answer: String) async -> AIGradeResponse? {
        guard let context = try? await api.requestContext() else { return nil }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/grade-answer"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = [
            "answer": answer,
            "standardAnswer": question.answer,
            "acceptedAnswers": question.acceptedAnswers ?? [],
            "hint": question.hint
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        return try? await api.request(request, boundTo: context)
    }

    func requestAIAnalysis(question: TextbookQuestion, answer: String, token: String?) async -> AIAnalysisResponse {
        let payload: [String: String] = [
            "prompt": question.prompt,
            "answer": answer,
            "standardAnswer": question.answer,
            "hint": question.hint
        ]
        var request = URLRequest(url: baseURL.appendingPathComponent("api/analyze-answer"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let httpStatus = (response as? HTTPURLResponse)?.statusCode ?? 200
            let contentType = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
            if httpStatus >= 400 {
                if let decoded = try? JSONDecoder().decode(AIAnalysisResponse.self, from: data) {
                    return AIAnalysisResponse(
                        analysis: decoded.error ?? decoded.analysis ?? "AI 深度分析仅对会员开放。",
                        words: nil,
                        pitfalls: nil,
                        source: "membership",
                        memberRequired: decoded.memberRequired ?? (httpStatus == 401 || httpStatus == 403),
                        error: decoded.error
                    )
                }
                return AIAnalysisResponse(
                    analysis: httpStatus == 403 ? "AI 深度分析仅对会员开放。" : "AI 深度分析暂不可用。",
                    words: nil,
                    pitfalls: nil,
                    source: "membership",
                    memberRequired: httpStatus == 401 || httpStatus == 403,
                    error: nil
                )
            }
            if contentType.contains("text/event-stream"), let rawStream = String(data: data, encoding: .utf8) {
                var combinedDelta = ""
                for frame in rawStream.components(separatedBy: "\n\n") {
                    guard let dataLine = frame.components(separatedBy: "\n").first(where: { $0.hasPrefix("data: ") }) else {
                        continue
                    }
                    let jsonSlice = String(dataLine.dropFirst(6))
                    if let eventData = jsonSlice.data(using: .utf8),
                       let eventObj = try? JSONSerialization.jsonObject(with: eventData) as? [String: Any],
                       (eventObj["type"] as? String) == "delta",
                       let deltaText = eventObj["text"] as? String {
                        combinedDelta += deltaText
                    }
                }
                let cleaned = combinedDelta
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "^```(?:json)?\\s*", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "\\s*```$", with: "", options: .regularExpression)
                if let finalData = cleaned.data(using: .utf8),
                   let parsed = try? JSONDecoder().decode(AIAnalysisResponse.self, from: finalData) {
                    return parsed
                }
            }
            if let decoded = try? JSONDecoder().decode(AIAnalysisResponse.self, from: data) {
                return decoded
            }
        } catch {
            // Fall through to local coaching fallback.
        }
        return AIAnalysisResponse(
            analysis: "AI 分析暂时不可用，请对照标准答案「\(question.answer)」拆分词语和句型记忆。提示：\(question.hint)",
            words: nil,
            pitfalls: nil,
            source: "fallback",
            memberRequired: false,
            error: nil
        )
    }
}
