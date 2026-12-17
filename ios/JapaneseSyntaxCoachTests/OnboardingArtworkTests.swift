import XCTest
@testable import JapaneseSyntaxCoach

final class OnboardingArtworkTests: XCTestCase {
    func testIntroCoversTheFourPracticeSteps() {
        XCTAssertEqual(PracticeIntroduction.allCases, [.structure, .listen, .practice, .feedback])
    }

    @MainActor
    func testFirstLaunchExampleHasOfflineAudio() throws {
        let course = try TextbookRepository.loadBundled().course
        let example = try XCTUnwrap(course.lessons.first?.grammar.first?.example)
        XCTAssertEqual(example, "私は朝の放送の係です。")
        XCTAssertNotNil(JapaneseSpeechPlayer.bundledAudioURL(for: example, textbookID: course.id))
    }

    func testRetiredDemonstrationsAreAbsent() {
        for name in ["02-structure", "03-listen", "04-output", "05-feedback"] {
            XCTAssertNil(Bundle.main.url(forResource: name, withExtension: "png"))
        }
    }
}
