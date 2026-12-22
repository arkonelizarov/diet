@testable import DietCore
import XCTest

final class BatchTests: XCTestCase {
    private let folder = URL(filePath: "/tmp/Diet")

    func testCountsOneFileAfterAnother() {
        var batch = Batch()
        batch.add(3)
        XCTAssertEqual(batch.progress(of: folder.appending(path: "a.png")), "Compressing 1 of 3…")
        batch.record(.saved(folder.appending(path: "a.png"), before: 1000, after: 300), for: folder.appending(path: "a.png"))
        XCTAssertEqual(batch.progress(of: folder.appending(path: "b.png")), "Compressing 2 of 3…")
        // More files dropped meanwhile join the same count.
        batch.add(2)
        XCTAssertEqual(batch.progress(of: folder.appending(path: "b.png")), "Compressing 2 of 5…")
    }

    func testNamesASingleFile() {
        var batch = Batch()
        batch.add(1)
        XCTAssertEqual(batch.progress(of: folder.appending(path: "logo.png")), "Compressing logo.png…")
        batch.record(.saved(folder.appending(path: "logo.png"), before: 1_000_000, after: 280_000), for: folder.appending(path: "logo.png"))
        XCTAssertEqual(batch.summary, "logo.png \(Batch.saving(before: 100, after: 28)), \(Batch.size(720_000)) less")
        XCTAssertNil(batch.nothingSaved)
    }

    func testSumsUpAndCountsTheSkipped() {
        var batch = Batch()
        batch.add(4)
        batch.record(.saved(folder.appending(path: "a.png"), before: 600_000, after: 200_000), for: folder.appending(path: "a.png"))
        batch.record(.alreadySmall, for: folder.appending(path: "b.png"))
        batch.record(.saved(folder.appending(path: "c.png"), before: 400_000, after: 200_000), for: folder.appending(path: "c.png"))
        batch.record(.failed(.notPNG), for: folder.appending(path: "photo.jpg"))
        XCTAssertEqual(batch.saved.map(\.lastPathComponent), ["a.png", "c.png"])
        XCTAssertEqual(batch.summary, "2 images \(Batch.saving(before: 10, after: 4)), \(Batch.size(600_000)) less\n2 skipped")
    }

    func testSaysWhyNothingWasSaved() {
        var one = Batch()
        one.add(1)
        one.record(.failed(.notPNG), for: folder.appending(path: "photo.jpg"))
        XCTAssertNil(one.summary)
        XCTAssertEqual(one.nothingSaved, "photo.jpg: Only PNG images are supported.")

        var many = Batch()
        many.add(2)
        many.record(.alreadySmall, for: folder.appending(path: "a.png"))
        many.record(.failed(.damaged), for: folder.appending(path: "b.png"))
        XCTAssertEqual(many.nothingSaved, "All 2 files were skipped: not PNG or already small.")
    }

    /// Percent and sizes follow the format of the Mac, so they are checked by their numbers only.
    func testWritesPercentAndSize() {
        XCTAssertTrue(Batch.saving(before: 100, after: 28).hasPrefix("−72"))
        XCTAssertEqual(Batch.saving(before: 0, after: 0), "")
        XCTAssertTrue(Batch.size(720_000).hasPrefix("720"))
        XCTAssertEqual(Batch.size(-5), Batch.size(0))
    }

    func testShowsNamesWithoutInvisibleMarks() {
        // A right-to-left override would show "evil\u{202E}gnp.exe" as "evilexe.png".
        let file = folder.appending(path: "evil\u{202E}gnp.exe")
        var batch = Batch()
        batch.add(1)
        XCTAssertEqual(batch.progress(of: file), "Compressing evilgnp.exe…")
        batch.record(.failed(.notPNG), for: file)
        XCTAssertEqual(batch.nothingSaved, "evilgnp.exe: Only PNG images are supported.")
        XCTAssertEqual(Output.displayName(of: folder.appending(path: "\u{200F}.hidden.png")), "hidden.png")
    }

    func testIsQuietWhenNothingHappened() {
        let batch = Batch()
        XCTAssertNil(batch.summary)
        XCTAssertNil(batch.nothingSaved)
    }
}
