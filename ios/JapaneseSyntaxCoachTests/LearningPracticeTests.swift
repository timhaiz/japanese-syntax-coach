import XCTest
@testable import JapaneseSyntaxCoach

final class LearningPracticeTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func date(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    func testDailyGoalAndStreakSurviveRelaunchAndCrossDaylightSaving() throws {
        var practice = DailyPractice()
        practice.setGoal(8)
        practice.recordAnswer(at: date(7, hour: 23), calendar: calendar)
        practice.recordAnswer(at: date(8, hour: 0), calendar: calendar)
        practice.recordAnswer(at: date(8, hour: 15), calendar: calendar)

        let restored = try JSONDecoder().decode(DailyPractice.self, from: JSONEncoder().encode(practice))
        XCTAssertEqual(restored.summary(at: date(8), calendar: calendar), .init(answered: 2, goal: 8, streak: 2))
        XCTAssertEqual(restored.summary(at: date(9), calendar: calendar), .init(answered: 0, goal: 8, streak: 2))
        XCTAssertEqual(restored.summary(at: date(10), calendar: calendar), .init(answered: 0, goal: 8, streak: 0))
    }

    func testReminderSchedulesAtFirstEveningAtOrAfterDueDate() {
        let now = date(7)
        XCTAssertEqual(ReviewReminder.fireDate(for: date(6), now: now, calendar: calendar), date(7, hour: 20))
        XCTAssertEqual(ReviewReminder.fireDate(for: date(8, hour: 20), now: now, calendar: calendar), date(8, hour: 20))
        XCTAssertEqual(ReviewReminder.fireDate(for: date(8, hour: 21), now: now, calendar: calendar), date(9, hour: 20))
    }

    @MainActor
    func testFirstLessonDictationUsesBundledJapaneseAudioAndChecksOrder() throws {
        let textbook = try TextbookRepository.loadBundled().course
        let lesson = try XCTUnwrap(textbook.lessons.first)
        let prompts = DictationPrompt.make(for: lesson, textbookID: textbook.id)
        XCTAssertEqual(prompts.count, 2)
        let prompt = try XCTUnwrap(prompts.first)
        XCTAssertNotNil(JapaneseSpeechPlayer.bundledAudioURL(for: prompt.audioText, textbookID: textbook.id))
        let correctOrder = WordTokenizer.tokenize(prompt.answer)
        XCTAssertTrue(prompt.matches(correctOrder.joined()))
        XCTAssertFalse(prompt.matches(correctOrder.reversed().joined()))
        XCTAssertTrue(DictationPrompt.make(for: lesson, textbookID: "custom").isEmpty)
    }

    @MainActor
    func testSkeletonHintProvidesNonSpoilerStructureAndParticles() throws {
        let translation = try decodeQuestion(
            id: "L01-Q010",
            type: "翻译",
            answer: "私は毎朝コーヒーを飲みます。",
            hint: "注意动作对象"
        )
        let hint = AnswerEvaluator.skeletonHint(for: translation)
        XCTAssertTrue(hint.contains("注意动作对象"))
        XCTAssertTrue(hint.contains("参考词块数"))
        XCTAssertTrue(hint.contains("留意助词：は / を"))
        XCTAssertFalse(hint.contains("コーヒー"))

        let particle = try decodeQuestion(
            id: "L01-Q011",
            type: "助词",
            answer: "を",
            hint: "提示宾语"
        )
        let particleHint = AnswerEvaluator.skeletonHint(for: particle)
        XCTAssertEqual(particleHint, "提示宾语")
    }

    @MainActor
    func testErrorTagBucketsGroupAndFilterMistakeQuestions() throws {
        let q1 = try decodeQuestion(id: "Q1", type: "助词", answer: "は", hint: "助词")
        let q2 = try decodeQuestion(id: "Q2", type: "翻译", answer: "食べません", hint: "否定变化")
        let q3 = try decodeQuestion(id: "Q3", type: "翻译", answer: "私は学生です", hint: "助词选择")
        let buckets = LearningStore.errorTagBuckets(for: [q1, q2, q3])
        XCTAssertEqual(buckets.first?.tag, "助词")
        XCTAssertEqual(buckets.first?.count, 2)
        XCTAssertEqual(LearningStore.questions(matchingTag: "活用", in: [q1, q2, q3]).map(\.id), ["Q2"])
    }

    @MainActor
    func testBundledAudioMatchesParentheticalExampleText() throws {
        let manifestData = Data(#"{"sentences":{"私は朝の放送の係です。":"sample.mp3"}}"#.utf8)
        let directory = URL(fileURLWithPath: "/tmp/JapaneseAudio", isDirectory: true)
        let resolved = JapaneseSpeechPlayer.bundledAudioURL(
            for: "私は朝の放送の係です。（我负责早间广播。）",
            textbookID: "builtin-japanese-syntax",
            manifestData: manifestData,
            directory: directory,
            fileExists: { $0.lastPathComponent == "sample.mp3" }
        )
        XCTAssertEqual(resolved?.lastPathComponent, "sample.mp3")
    }

    private func decodeQuestion(id: String, type: String, answer: String, hint: String) throws -> TextbookQuestion {
        let object: [String: Any] = [
            "id": id,
            "lessonId": 1,
            "type": type,
            "prompt": "题目",
            "answer": answer,
            "hint": hint
        ]
        return try JSONDecoder().decode(TextbookQuestion.self, from: JSONSerialization.data(withJSONObject: object))
    }
}
