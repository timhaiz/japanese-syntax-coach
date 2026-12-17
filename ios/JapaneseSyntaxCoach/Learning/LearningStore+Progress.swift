import Foundation

extension LearningStore {
    func nextMistakeReviewDate(pending: [PendingAnswer], now: Date = .now) -> Date? {
        let builtinID = "builtin-japanese-syntax"
        let visible = Set(builtinTextbook?.questions.map(\.id) ?? [])
        var mistakeIDs = Set(localProgressByTextbook[builtinID]?.mistakeQuestionIds ?? []).intersection(visible)
        if let builtinTextbook, let cloudMistakes = studyState?.mistakeQuestions(in: builtinTextbook) {
            mistakeIDs.formUnion(cloudMistakes.map(\.id))
        }

        // Pending answers are newer than the cached cloud schedule for the same question.
        var locallyDue = Set<String>()
        for item in pending where visible.contains(item.questionId) {
            if !item.correct {
                mistakeIDs.insert(item.questionId)
                locallyDue.insert(item.questionId)
            } else {
                locallyDue.remove(item.questionId)
                if ["mistakes", "lesson_replay"].contains(item.mode) {
                    mistakeIDs.remove(item.questionId)
                }
            }
        }
        let pendingIDs = Set(pending.map(\.questionId))
        if !locallyDue.isEmpty || studyState?.dueQuestionIds.contains(where: {
            mistakeIDs.contains($0) && !pendingIDs.contains($0)
        }) == true { return now }
        return studyState?.reviewSchedule?.compactMap { review in
            mistakeIDs.contains(review.questionId) && !pendingIDs.contains(review.questionId) ? review.dueDate : nil
        }.min()
    }

    func textbookProgressPercent(for targetTextbook: Textbook) -> Int {
        let counts = targetTextbook.questionCountsPerLesson()
        let total = counts.reduce(0, +)
        guard total > 0 else { return 0 }
        let answered = targetTextbook.lessons.enumerated().reduce(0) { sum, item in
            let maxCount = counts[item.offset]
            let done = lessonAnsweredCount(for: item.element.id, in: targetTextbook)
            return sum + min(max(0, done), maxCount)
        }
        return min(100, Int((Double(answered) / Double(total) * 100.0).rounded()))
    }

    func textbookCompletedLessonCount(for targetTextbook: Textbook) -> Int {
        let completedSet = completedLessonIDs(in: targetTextbook)
        return targetTextbook.lessons.filter { completedSet.contains($0.id) }.count
    }

    func lessonAnsweredCount(for lessonId: Int, in targetTextbook: Textbook? = nil) -> Int {
        let resolved = targetTextbook ?? textbook
        guard let resolved else { return 0 }
        let localDone = localProgressByTextbook[resolved.id]?.lessonDone[lessonId] ?? 0
        if resolved.isBuiltin, let cloudDone = studyState?.lessons.first(where: { $0.lessonId == lessonId })?.answeredCount {
            return max(localDone, cloudDone)
        }
        return localDone
    }

    func lessonCorrectCount(for lessonId: Int, in targetTextbook: Textbook? = nil) -> Int {
        let resolved = targetTextbook ?? textbook
        guard let resolved else { return 0 }
        let localCorrect = localProgressByTextbook[resolved.id]?.lessonCorrect[lessonId] ?? 0
        if resolved.isBuiltin, let cloudCorrect = studyState?.lessons.first(where: { $0.lessonId == lessonId })?.correctCount {
            return max(localCorrect, cloudCorrect)
        }
        return localCorrect
    }

    func completedLessonIDs(in targetTextbook: Textbook? = nil) -> Set<Int> {
        let resolved = targetTextbook ?? textbook
        guard let resolved else { return [] }
        var ids = Set(localProgressByTextbook[resolved.id]?.completedLessonIds ?? [])
        if resolved.isBuiltin, let cloudLessons = studyState?.lessons {
            for item in cloudLessons where item.completedAt != nil {
                ids.insert(item.lessonId)
            }
        }
        for lesson in resolved.lessons {
            let maxQuestions = max(1, Self.orderedQuestions(for: lesson.id, in: resolved).count)
            if lessonAnsweredCount(for: lesson.id, in: resolved) >= maxQuestions {
                ids.insert(lesson.id)
            }
        }
        return ids.intersection(resolved.lessons.map(\.id))
    }

    func lessonProgressPercent(for lessonId: Int, in targetTextbook: Textbook? = nil) -> Int {
        let resolved = targetTextbook ?? textbook
        guard let resolved else { return 0 }
        let total = max(1, Self.orderedQuestions(for: lessonId, in: resolved).count)
        let answered = min(total, lessonAnsweredCount(for: lessonId, in: resolved))
        return min(100, Int((Double(answered) / Double(total) * 100.0).rounded()))
    }

    func isLessonUnlocked(_ lessonId: Int, in targetTextbook: Textbook? = nil) -> Bool {
        let resolved = targetTextbook ?? textbook
        guard let resolved else { return true }
        guard let index = resolved.lessons.firstIndex(where: { $0.id == lessonId }) else { return true }
        if index == 0 { return true }
        let completed = completedLessonIDs(in: resolved)
        if completed.contains(lessonId) || lessonAnsweredCount(for: lessonId, in: resolved) > 0 {
            return true
        }
        let previousLessonId = resolved.lessons[index - 1].id
        return completed.contains(previousLessonId)
    }

    func activeCurrentLesson() -> TextbookLesson? {
        guard let textbook else { return nil }
        let completed = completedLessonIDs(in: textbook)
        return textbook.lessons.first { !completed.contains($0.id) } ?? textbook.lessons.last
    }

    func activeMistakeQuestions() -> [TextbookQuestion]? {
        guard let textbook else { return nil }
        if textbook.isBuiltin {
            if let cloudMistakes = studyState?.mistakeQuestions(in: textbook) {
                let localIds = localProgressByTextbook[textbook.id]?.mistakeQuestionIds ?? []
                if localIds.isEmpty { return cloudMistakes }
                var combined = cloudMistakes
                for id in localIds where !combined.contains(where: { $0.id == id }) {
                    if let q = textbook.questions.first(where: { $0.id == id }) {
                        combined.append(q)
                    }
                }
                return combined
            }
            if let local = localProgressByTextbook[textbook.id] {
                return local.mistakeQuestionIds.compactMap { id in
                    textbook.questions.first(where: { $0.id == id })
                }
            }
            return nil
        }
        let ids = localProgressByTextbook[textbook.id]?.mistakeQuestionIds ?? []
        return ids.compactMap { id in
            textbook.questions.first(where: { $0.id == id })
        }
    }

    func mixedPracticeQuestions(limit: Int = 20) -> [TextbookQuestion] {
        guard let textbook else { return [] }
        let completed = completedLessonIDs(in: textbook)
        var pool: [TextbookQuestion] = []
        if textbook.isBuiltin, let dueIds = studyState?.dueQuestionIds, !dueIds.isEmpty {
            let dueSet = Set(dueIds)
            pool.append(contentsOf: textbook.questions.filter { dueSet.contains($0.id) })
        }
        for lessonId in completed.sorted() {
            for q in Self.orderedQuestions(for: lessonId, in: textbook) where !pool.contains(where: { $0.id == q.id }) {
                pool.append(q)
            }
        }
        if pool.isEmpty, let firstLesson = textbook.lessons.first {
            pool = Self.orderedQuestions(for: firstLesson.id, in: textbook)
        }
        return Array(pool.prefix(max(1, limit)))
    }

    func dueReviewQuestions(limit: Int = 20) -> [TextbookQuestion] {
        guard let textbook, textbook.isBuiltin, let dueIds = studyState?.dueQuestionIds, !dueIds.isEmpty else {
            return []
        }
        let dueSet = Set(dueIds)
        let matched = textbook.questions.filter { dueSet.contains($0.id) }
        return Array(matched.prefix(max(1, limit)))
    }

    static func orderedQuestions(for lessonId: Int, in textbook: Textbook) -> [TextbookQuestion] {
        let order = ["选择": 0, "助词": 1, "翻译": 2, "问答": 3]
        return textbook.questions.enumerated()
            .filter { $0.element.lessonId == lessonId }
            .sorted { lhs, rhs in
                let leftOrder = order[lhs.element.type] ?? Int.max
                let rightOrder = order[rhs.element.type] ?? Int.max
                return leftOrder == rightOrder ? lhs.offset < rhs.offset : leftOrder < rightOrder
            }
            .prefix(20)
            .map(\.element)
    }

    /// Groups questions by their knowledge/error tags for targeted weak-spot drills.
    static func errorTagBuckets(for questions: [TextbookQuestion]) -> [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for question in questions {
            for tag in Set(AnswerEvaluator.knowledgeTags(question: question)) {
                counts[tag, default: 0] += 1
            }
        }
        return counts
            .map { (tag: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                lhs.count == rhs.count ? lhs.tag < rhs.tag : lhs.count > rhs.count
            }
    }

    static func questions(matchingTag tag: String, in questions: [TextbookQuestion]) -> [TextbookQuestion] {
        questions.filter { AnswerEvaluator.knowledgeTags(question: $0).contains(tag) }
    }
}
