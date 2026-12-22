@testable import DietCore
import XCTest

final class BatchTests: XCTestCase {
    private let folder = URL(filePath: "/tmp/Diet")

    func testCountsOneFileAfterAnother() {
        var batch = Batch()
        batch.add(3)
        XCTAssertEqual(batch.progress(of: folder.appending(path: "a.png")), "1 of 3")
        batch.record(.saved(folder.appending(path: "a.png"), before: 1000, after: 300), for: folder.appending(path: "a.png"))
        XCTAssertEqual(batch.progress(of: folder.appending(path: "b.png")), "2 of 3")
        XCTAssertEqual(batch.share, 1.0 / 3, accuracy: 0.001)
        // More files dropped meanwhile join the same count.
        batch.add(2)
        XCTAssertEqual(batch.progress(of: folder.appending(path: "b.png")), "2 of 5")
    }

    func testNamesASingleFile() throws {
        var batch = Batch()
        batch.add(1)
        XCTAssertEqual(batch.progress(of: folder.appending(path: "logo.png")), "logo.png")
        batch.record(.saved(folder.appending(path: "logo.png"), before: 1_000_000, after: 280_000), for: folder.appending(path: "logo.png"))
        let summary = try XCTUnwrap(batch.summary)
        XCTAssertEqual(summary.what, "logo.png")
        XCTAssertEqual(summary.percent, "−72%")
        XCTAssertEqual(summary.before, Batch.size(1_000_000))
        XCTAssertEqual(summary.after, "280 KB")
        XCTAssertEqual(summary.lighter, "720 KB lighter")
        XCTAssertEqual(summary.caption, "logo.png · 720 KB lighter")
        XCTAssertEqual(summary.spoken, "logo.png: 72 percent lighter, from \(Batch.size(1_000_000)) to 280 KB.")
        XCTAssertNil(batch.nothingSaved)
    }

    func testSumsUpAndCountsTheSkipped() throws {
        var batch = Batch()
        batch.add(4)
        batch.record(.saved(folder.appending(path: "a.png"), before: 600_000, after: 200_000), for: folder.appending(path: "a.png"))
        batch.record(.alreadySmall, for: folder.appending(path: "b.png"))
        batch.record(.saved(folder.appending(path: "c.png"), before: 400_000, after: 200_000), for: folder.appending(path: "c.png"))
        batch.record(.failed(.notPNG), for: folder.appending(path: "photo.jpg"))
        XCTAssertEqual(batch.saved.map(\.lastPathComponent), ["a.png", "c.png"])
        let summary = try XCTUnwrap(batch.summary)
        XCTAssertEqual(summary.caption, "2 images · 600 KB lighter · 2 skipped")
        XCTAssertEqual(summary.percent, "−60%")
        XCTAssertEqual(summary.before, Batch.size(1_000_000))
        XCTAssertEqual(summary.after, "400 KB")
    }

    func testSaysWhyNothingWasSaved() {
        var one = Batch()
        one.add(1)
        one.record(.failed(.notPNG), for: folder.appending(path: "photo.jpg"))
        XCTAssertNil(one.summary)
        XCTAssertEqual(one.nothingSaved, Notice(file: "photo.jpg", detail: "Only PNG images are supported."))

        var many = Batch()
        many.add(2)
        many.record(.alreadySmall, for: folder.appending(path: "a.png"))
        many.record(.failed(.damaged), for: folder.appending(path: "b.png"))
        XCTAssertEqual(many.nothingSaved, Notice("All 2 files were skipped", detail: "Not PNG, or already small."))
    }

    /// No space before the percent sign in any region; sizes as Finder writes them. The decimal mark follows the region, so
    /// sizes with a fraction are checked by their parts.
    func testWritesPercentAndSize() {
        XCTAssertEqual(Batch.saving(before: 100, after: 28), "−72%")
        XCTAssertEqual(Batch.saving(before: 18_000, after: 7_000), "−61%")
        XCTAssertEqual(Batch.saving(before: 0, after: 0), "")
        XCTAssertEqual(Batch.size(512), "512 bytes")
        XCTAssertEqual(Batch.size(7_000), "7 KB")
        XCTAssertEqual(Batch.size(11_400), "11 KB")
        XCTAssertEqual(Batch.size(820_000), "820 KB")
        XCTAssertEqual(Batch.size(999_600), "1 MB")
        XCTAssertTrue(Batch.size(1_400_000).hasPrefix("1") && Batch.size(1_400_000).hasSuffix("4 MB"))
        XCTAssertEqual(Batch.size(-5), "0 bytes")
    }

    func testJudgesDraggedFilesByTheirNamesOnly() {
        // None of these exist: nothing is read from them.
        let png = folder.appending(path: "a.png"), loud = folder.appending(path: "B.PNG"), photo = folder.appending(path: "map.jpg")
        XCTAssertEqual(DropCheck([png, loud]), .all(2))
        XCTAssertEqual(DropCheck([png, photo, folder.appending(path: "notes")]), .some(1, of: 3))
        XCTAssertEqual(DropCheck([photo]), .none(kind: "JPG"))
        XCTAssertEqual(DropCheck([folder.appending(path: "notes")]), .none(kind: nil))
        XCTAssertEqual(DropCheck([folder.appending(path: "x.averylongending")]), .none(kind: nil))
        XCTAssertEqual(DropCheck([]), .none(kind: nil))
        XCTAssertTrue(DropCheck([png]).accepts)
        XCTAssertTrue(DropCheck([png, photo]).accepts)
        XCTAssertFalse(DropCheck([photo]).accepts)
        XCTAssertEqual(DropCheck([photo]).notice, Notice("JPG? Not on this diet", detail: "Diet takes PNG images only."))
        XCTAssertEqual(DropCheck([png]).notice.detail, "This PNG is ready for its diet.")
        XCTAssertEqual(DropCheck([png, photo]).notice.title, "1 of 2 will do")
        // An invisible mark in the ending does not reach the window.
        if case .none(let kind) = DropCheck([folder.appending(path: "a.j\u{202E}pg")]) {
            XCTAssertFalse(kind?.unicodeScalars.contains("\u{202E}") ?? false)
        } else {
            XCTFail("Not a PNG")
        }
    }

    func testShowsNamesWithoutInvisibleMarks() {
        // A right-to-left override would show "evil\u{202E}gnp.exe" as "evilexe.png".
        let file = folder.appending(path: "evil\u{202E}gnp.exe")
        var batch = Batch()
        batch.add(1)
        XCTAssertEqual(batch.progress(of: file), "evilgnp.exe")
        batch.record(.failed(.notPNG), for: file)
        XCTAssertEqual(batch.nothingSaved, Notice(file: "evilgnp.exe", detail: "Only PNG images are supported."))
        XCTAssertEqual(Output.displayName(of: folder.appending(path: "\u{200F}.hidden.png")), "hidden.png")
    }

    /// The name has a line of its own, so a long one never shortens what is said about it.
    func testKeepsTheNameApartFromTheMessage() {
        let name = "Screenshot 2026-12-22 at 14.07.31 with a very long name from a design tool.png"
        var small = Batch()
        small.add(1)
        small.record(.alreadySmall, for: folder.appending(path: name))
        XCTAssertEqual(small.nothingSaved, Notice(file: name, title: "is already small", detail: "Nothing to slim down."))
        XCTAssertEqual(small.nothingSaved?.spoken, "\(name) is already small. Nothing to slim down.")

        var broken = Batch()
        broken.add(1)
        broken.record(.failed(.damaged), for: folder.appending(path: name))
        XCTAssertEqual(broken.nothingSaved?.file, name)
        XCTAssertEqual(broken.nothingSaved?.title, "")
        XCTAssertEqual(broken.nothingSaved?.spoken, "\(name). This PNG could not be read.")

        let summary = Batch.Summary(what: name, before: "2 MB", after: "1 MB", percent: "−50%", lighter: "1 MB lighter", skipped: 2)
        XCTAssertEqual(summary.rest, " · 1 MB lighter · 2 skipped")
        XCTAssertEqual(summary.caption, name + summary.rest)
        XCTAssertEqual(Notice("Too many at once", detail: "x").spoken, "Too many at once. x")
    }

    func testIsQuietWhenNothingHappened() {
        let batch = Batch()
        XCTAssertNil(batch.summary)
        XCTAssertNil(batch.nothingSaved)
    }
}
