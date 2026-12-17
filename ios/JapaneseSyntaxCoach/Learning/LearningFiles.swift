import CryptoKit
import Foundation

struct LearningFiles {
    enum UserFile: String, CaseIterable {
        case studyState = "scene-study-state"
        case retiredStudyState = "study-state"
        case customTextbooks = "custom-textbooks"
        case selectedTextbook = "selected-textbook"
        case localProgress = "local-progress"
        case dailyPractice = "daily-practice"
    }

    let fileManager: FileManager
    let supportDirectoryOverride: URL?

    func load<T: Decodable>(_ type: T.Type, from url: URL?) -> T? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func persist<T: Encodable>(_ value: T, to url: URL?) {
        guard let url, let data = try? JSONEncoder().encode(value) else { return }
        do {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            // Cloud and bundled content remain usable if local cache storage is unavailable.
        }
    }

    private var supportDirectory: URL {
        supportDirectoryOverride ?? (try? fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fileManager.temporaryDirectory
    }

    /// Older versions copied these bundled volumes into shared application support.
    func removeRetiredContentPackages() {
        try? fileManager.removeItem(at: directory.appendingPathComponent("textbook-cache.json"))
        let directory = supportDirectory.appendingPathComponent("Textbooks", isDirectory: true)
        for volume in ["shin-standard-japanese-beginner-lower", "shin-standard-japanese-intermediate-upper", "shin-standard-japanese-intermediate-lower"] {
            let url = directory.appendingPathComponent(volume).appendingPathExtension("json")
            if fileManager.fileExists(atPath: url.path) { try? fileManager.removeItem(at: url) }
        }
        try? fileManager.removeItem(at: self.directory.appendingPathComponent("scene-releases", isDirectory: true))
    }

    private var directory: URL {
        supportDirectory.appendingPathComponent("JapaneseSyntaxCoach", isDirectory: true)
            .appendingPathComponent("Learning", isDirectory: true)
    }

    func userURL(_ kind: UserFile, key: String?) -> URL? {
        key.map { directory.appendingPathComponent("\(kind.rawValue)-\($0).json") }
    }

    func legacyQueueExists(email: String?) -> Bool {
        guard let email else { return false }
        let normalized = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        let digest = SHA256.hash(data: Data(normalized.utf8)).map { String(format: "%02x", $0) }.joined()
        do {
            _ = try fileManager.attributesOfItem(atPath: queueURL(for: digest).path)
            return true
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
            return false
        } catch { return true }
    }

    func queueURL(for key: String) -> URL {
        directory.appendingPathComponent("answer-queue-\(key).json")
    }

    func removeUserFiles(for key: String) -> Bool {
        for kind in UserFile.allCases {
            guard let fileURL = userURL(kind, key: key) else { continue }
            do {
                try fileManager.removeItem(at: fileURL)
            } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError {
                continue
            } catch {
                return false
            }
        }
        return true
    }
}
