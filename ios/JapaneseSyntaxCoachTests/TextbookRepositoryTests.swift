import CryptoKit
import XCTest
@testable import JapaneseSyntaxCoach

final class TextbookRepositoryTests: XCTestCase {
    func testBundledPackageSchemaCountsHashAndQuestionOrder() throws {
        let package = try TextbookRepository.loadBundled()

        XCTAssertEqual(package.schemaVersion, 1)
        XCTAssertEqual(package.course.id, "builtin-japanese-syntax")
        XCTAssertEqual(package.course.lessons.count, 24)
        XCTAssertEqual(package.course.questions.count, 120)
        XCTAssertEqual(package.contentHash, "a17bc4ad49de8cd2e6fd130523a1660007c276e7e9e2e4a43df531541d218672")
        XCTAssertEqual(package.course.questions.first?.id, "S101-01-P")
        XCTAssertEqual(package.course.questions.last?.id, "S124-C")
    }

    func testEveryPracticeSentenceHasAnIntactBundledRecording() throws {
        let course = try TextbookRepository.loadBundled().course
        let directory = try XCTUnwrap(Bundle.main.resourceURL).appendingPathComponent("JapaneseAudio")
        let data = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
        let files = try XCTUnwrap(JSONDecoder().decode([String: [String: String]].self, from: data)["sentences"])
        let examples = course.lessons.flatMap { $0.grammar.map(\.example) }
        XCTAssertEqual(examples.count, 48)
        XCTAssertEqual(Set(examples), Set(files.keys))
        XCTAssertEqual(Set(files.values).count, examples.count)
        let allClips = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".mp3") }
        XCTAssertEqual(Set(allClips), Set(files.values))
        for file in allClips {
            let bytes = try Data(contentsOf: directory.appendingPathComponent(file))
            let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(file, hash + ".mp3")
        }
        let credits = try String(contentsOf: directory.appendingPathComponent("Voice-Credits.txt"), encoding: .utf8)
        XCTAssertTrue(credits.contains("Creative Commons Attribution 3.0"))
    }

    func testRetiredVolumesAreAbsentFromTheAppBundle() {
        XCTAssertNil(Bundle.main.url(forResource: "catalog", withExtension: "json"))
        for id in ["shin-standard-japanese-beginner-lower", "shin-standard-japanese-intermediate-upper", "shin-standard-japanese-intermediate-lower"] {
            XCTAssertNil(Bundle.main.url(forResource: id, withExtension: "json"), id)
        }
    }

    func testUnsupportedSchemaVersionHasReadableError() throws {
        let data = Data(#"{"schemaVersion":2,"contentHash":"hash","textbook":{}}"#.utf8)

        XCTAssertThrowsError(try JSONDecoder().decode(PracticeCoursePackage.self, from: data)) { error in
            XCTAssertEqual(error as? TextbookLoadError, .unsupportedSchemaVersion(2))
            XCTAssertNotNil(error.localizedDescription)
        }
    }

    func testMissingTextbookIDHasReadableError() throws {
        let data = Data(#"{"schemaVersion":1,"contentHash":"0000000000000000000000000000000000000000000000000000000000000000","textbook":{"title":"Test","lessons":[],"questions":[]}}"#.utf8)

        XCTAssertThrowsError(try JSONDecoder().decode(PracticeCoursePackage.self, from: data)) { error in
            XCTAssertEqual(error as? TextbookLoadError, .missingID(entity: "course"))
            XCTAssertNotNil(error.localizedDescription)
        }
    }

    func testInvalidContentHashIsRejected() throws {
        let data = Data(#"{"schemaVersion":1,"contentHash":"NOT-A-HASH","textbook":{}}"#.utf8)

        XCTAssertThrowsError(try JSONDecoder().decode(PracticeCoursePackage.self, from: data)) { error in
            XCTAssertEqual(error as? TextbookLoadError, .invalidContentHash)
        }
    }

    func testMismatchedContentHashIsRejected() throws {
        var object = try bundledPackageObject()
        object["contentHash"] = String(repeating: "0", count: 64)
        let data = try JSONSerialization.data(withJSONObject: object)

        XCTAssertThrowsError(try JSONDecoder().decode(PracticeCoursePackage.self, from: data)) { error in
            XCTAssertEqual(error as? TextbookLoadError, .contentHashMismatch)
        }
    }

    func testEmptyTextbookIDHasReadableError() throws {
        var object = try bundledPackageObject()
        var textbook = try XCTUnwrap(object["textbook"] as? [String: Any])
        textbook["id"] = ""
        object["textbook"] = textbook

        XCTAssertThrowsError(try JSONDecoder().decode(PracticeCoursePackage.self, from: try JSONSerialization.data(withJSONObject: object))) { error in
            XCTAssertEqual(error as? TextbookLoadError, .missingID(entity: "course"))
        }
    }

    func testEmptyQuestionIDHasReadableError() throws {
        var object = try bundledPackageObject()
        var textbook = try XCTUnwrap(object["textbook"] as? [String: Any])
        var questions = try XCTUnwrap(textbook["questions"] as? [[String: Any]])
        questions[0]["id"] = ""
        textbook["questions"] = questions
        object["textbook"] = textbook

        XCTAssertThrowsError(try JSONDecoder().decode(PracticeCoursePackage.self, from: try JSONSerialization.data(withJSONObject: object))) { error in
            XCTAssertEqual(error as? TextbookLoadError, .missingID(entity: "question"))
        }
    }

    private func bundledPackageObject() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "builtin-japanese-syntax", withExtension: "json"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }
}
