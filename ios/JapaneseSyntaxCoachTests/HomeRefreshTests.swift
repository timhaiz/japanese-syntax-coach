import CryptoKit
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import JapaneseSyntaxCoach

/// Home refresh must not let an empty pending queue rewrite a failed study-state read as synced.
///
/// Both home entries call `HomeView.refresh(_:)`, so this exercises the production call sequence
/// against a real `LearningStore`. Network is intercepted only to put the store into the states
/// the bug depends on.
@MainActor
final class HomeRefreshTests: XCTestCase {
    override func setUp() {
        super.setUp()
        HomeRefreshURLProtocol.reset()
    }

    override func tearDown() {
        HomeRefreshURLProtocol.reset()
        super.tearDown()
    }

    func testFailedStudyStateReadKeepsErrorWhenNothingIsPending() async throws {
        let store = try makeSignedInStore(email: "home-refresh-empty@example.com")
        try await primeConfirmedStudyState(store)

        HomeRefreshURLProtocol.handler = { request in
            XCTAssertTrue(request.url?.path.contains("api/study-state") == true)
            return (self.httpResponse(for: request, statusCode: 500), Data("{}".utf8))
        }

        await HomeView.refresh(store)

        XCTAssertEqual(store.pendingCount, 0)
        XCTAssertFalse(store.isShowingCachedStudyState)
        guard case .error = store.syncState else {
            XCTFail("empty pending queue rewrote the failed read as \(store.syncState)")
            return
        }
    }

    func testFailedStudyStateReadStillRetriesQueuedAnswers() async throws {
        let store = try makeSignedInStore(email: "home-refresh-queued@example.com")
        try await primeConfirmedStudyState(store)
        try await seedPendingAnswer(store)

        var requestedPaths: [String] = []
        var writeConfirmed = false
        HomeRefreshURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            requestedPaths.append(path)
            if path.contains("api/record-answer") {
                writeConfirmed = true
                return (self.httpResponse(for: request, statusCode: 200), Data(#"{"duplicate":true}"#.utf8))
            }
            // retryPending reloads study state after a confirmed write.
            let statusCode = writeConfirmed ? 200 : 500
            let body = writeConfirmed ? Self.studyStateData : Data("{}".utf8)
            return (self.httpResponse(for: request, statusCode: statusCode), body)
        }

        await HomeView.refresh(store)

        XCTAssertEqual(store.pendingCount, 0)
        XCTAssertTrue(requestedPaths.contains { $0.contains("api/record-answer") })
        XCTAssertEqual(store.syncState, .synced)
    }

    private func makeSignedInStore(email: String, userID: String = UUID().uuidString, supportDirectory: URL? = nil) throws -> LearningStore {
        let session = AuthSession(accessToken: "access", refreshToken: "refresh", email: email, userID: userID)
        let auth = AuthSessionStore(service: HomeRefreshAuthService(currentSession: session))
        XCTAssertEqual(auth.phase, .signedIn)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HomeRefreshURLProtocol.self]
        let apiSession = URLSession(configuration: configuration)
        addTeardownBlock { apiSession.invalidateAndCancel() }
        let store = LearningStore(auth: auth, supportDirectory: supportDirectory, apiSession: apiSession)
        addTeardownBlock { @MainActor in store.clearUserScopedData() }
        return store
    }

    private func primeConfirmedStudyState(_ store: LearningStore) async throws {
        HomeRefreshURLProtocol.handler = { request in
            (self.httpResponse(for: request, statusCode: 200), Self.studyStateData)
        }
        await store.loadStudyState()
        XCTAssertNotNil(store.studyState)
        XCTAssertFalse(store.isShowingCachedStudyState)
        XCTAssertEqual(store.syncState, .synced)
    }

    private func seedPendingAnswer(_ store: LearningStore) async throws {
        HomeRefreshURLProtocol.handler = { request in
            XCTAssertTrue(request.url?.path.contains("api/record-answer") == true)
            return (self.httpResponse(for: request, statusCode: 500), Data("{}".utf8))
        }
        let question = try JSONDecoder().decode(
            TextbookQuestion.self,
            from: Data(#"{"id":"q1","lessonId":1,"type":"选择","prompt":"p","answer":"a","hint":"h"}"#.utf8)
        )
        let evaluation = LocalEvaluation(
            verdict: "correct",
            isCorrect: true,
            expectedAnswer: "a",
            feedback: "ok",
            errorTags: [],
            knowledgeTags: []
        )
        await store.submit(AnswerSubmission(question: question, answer: "a", evaluation: evaluation, mode: "lesson"))
        XCTAssertEqual(store.pendingCount, 1)
        guard case .error = store.syncState else {
            XCTFail("queued answer should remain pending after a failed sync, got \(store.syncState)")
            return
        }
    }

    private func httpResponse(for request: URLRequest, statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
    }

    private static let studyStateData = Data(#"""
    {"textbookId":"builtin-japanese-syntax","textbookScopeAvailable":true,"dueQuestionIds":[],"lessons":[],"knowledgePoints":[],"metrics":{"totalAttempts":0,"incorrectAttempts":0,"errorRate":0,"forgettingRate":0,"correctStreak":0,"topErrorTags":[]}}
    """#.utf8)

    private static let richStudyStateData = Data(#"""
    {
      "textbookId": "builtin-japanese-syntax",
      "textbookScopeAvailable": true,
      "dueQuestionIds": ["S101-01-P", "S101-02-P"],
      "lessons": [
        {"lesson_id": 101, "answered_count": 5, "correct_count": 4, "completed_at": "2026-11-06T09:00:00Z"},
        {"lesson_id": 102, "answered_count": 2, "correct_count": 1, "completed_at": null}
      ],
      "knowledgePoints": [],
      "mistakeStateAvailable": true,
      "mistakeStates": [
        {"questionId": "S101-01-T", "isMistake": true, "version": 1},
        {"questionId": "S101-C", "isMistake": true, "version": 1}
      ],
      "metrics": {
        "totalAttempts": 42,
        "incorrectAttempts": 4,
        "errorRate": 10,
        "forgettingRate": 5,
        "correctStreak": 8,
        "topErrorTags": [{"tag":"助词","count":3}, {"tag":"语序","count":1}]
      }
    }
    """#.utf8)

    func testRenderCoreScreensAtNativeDisplayResolution() async throws {
        let store = try makeSignedInStore(email: "Haru@example.com")
        HomeRefreshURLProtocol.handler = { request in
            let response = self.httpResponse(for: request, statusCode: 200)
            return (response, Self.richStudyStateData)
        }
        await store.loadStudyState()
        XCTAssertEqual(store.activeMistakeQuestions()?.count, 2)
        let textbook = try XCTUnwrap(store.textbook)
        let firstLesson = try XCTUnwrap(textbook.lessons.first)
        let firstLessonQuestions = LearningStore.orderedQuestions(for: firstLesson.id, in: textbook)
        XCTAssertFalse(firstLessonQuestions.isEmpty)

        let windowScene = try XCTUnwrap(
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first
        )
        let screenBounds = windowScene.screen.bounds
        let screenScale = windowScene.screen.scale
        let pixelWidth = Int((screenBounds.width * screenScale).rounded())
        let pixelHeight = Int((screenBounds.height * screenScale).rounded())

        let window = UIWindow(windowScene: windowScene)
        window.frame = screenBounds
        window.overrideUserInterfaceStyle = .light
        window.makeKeyAndVisible()
        addTeardownBlock {
            window.isHidden = true
            window.rootViewController = nil
        }

        func makeShell<Content: View>(selectedTab: Int, @ViewBuilder tabContent: () -> Content) -> some View {
            TabView(selection: .constant(selectedTab)) {
                tabContent()
                    .tabItem { Label("首页", systemImage: "house") }
                    .tag(0)
                NavigationStack { PracticeEntryView(store: store) }
                    .tabItem { Label("练习", systemImage: "checklist") }
                    .tag(1)
                NavigationStack { MistakesView(store: store) }
                    .tabItem { Label("错题本", systemImage: "exclamationmark.bubble") }
                    .tag(2)
                NavigationStack { Text("我的") }
                    .tabItem { Label("我的", systemImage: "person.circle") }
                    .tag(3)
            }
            .tint(HomeVisualStyle.accent)
            .toolbarBackground(HomeVisualStyle.card, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
            .preferredColorScheme(.light)
        }

        let screens: [(name: String, view: AnyView)] = [
            (
                "01-home",
                AnyView(makeShell(selectedTab: 0) {
                    NavigationStack { HomeView(store: store) }
                })
            ),
            (
                "02-grammar-detail",
                AnyView(
                    TabView(selection: .constant(1)) {
                        NavigationStack { HomeView(store: store) }
                            .tabItem { Label("首页", systemImage: "house") }
                            .tag(0)
                        NavigationStack {
                            LessonGrammarDetailView(store: store, lesson: firstLesson, textbook: textbook)
                        }
                        .tabItem { Label("练习", systemImage: "checklist") }
                        .tag(1)
                        NavigationStack { MistakesView(store: store) }
                            .tabItem { Label("错题本", systemImage: "exclamationmark.bubble") }
                            .tag(2)
                        NavigationStack { Text("我的") }
                            .tabItem { Label("我的", systemImage: "person.circle") }
                            .tag(3)
                    }
                    .tint(HomeVisualStyle.accent)
                    .toolbarBackground(HomeVisualStyle.card, for: .tabBar)
                    .toolbarBackground(.visible, for: .tabBar)
                    .preferredColorScheme(.light)
                )
            ),
            (
                "03-scene-practice",
                AnyView(makeShell(selectedTab: 1) {
                    NavigationStack { HomeView(store: store) }
                })
            ),
            (
                "04-question-view",
                AnyView(
                    NavigationStack {
                        LessonView(store: store, lesson: firstLesson, questions: firstLessonQuestions)
                    }
                    .tint(HomeVisualStyle.accent)
                    .preferredColorScheme(.light)
                )
            ),
            (
                "06-dictation",
                AnyView(NavigationStack {
                    DictationView(store: store, prompts: DictationPrompt.make(for: firstLesson, textbookID: textbook.id))
                }.tint(HomeVisualStyle.accent).preferredColorScheme(.light))
            ),
            (
                "05-mistakes",
                AnyView(makeShell(selectedTab: 2) {
                    NavigationStack { HomeView(store: store) }
                })
            )
        ]

        let exportRoot = ProcessInfo.processInfo.environment["JSC_SCREENSHOT_EXPORT_DIR"]
            ?? (try? String(contentsOfFile: "/tmp/jsc-screenshot-export-dir.txt", encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)

        for item in screens {
            let host = UIHostingController(rootView: item.view)
            host.overrideUserInterfaceStyle = .light
            window.rootViewController = host
            window.layoutIfNeeded()
            try await Task.sleep(nanoseconds: 350_000_000)
            window.layoutIfNeeded()

            let format = UIGraphicsImageRendererFormat()
            format.scale = screenScale
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
            let image = renderer.image { _ in
                _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let cgImage = try XCTUnwrap(image.cgImage)
            XCTAssertEqual(cgImage.width, pixelWidth)
            XCTAssertEqual(cgImage.height, pixelHeight)

            let pngData = try XCTUnwrap(image.pngData())
            XCTAssertGreaterThan(pngData.count, 10_000)

            let attachment = XCTAttachment(data: pngData, uniformTypeIdentifier: "public.png")
            attachment.name = "\(item.name)-\(pixelWidth)x\(pixelHeight).png"
            attachment.lifetime = .keepAlways
            add(attachment)
            if let exportRoot, !exportRoot.isEmpty {
                let dirURL = URL(fileURLWithPath: exportRoot, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                let filename = "\(item.name)-\(pixelWidth)x\(pixelHeight).png"
                try pngData.write(to: dirURL.appendingPathComponent(filename), options: .atomic)
            }
        }
    }


}

@MainActor
private final class HomeRefreshAuthService: @preconcurrency AuthService {
    var currentSession: AuthSession?

    init(currentSession: AuthSession?) { self.currentSession = currentSession }

    func authStateChanges() -> AsyncStream<AuthStateEvent> { AsyncStream { $0.finish() } }
    func signIn(email: String, password: String) async throws -> AuthSession { try XCTUnwrap(currentSession) }
    func signUp(email: String, password: String, redirectTo: URL) async throws -> AuthSignupResult { .confirmationRequired }
    func verifySignupCode(email: String, code: String, redirectTo: URL) async throws -> AuthSession { try XCTUnwrap(currentSession) }
    func requestPasswordReset(email: String, redirectTo: URL) async throws {}
    func exchangeCallback(url: URL) async throws -> AuthSession { try XCTUnwrap(currentSession) }
    func signInWithApple(idToken: String, nonce: String?) async throws -> AuthSession { try XCTUnwrap(currentSession) }
    func refreshSession() async throws -> AuthSession { try XCTUnwrap(currentSession) }
    func signOut() async throws { currentSession = nil }
}

private final class HomeRefreshURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (HTTPURLResponse, Data))?

    static func reset() { handler = nil }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let client, let handler = Self.handler else { return }
        let (response, data) = handler(request)
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: data)
        client.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
