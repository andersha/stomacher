import XCTest
@testable import Stomacher

/// Autosave må aldri slette eller skrive over brukerens lagrede mønstre.
@MainActor
final class AutosaveTests: XCTestCase {
    private var directory: URL!

    private var externalDirectory: URL!
    private var defaultsSuite: String!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutosaveTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Et sted utenfor appens mappe, som en mappe i Filer. Ikke under tmp, som appen ignorerer.
        externalDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Filer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)
        defaultsSuite = "AutosaveTests-\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: externalDirectory)
        UserDefaults.standard.removePersistentDomain(forName: defaultsSuite)
    }

    private func makeStore() -> PatternStore {
        let store = PatternStore()
        store.saveDirectoryOverride = directory
        store.externalFileDefaults = UserDefaults(suiteName: defaultsSuite)!
        store.stopAutosave()
        return store
    }

    private func writePattern(title: String, filename: String) throws -> (id: UUID, url: URL) {
        let store = makeStore()
        store.updateTitle(title)
        let url = directory.appendingPathComponent(filename)
        try store.save(to: url)
        return (store.document.id, url)
    }

    private func storedID(at url: URL) throws -> UUID {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(PatternDocument.self, from: Data(contentsOf: url)).id
    }

    private func stomFiles() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "stom" }
    }

    /// Feilen fra beta: brukerens mønster lå i den gamle felles autosave.stom.
    /// Nytt mønster + autosave skrev over det.
    func testAutosaveOfNewPatternKeepsOldAutosaveFile() throws {
        let old = try writePattern(title: "Gammel bringeduk", filename: "autosave.stom")

        let store = makeStore()
        try store.load(url: old.url)
        store.newDocument()
        store.updateTitle("Min nye bringeduk") // «Ny bringeduk» er standardtittelen og ville ikke gitt noen endring
        store.runAutosave()

        XCTAssertEqual(try storedID(at: old.url), old.id, "Det gamle mønsteret ble skrevet over")
        XCTAssertNotEqual(store.currentDocumentURL, old.url)
        let newURL = try XCTUnwrap(store.currentDocumentURL)
        XCTAssertEqual(try storedID(at: newURL), store.document.id)
        XCTAssertFalse(store.hasUnsavedChanges)
        XCTAssertEqual(try stomFiles().count, 2)
    }

    func testTwoNewPatternsGetSeparateFiles() throws {
        let store = makeStore()
        store.updateTitle("Mønster")
        store.runAutosave()
        let first = try XCTUnwrap(store.currentDocumentURL)
        let firstID = store.document.id

        store.newDocument()
        store.updateTitle("Mønster")
        store.runAutosave()
        let second = try XCTUnwrap(store.currentDocumentURL)

        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try storedID(at: first), firstID)
        XCTAssertEqual(try storedID(at: second), store.document.id)
    }

    /// Selv om lagringsstedet peker på et annet mønsters fil, skrives den aldri over.
    func testAutosaveNeverOverwritesFileOfAnotherPattern() throws {
        let other = try writePattern(title: "Annet mønster", filename: "Annet mønster.stom")

        let store = makeStore()
        store.markSaved(to: other.url)
        store.updateTitle("Mitt mønster")
        store.runAutosave()

        XCTAssertEqual(try storedID(at: other.url), other.id)
        XCTAssertNotEqual(store.currentDocumentURL, other.url)
        XCTAssertEqual(try stomFiles().count, 2)

        // Det samme gjelder Lagre.
        store.markSaved(to: other.url)
        store.updateTitle("Mitt mønster 2")
        try store.save()
        XCTAssertEqual(try storedID(at: other.url), other.id)
    }

    func testAutosaveWritesBackToItsOwnFile() throws {
        let mine = try writePattern(title: "Mitt", filename: "Mitt.stom")

        let store = makeStore()
        try store.load(url: mine.url)
        store.updateTitle("Mitt endret")
        store.runAutosave()

        XCTAssertEqual(store.currentDocumentURL, mine.url)
        XCTAssertEqual(try stomFiles().count, 1)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let saved = try decoder.decode(PatternDocument.self, from: Data(contentsOf: mine.url))
        XCTAssertEqual(saved.title, "Mitt endret")
    }

    /// Filer som bare ligger i iCloud (.Navn.stom.icloud) skal vises i Åpne.
    func testSavedPatternListIncludesCloudOnlyFiles() throws {
        _ = try writePattern(title: "Lokal", filename: "Lokal.stom")
        try Data().write(to: directory.appendingPathComponent(".I skyen.stom.icloud"))

        let files = makeStore().savedPatternFiles()

        XCTAssertEqual(Set(files.map(\.displayName)), ["Lokal", "I skyen"])
        XCTAssertEqual(files.first { $0.displayName == "I skyen" }?.isDownloaded, false)
    }

    /// Et mønster åpnet fra et annet sted i Filer lagres tilbake dit, og skal
    /// likevel vises under Åpne.
    func testPatternOutsideAppFolderIsListedAfterOpeningAndSaving() throws {
        let fileStore = makeStore()
        fileStore.updateTitle("Delt bringeduk")
        let url = externalDirectory.appendingPathComponent("Delt bringeduk.stom")
        try fileStore.save(to: url)

        let store = makeStore()
        try store.load(url: url)
        store.updateTitle("Delt bringeduk, sydd")
        try store.save()

        XCTAssertEqual(store.currentDocumentURL, url, "Lagre skal skrive tilbake dit filen lå")
        let listed = try XCTUnwrap(makeStore().savedPatternFiles().first { $0.displayName == "Delt bringeduk" })
        XCTAssertEqual(listed.location, externalDirectory.lastPathComponent)

        store.forgetExternalFile(url)
        XCTAssertFalse(makeStore().savedPatternFiles().contains { $0.displayName == "Delt bringeduk" })
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Fjern fra listen skal ikke slette filen")
    }

    /// Filer i appens egen mappe skal ikke dukke opp to ganger.
    func testPatternInAppFolderIsListedOnce() throws {
        let mine = try writePattern(title: "Mitt", filename: "Mitt.stom")
        let store = makeStore()
        try store.load(url: mine.url)

        XCTAssertEqual(store.savedPatternFiles().filter { $0.displayName == "Mitt" }.count, 1)
        XCTAssertNil(store.savedPatternFiles().first?.location)
    }
}
