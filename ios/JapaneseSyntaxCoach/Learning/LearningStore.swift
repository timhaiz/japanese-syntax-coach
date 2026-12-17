import Combine
import CryptoKit
import Foundation

@MainActor
final class LearningStore: ObservableObject {
    @Published private(set) var textbook: Textbook?
    @Published private(set) var builtinTextbook: Textbook?
    @Published private(set) var localProgressByTextbook: [String: LocalTextbookProgress] = [:]
    @Published var lessonSummary: LessonCompletionSummary?
    @Published private(set) var textbookError: String?
    @Published private(set) var studyState: StudyState?
    @Published private(set) var isShowingCachedStudyState = false
    @Published private(set) var pendingCount = 0
    @Published private(set) var pendingCountIsKnown = true
    @Published private(set) var hasPossibleLegacyQueue = false
    @Published private(set) var syncState: LearningSyncState = .notSignedIn
    @Published private(set) var dailyPractice = DailyPractice()

    var userEmail: String? {
        auth.userEmail
    }

    var learnerDisplayName: String {
        guard let email = auth.userEmail?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty else {
            return "学习者"
        }
        return email.components(separatedBy: "@").first ?? email
    }

    private let auth: AuthSessionStore
    private let api: APIClient
    private let requests: LearningRequests
    private let files: LearningFiles
    private lazy var reviewReminder = ReviewReminder()
    private var activeUserKey: String?
    private var activeAuthGeneration: AuthGenerationSnapshot?
    private var queue: OfflineAnswerQueue?
    private var accountGeneration = UUID()
    private var authSubscription: AnyCancellable?

    init(
        auth: AuthSessionStore,
        fileManager: FileManager = .default,
        supportDirectory: URL? = nil,
        apiSession: URLSession = .shared,
        apiBaseURL: URL = AppConfiguration.webURL
    ) {
        self.auth = auth
        self.api = APIClient(session: apiSession, tokenProvider: auth)
        self.requests = LearningRequests(api: api, baseURL: apiBaseURL)
        self.files = LearningFiles(fileManager: fileManager, supportDirectoryOverride: supportDirectory)
        files.removeRetiredContentPackages()
        authSubscription = auth.$session.sink { [weak self] session in
            guard let self else { return }
            self.activateAccount(session: session)
        }
    }

    func loadStudyState() async {
        loadTextbook()
        guard auth.phase == .signedIn, let session = auth.session, Self.accountKey(session.userID) != nil else {
            syncState = .notSignedIn
            return
        }
        activateAccount(session: session)
        guard activeUserKey != nil, let queue else { return }
        let deletionFrozen = queue.isDeletionFrozen
        refreshPendingCount(from: queue)
        guard !deletionFrozen else { return }

        let generation = accountGeneration
        let deletionEpoch = queue.deletionEpoch
        syncState = .loading
        let context: APIRequestContext
        do {
            guard let captured = try await api.requestContext() else {
                if generation == accountGeneration {
                    refreshPendingCount(from: queue)
                    syncState = .error("无法确认登录账号，云端学习进度未读取。")
                }
                return
            }
            guard generation == accountGeneration, isCurrent(captured) else { return }
            context = captured
        } catch {
            if generation == accountGeneration {
                refreshPendingCount(from: queue)
                syncState = .error("无法确认登录账号，云端学习进度未读取。")
            }
            return
        }
        do {
            let request = try requests.makeStudyStateRequest()
            let confirmed: StudyState = try await api.request(request, boundTo: context)
            guard generation == accountGeneration, auth.phase == .signedIn, isCurrent(context) else { return }
            let becameFrozen = queue.isDeletionFrozen
            let currentDeletionEpoch = queue.deletionEpoch
            refreshPendingCount(from: queue)
            guard !becameFrozen, currentDeletionEpoch == deletionEpoch else { return }
            let canonicalTextbook = builtinTextbook ?? textbook
            guard confirmed.mistakeStateAvailable != true ||
                    (canonicalTextbook.map { confirmed.mistakeQuestions(in: $0) != nil } == true) else {
                syncState = pendingCountIsKnown
                    ? .error("云端原子错题状态无效，已保留现有学习进度。")
                    : .error("待同步队列无法读取，原文件已保留，请勿清除数据。")
                return
            }
            studyState = confirmed
            isShowingCachedStudyState = false
            refreshPendingCount(from: queue)
            files.persist(confirmed, to: files.userURL(.studyState, key: activeUserKey))
            refreshReviewReminder()
            if !pendingCountIsKnown {
                syncState = .error("待同步队列无法读取，原文件已保留，请勿清除数据。")
            } else {
                syncState = pendingCount > 0 ? .pending : .synced
            }
        } catch {
            guard generation == accountGeneration, auth.phase == .signedIn, isCurrent(context) else { return }
            refreshPendingCount(from: queue)
            if studyState == nil { loadCachedStudyState() }
            if !pendingCountIsKnown {
                syncState = .error("待同步队列无法读取，原文件已保留，请勿清除数据。")
            } else {
                syncState = isOffline(error) ? .offline : .error("云端学习进度暂时无法读取。")
            }
        }
    }

    @discardableResult
    func submit(_ answer: AnswerSubmission) async -> Bool {
        guard auth.phase == .signedIn, let session = auth.session, Self.accountKey(session.userID) != nil else {
            syncState = .notSignedIn
            return false
        }
        activateAccount(session: session)
        loadTextbook()
        guard let textbook, queue?.isDeletionFrozen != true else { return false }
        recordLocalProgress(for: textbook.id, submission: answer)
        if !textbook.isBuiltin {
            recordDailyAnswer()
            return true
        }
        guard let queue else {
            pendingCountIsKnown = false
            syncState = .error("答案无法保存到待同步队列，未上传，请保留答案并稍后重试。")
            return false
        }
        refreshPendingCount(from: queue)
        let expectedVersion: Int?
        if studyState?.mistakeStateAvailable == true {
            expectedVersion = nextMistakeVersion(for: answer.question.id, in: queue)
            guard expectedVersion != nil else {
                syncState = .error("原子错题状态不可用，答案未入队或上传。请先重新读取学习进度。")
                return false
            }
        } else {
            expectedVersion = nil
        }
        let limit = Self.orderedQuestions(for: answer.question.lessonId, in: textbook).count
        let item = answer.pendingAnswer(expectedMistakeVersion: expectedVersion, questionLimit: max(1, limit))
        guard queue.enqueue(item) else {
            refreshPendingCount(from: queue)
            syncState = .error("答案无法保存到待同步队列，未上传，请保留答案并稍后重试。")
            return false
        }
        refreshPendingCount(from: queue)
        recordDailyAnswer()
        refreshReviewReminder()
        syncState = .pending
        await retryPending()
        return true
    }

    func retryPending() async {
        guard auth.phase == .signedIn, let session = auth.session, Self.accountKey(session.userID) != nil else {
            syncState = .notSignedIn
            return
        }
        activateAccount(session: session)
        guard let queue else {
            pendingCountIsKnown = false
            syncState = .error("待同步队列无法读取，原文件已保留，请勿清除数据。")
            return
        }
        refreshPendingCount(from: queue)
        guard pendingCountIsKnown else {
            syncState = .error("待同步队列无法读取，原文件已保留，请勿清除数据。")
            return
        }
        guard !queue.peek().isEmpty else {
            refreshPendingCount(from: queue)
            if studyState != nil { syncState = isShowingCachedStudyState ? .offline : .synced }
            return
        }

        let generation = accountGeneration
        let requestContext: APIRequestContext?
        do {
            requestContext = try await api.requestContext()
        } catch {
            if generation == accountGeneration { syncState = .error("无法确认登录账号，答案仍保留在待同步队列。") }
            return
        }
        guard generation == accountGeneration else { return }
        guard let context = requestContext, isCurrent(context) else {
            syncState = .error("无法确认登录账号，答案仍保留在待同步队列。")
            return
        }
        var submissionError: Error?
        let result = await queue.retry(shouldRemove: { [weak self] in
            guard let self else { return false }
            return generation == self.accountGeneration && self.isCurrent(context)
        }) { [weak self, api] item in
            guard let self, generation == self.accountGeneration, self.auth.phase == .signedIn,
                  self.isCurrent(context) else { return false }
            if self.studyState?.mistakeStateAvailable == true, item.expectedMistakeVersion == nil {
                submissionError = MistakeSyncError.legacyItemRequiresReview
                return false
            }
            self.syncState = .syncing
            do {
                let request = try self.requests.makeRecordRequest(item)
                let response: RecordAnswerResponse = try await api.request(request, boundTo: context)
                guard generation == self.accountGeneration, self.auth.phase == .signedIn,
                      self.isCurrent(context) else { return false }
                return response.confirms(item)
            } catch {
                submissionError = error
                throw error
            }
        }
        guard generation == accountGeneration, auth.phase == .signedIn else { return }
        guard case let .completed(sentCount) = result else { return }
        refreshPendingCount(from: queue)
        if pendingCount > 0 {
            if let submissionError {
                syncState = retryErrorState(submissionError)
            } else {
                syncState = .error("服务器尚未确认写入，答案已保留，请重试。")
            }
            return
        }

        syncState = .synced
        if sentCount > 0 { await loadStudyState() }
    }

    private func nextMistakeVersion(for questionId: String, in queue: OfflineAnswerQueue) -> Int? {
        let canonical = builtinTextbook ?? textbook
        guard let canonical, studyState?.mistakeQuestions(in: canonical) != nil,
              canonical.questions.contains(where: { $0.id == questionId }) else { return nil }
        if let latest = queue.peek().last(where: { $0.questionId == questionId }) {
            guard let version = latest.expectedMistakeVersion, version < 9_007_199_254_740_991 else { return nil }
            return version + 1
        }
        guard let version = studyState?.mistakeVersion(for: questionId), version <= 9_007_199_254_740_991 else { return nil }
        return version
    }

    private func refreshPendingCount(from queue: OfflineAnswerQueue) {
        guard let count = queue.knownPendingCount else {
            pendingCountIsKnown = false
            return
        }
        pendingCountIsKnown = true
        pendingCount = count
    }

    private func retryErrorState(_ error: Error) -> LearningSyncState {
        if error as? MistakeSyncError == .legacyItemRequiresReview {
            return .error("队列中有旧答案缺少原子版本，已保留且不会自动写入。请人工核对后处理。")
        }
        switch LearningSyncFailure.classify(error) {
        case .offline: return .offline
        case let .message(message): return .error(message)
        }
    }

    private func activateAccount(session: AuthSession?) {
        guard let key = Self.accountKey(session?.userID) else {
            clearUserScopedData()
            return
        }
        hasPossibleLegacyQueue = files.legacyQueueExists(email: session?.email)
        let authGeneration = auth.generationSnapshot()
        guard key != activeUserKey || authGeneration != activeAuthGeneration else { return }

        accountGeneration = UUID()
        activeAuthGeneration = authGeneration
        if key != activeUserKey { reviewReminder.update(nextDue: nil) }
        activeUserKey = key
        dailyPractice = files.load(DailyPractice.self, from: files.userURL(.dailyPractice, key: key)) ?? DailyPractice()
        queue = OfflineAnswerQueue(fileURL: files.queueURL(for: key))
        if let queue { refreshPendingCount(from: queue) }
        studyState = nil
        isShowingCachedStudyState = false
        lessonSummary = nil
        if queue?.isAvailable == false {
            syncState = .error("待同步队列无法读取，原文件已保留，请勿清除数据。")
        } else if pendingCount > 0 {
            syncState = .pending
        } else {
            syncState = .loading
        }
        textbook = builtinTextbook
        loadTextbook()
        loadLocalProgress()
        loadCachedStudyState()
        refreshReviewReminder()
    }

    func clearUserScopedData() {
        reviewReminder.update(nextDue: nil)
        accountGeneration = UUID()
        activeUserKey = nil
        activeAuthGeneration = nil
        queue = nil
        pendingCount = 0
        pendingCountIsKnown = true
        hasPossibleLegacyQueue = false
        studyState = nil
        isShowingCachedStudyState = false
        localProgressByTextbook = [:]
        dailyPractice = DailyPractice()
        lessonSummary = nil
        if let builtinTextbook {
            textbook = builtinTextbook
        }
        syncState = .notSignedIn
    }

    func setDailyGoal(_ goal: Int) {
        guard activeUserKey != nil, queue?.isDeletionFrozen != true else { return }
        dailyPractice.setGoal(goal)
        persistDailyPractice()
    }

    func recordDailyAnswer() {
        guard activeUserKey != nil, queue?.isDeletionFrozen != true else { return }
        dailyPractice.recordAnswer()
        persistDailyPractice()
    }

    /// False means iOS permissions must be enabled before this setting can turn on.
    func setReviewReminders(_ enabled: Bool) async throws -> Bool {
        guard activeUserKey != nil, queue?.isDeletionFrozen != true else { return true }
        let generation = accountGeneration
        if enabled {
            let permitted = try await reviewReminder.requestPermission()
            guard generation == accountGeneration else { return true }
            guard permitted else { return false }
        }
        dailyPractice.remindersEnabled = enabled
        persistDailyPractice()
        refreshReviewReminder()
        return true
    }

    func refreshReviewReminder() {
        guard activeUserKey != nil, dailyPractice.remindersEnabled, queue?.isDeletionFrozen != true else {
            reviewReminder.update(nextDue: nil)
            return
        }
        let nextDue = nextMistakeReviewDate(pending: queue?.peek() ?? [])
        reviewReminder.update(nextDue: nextDue)
    }

    private func persistDailyPractice() {
        files.persist(dailyPractice, to: files.userURL(.dailyPractice, key: activeUserKey))
    }

    func recordLessonCompletion(
        lessonId: Int,
        correct: Int,
        total: Int,
        mistakeQuestionIds: [String],
        replayed: Bool
    ) {
        guard let activeId = textbook?.id else { return }
        var progress = localProgressByTextbook[activeId] ?? LocalTextbookProgress()
        if !replayed, !progress.completedLessonIds.contains(lessonId) {
            progress.completedLessonIds.append(lessonId)
            progress.completedLessonIds.sort()
        }
        progress.lessonDone[lessonId] = max(progress.lessonDone[lessonId] ?? 0, total)
        progress.lessonCorrect[lessonId] = max(progress.lessonCorrect[lessonId] ?? 0, correct)
        localProgressByTextbook[activeId] = progress
        files.persist(localProgressByTextbook, to: files.userURL(.localProgress, key: activeUserKey))
        lessonSummary = LessonCompletionSummary(
            lessonId: lessonId,
            correct: correct,
            total: total,
            mistakeQuestionIds: mistakeQuestionIds,
            replayed: replayed
        )
    }

    func requestAIGrade(question: TextbookQuestion, answer: String) async -> AIGradeResponse? {
        await requests.requestAIGrade(question: question, answer: answer)
    }

    func requestAIAnalysis(question: TextbookQuestion, answer: String) async -> AIAnalysisResponse {
        await requests.requestAIAnalysis(question: question, answer: answer, token: auth.session?.accessToken)
    }

    private func recordLocalProgress(for textbookId: String, submission: AnswerSubmission) {
        var progress = localProgressByTextbook[textbookId] ?? LocalTextbookProgress()
        let limit = textbook.map { Self.orderedQuestions(for: submission.question.lessonId, in: $0).count } ?? 20
        progress.record(
            question: submission.question,
            isCorrect: submission.evaluation.isCorrect,
            errorTags: submission.evaluation.errorTags,
            mode: submission.mode,
            questionLimit: max(1, limit)
        )
        localProgressByTextbook[textbookId] = progress
        files.persist(localProgressByTextbook, to: files.userURL(.localProgress, key: activeUserKey))
    }

    private func loadLocalProgress() {
        if let url = files.userURL(.localProgress, key: activeUserKey),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: LocalTextbookProgress].self, from: data) {
            localProgressByTextbook = decoded
        } else {
            localProgressByTextbook = [:]
        }
    }

    func deleteAccount() async throws {
        try await deleteAccountWhenSafe()
    }

    private func deleteAccountWhenSafe() async throws {
        guard auth.phase == .signedIn, let session = auth.session, Self.accountKey(session.userID) != nil else { throw LearningStoreError.notSignedIn }
        activateAccount(session: session)
        guard let key = activeUserKey, let queue else { throw LearningStoreError.queueUnavailable }
        guard let deletionToken = auth.session?.accessToken, !deletionToken.isEmpty else {
            throw LearningStoreError.notSignedIn
        }
        let deletion = AccountDeletionRequest()
        var request = URLRequest(url: requests.baseURL.appendingPathComponent("api/account/delete"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(deletion)
        switch queue.beginDeletion() {
        case .unavailable:
            throw queue.isDeletionFrozen ? LearningStoreError.deletionOutcomeUnknown : LearningStoreError.queueUnavailable
        case .pending: throw LearningStoreError.pendingAnswers
        case .inProgress: throw LearningStoreError.deletionInProgress
        case .acquired: break
        }
        accountGeneration = UUID()
        let generation = accountGeneration
        refreshReviewReminder()
        var leaseEnded = false
        defer {
            if !leaseEnded { _ = queue.endDeletion(unfreeze: false) }
            if generation == accountGeneration { refreshReviewReminder() }
        }
        let response: AccountDeleteResponse
        do {
            response = try await api.request(request, fixedBearerToken: deletionToken)
        } catch APIClientError.unauthorized {
            leaseEnded = true
            guard queue.endDeletion(unfreeze: true) else { throw LearningStoreError.deletionUnfreezeFailed }
            throw LearningStoreError.accountDeleteNotConfirmed
        } catch APIClientError.forbidden {
            leaseEnded = true
            guard queue.endDeletion(unfreeze: true) else { throw LearningStoreError.deletionUnfreezeFailed }
            throw LearningStoreError.accountDeleteNotConfirmed
        } catch {
            throw LearningStoreError.deletionOutcomeUnknown
        }
        guard response.deleted else {
            leaseEnded = true
            guard queue.endDeletion(unfreeze: true) else { throw LearningStoreError.deletionUnfreezeFailed }
            throw LearningStoreError.accountDeleteNotConfirmed
        }
        guard queue.clearEmptyQueueDuringDeletion(), files.removeUserFiles(for: key) else { throw LearningStoreError.queueCleanupFailed }
        leaseEnded = true
        guard queue.endDeletion(unfreeze: true) else { throw LearningStoreError.queueCleanupFailed }
        guard generation == accountGeneration, activeUserKey == key, auth.phase == .signedIn else {
            throw LearningStoreError.accountChanged
        }
        clearUserScopedData()
    }

    private func loadTextbook() {
        if builtinTextbook == nil {
            do {
                builtinTextbook = try TextbookRepository.loadBundled().course
                textbookError = nil
            } catch { textbookError = "无法读取内置课程。" }
        }
        if textbook == nil { textbook = builtinTextbook }
    }

    private func loadCachedStudyState() {
        guard studyState == nil, let url = files.userURL(.studyState, key: activeUserKey),
              let data = try? Data(contentsOf: url),
              let cached = try? JSONDecoder().decode(StudyState.self, from: data) else { return }
        studyState = cached
        isShowingCachedStudyState = true
    }

    private func isCurrent(_ context: APIRequestContext) -> Bool {
        let current = auth.generationSnapshot()
        return auth.phase == .signedIn && current.account == context.generation && current.login == context.loginGeneration
    }

    private func isOffline(_ error: Error) -> Bool {
        if let apiError = error as? APIClientError { return apiError == .offline }
        return (error as? URLError) != nil
    }

    private static func accountKey(_ userID: String?) -> String? {
        guard let userID, !userID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        // A separate namespace ensures legacy email-derived files are never opened.
        let digest = SHA256.hash(data: Data(userID.utf8)).map { String(format: "%02x", $0) }.joined()
        return "user-v1-\(digest)"
    }
}

private enum MistakeSyncError: Error, Equatable {
    case legacyItemRequiresReview
}

enum LearningStoreError: LocalizedError {
    case invalidURL
    case notSignedIn
    case accountDeleteNotConfirmed
    case accountDeletionUnavailable
    case queueUnavailable, pendingAnswers, deletionInProgress, accountChanged, queueCleanupFailed
    case deletionOutcomeUnknown, deletionOutcomeUnknownFreezeFailed, deletionUnfreezeFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "学习服务地址无效。"
        case .notSignedIn: return "请先登录后再删除账号。"
        case .accountDeleteNotConfirmed: return "服务端未确认账号删除。"
        case .accountDeletionUnavailable: return "账号删除暂不可用，账号及数据未更改。"
        case .queueUnavailable: return "待同步队列无法读取，原文件已保留，暂不能删除账号。"
        case .pendingAnswers: return "还有答案尚未同步，请先同步后再删除账号。"
        case .deletionInProgress: return "账号删除正在进行中。"
        case .accountChanged: return "账号已在删除期间切换，请检查原账号的删除状态。"
        case .queueCleanupFailed: return "云端账号已删除，但本机队列或学习进度缓存未能安全清理，请保留数据并联系支持。"
        case .deletionUnfreezeFailed: return "服务端未确认删除，但本机队列无法解除冻结，请联系支持。"
        case .deletionOutcomeUnknown: return "无法确认账号删除结果。原账号本机队列已冻结，请核实云端状态；应用不会自动重试删除。"
        case .deletionOutcomeUnknownFreezeFailed: return "无法确认账号删除结果，且未能持久冻结本机队列。请勿重试删除并立即核实云端状态。"
        }
    }
}
