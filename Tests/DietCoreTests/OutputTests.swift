import XCTest
@testable import DietCore

final class OutputTests: XCTestCase {
    private var place: URL!

    override func setUpWithError() throws {
        place = FileManager.default.temporaryDirectory.appending(path: "DietTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: place.appending(path: "Diet").path)
        try FileManager.default.removeItem(at: place)
    }

    private func names(in folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    /// The folder in the window is the folder the copies go to, written with "~".
    func testShowsTheFolderItWritesTo() {
        let home = URL(filePath: "/Users/someone/")
        XCTAssertEqual(Output.shown(URL(filePath: "/Users/someone/Diet"), home: home), "~/Diet")
        XCTAssertEqual(Output.shown(URL(filePath: "/Users/someone/Pictures/Diet/"), home: home), "~/Pictures/Diet")
        XCTAssertEqual(Output.shown(URL(filePath: "/Users/someoneelse/Diet"), home: home), "/Users/someoneelse/Diet")
        XCTAssertEqual(Output.standard.shownPath, "~/Diet")
    }

    func testMakesNamesSafe() {
        func stem(_ name: String) -> String { Output.safeStem(of: URL(filePath: "/somewhere/\(name)")) }
        XCTAssertEqual(stem("logo.png"), "logo")
        XCTAssertEqual(stem("Logo.PNG"), "Logo")
        XCTAssertEqual(stem("photo.jpeg"), "photo.jpeg", "becomes photo.jpeg.png, so the kind is never hidden")
        XCTAssertEqual(stem("..hidden.png"), "hidden")
        XCTAssertEqual(stem(".png"), "image")
        XCTAssertEqual(stem("a:b.png"), "ab")
        XCTAssertEqual(stem("tab\there\n.png"), "tabhere")
        XCTAssertEqual(stem("gnp\u{202E}exe.png"), "gnpexe", "a right-to-left mark could disguise the name")
        XCTAssertEqual(stem("zero\u{200B}width.png"), "zerowidth")
        XCTAssertEqual(stem("  spaced  .png"), "spaced")
        XCTAssertEqual(stem("логотип.png"), "логотип")
        let long = stem(String(repeating: "я", count: 300) + ".png")
        XCTAssertLessThanOrEqual(long.utf8.count, Output.maxNameBytes)
        XCTAssertTrue(long.allSatisfy { $0 == "я" })
        // Whatever the input, the name stays one name inside the folder.
        var dice = Dice(state: 11)
        for _ in 0..<500 {
            let scalars = (0..<Int.random(in: 0...40, using: &dice)).compactMap { _ in Unicode.Scalar(UInt32.random(in: 0...0x2100, using: &dice)) }
            let result = stem(String(String.UnicodeScalarView(scalars)) + ".png")
            XCTAssertFalse(result.isEmpty)
            XCTAssertFalse(result.contains("/") || result.contains(":") || result.hasPrefix("."), result)
            XCTAssertLessThanOrEqual(Output.name(result, number: Output.maxTries).utf8.count, 255)
        }
    }

    func testMakesThePrivateFolderAndNumbersNames() throws {
        let output = Output(folder: place.appending(path: "Diet"))
        let first = try output.save(Data("one".utf8), as: "logo")
        XCTAssertEqual(first.lastPathComponent, "logo.png")
        let mode = try FileManager.default.attributesOfItem(atPath: output.folder.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700)
        XCTAssertEqual(try output.save(Data("two".utf8), as: "logo").lastPathComponent, "logo 2.png")
        XCTAssertEqual(try output.save(Data("three".utf8), as: "logo").lastPathComponent, "logo 3.png")
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "one", "never replaced")
        XCTAssertEqual(try names(in: output.folder), ["logo 2.png", "logo 3.png", "logo.png"], "no temporary file left")
    }

    func testNeverReplacesAFileOfThePerson() throws {
        let output = Output(folder: place.appending(path: "Diet"))
        try FileManager.default.createDirectory(at: output.folder, withIntermediateDirectories: false)
        try Data("mine".utf8).write(to: output.folder.appending(path: "logo.png"))
        // A folder with the name counts as taken too.
        try FileManager.default.createDirectory(at: output.folder.appending(path: "logo 2.png"), withIntermediateDirectories: false)
        XCTAssertEqual(try output.save(Data("new".utf8), as: "logo").lastPathComponent, "logo 3.png")
        XCTAssertEqual(try String(contentsOf: output.folder.appending(path: "logo.png"), encoding: .utf8), "mine")
    }

    func testWritesNowhereElseThroughALink() throws {
        let elsewhere = place.appending(path: "elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: false)
        let output = Output(folder: place.appending(path: "Diet"))
        try FileManager.default.createSymbolicLink(at: output.folder, withDestinationURL: elsewhere)
        XCTAssertThrowsError(try output.save(Data("x".utf8), as: "logo")) { XCTAssertEqual($0 as? Failure, .cannotSave) }
        XCTAssertEqual(try names(in: elsewhere), [])
        output.removeLeftovers()
    }

    func testRefusesAFileInPlaceOfTheFolder() throws {
        let output = Output(folder: place.appending(path: "Diet"))
        try Data("file".utf8).write(to: output.folder)
        XCTAssertThrowsError(try output.save(Data("x".utf8), as: "logo")) { XCTAssertEqual($0 as? Failure, .cannotSave) }
        XCTAssertEqual(try String(contentsOf: output.folder, encoding: .utf8), "file")
    }

    func testLeavesNothingBehindWhenItCannotWrite() throws {
        let output = Output(folder: place.appending(path: "Diet"))
        try FileManager.default.createDirectory(at: output.folder, withIntermediateDirectories: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: output.folder.path)
        XCTAssertThrowsError(try output.save(Data("x".utf8), as: "logo"))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: output.folder.path)
        XCTAssertEqual(try names(in: output.folder), [])
    }

    func testGivesUpWhenEveryNameIsTaken() throws {
        let output = Output(folder: place.appending(path: "Diet"))
        try FileManager.default.createDirectory(at: output.folder, withIntermediateDirectories: false)
        for number in 1...Output.maxTries { FileManager.default.createFile(atPath: output.folder.appending(path: Output.name("a", number: number)).path, contents: nil) }
        XCTAssertThrowsError(try output.save(Data("x".utf8), as: "a"))
        XCTAssertEqual(try names(in: output.folder).count, Output.maxTries, "the temporary file is gone")
    }

    func testRemovesLeftoversOfACrash() throws {
        let output = Output(folder: place.appending(path: "Diet"))
        try FileManager.default.createDirectory(at: output.folder, withIntermediateDirectories: false)
        try Data().write(to: output.folder.appending(path: Output.temporaryPrefix + "old"))
        try Data().write(to: output.folder.appending(path: "keep.png"))
        // One that another program writes right now.
        try Data().write(to: output.folder.appending(path: Output.temporaryPrefix + "fresh"))
        let old = Date().addingTimeInterval(-3_600)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: output.folder.appending(path: Output.temporaryPrefix + "old").path)
        output.removeLeftovers()
        XCTAssertEqual(try names(in: output.folder).sorted(), [Output.temporaryPrefix + "fresh", "keep.png"])
    }
}

final class JobTests: XCTestCase {
    private var place: URL!

    override func setUpWithError() throws {
        place = FileManager.default.temporaryDirectory.appending(path: "DietTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: place) }

    func testCompressesAFileIntoTheFolderAndLeavesTheOriginal() async throws {
        let file = place.appending(path: "logo.png")
        let png = Make.gradient()
        try png.write(to: file)
        let output = Output(folder: place.appending(path: "Diet"))
        guard case .saved(let saved, let before, let after) = await Job.run(file, output: output) else { return XCTFail() }
        XCTAssertEqual(saved.lastPathComponent, "logo.png")
        XCTAssertEqual(saved.deletingLastPathComponent().path, output.folder.path)
        XCTAssertEqual(before, png.count)
        XCTAssertEqual(after, try Data(contentsOf: saved).count)
        XCTAssertEqual(try Data(contentsOf: file), png)
    }

    func testRefusesWhatIsNoImageFile() async throws {
        var result: Job.Result
        let output = Output(folder: place.appending(path: "Diet"))
        result = await Job.run(place, output: output)
        XCTAssertEqual(result, .failed(.notPNG), "a folder")
        result = await Job.run(place.appending(path: "missing.png"), output: output)
        XCTAssertEqual(result, .failed(.notPNG))
        let text = place.appending(path: "text.png")
        try Data("hello".utf8).write(to: text)
        result = await Job.run(text, output: output)
        XCTAssertEqual(result, .failed(.notPNG))
        // Sparse: takes no room on the disk.
        let huge = place.appending(path: "huge.png")
        FileManager.default.createFile(atPath: huge.path, contents: nil)
        let handle = try FileHandle(forWritingTo: huge)
        try handle.truncate(atOffset: UInt64(Picture.maxBytes + 1))
        try handle.close()
        result = await Job.run(huge, output: output)
        XCTAssertEqual(result, .failed(.tooLarge))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.folder.path), "nothing was saved")
    }

    /// A path from Claude is someone else's: a link, a pipe or a folder in place of an image is turned away.
    func testReadsOnlyARealFile() async throws {
        let output = Output(folder: place.appending(path: "Diet"))
        let real = place.appending(path: "real.png")
        try Make.gradient().write(to: real)
        let link = place.appending(path: "link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        var result = await Job.run(link, output: output)
        XCTAssertEqual(result, .failed(.notPNG), "a link")
        let pipe = place.appending(path: "pipe.png")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        result = await Job.run(pipe, output: output)
        XCTAssertEqual(result, .failed(.notPNG), "a pipe does not keep it waiting")
        let folder = place.appending(path: "folder.png")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        result = await Job.run(folder, output: output)
        XCTAssertEqual(result, .failed(.notPNG))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.folder.path), "nothing was saved")
    }

    func testGivesUpAfterTheTimeLimit() async throws {
        let file = place.appending(path: "big.png")
        try Make.gradient(width: 1024, height: 1024).write(to: file)
        let result = await Job.run(file, output: Output(folder: place.appending(path: "Diet")), timeout: .milliseconds(1))
        XCTAssertEqual(result, .failed(.tooSlow))
    }

    func testSaysWhenAFileIsSmallAlready() async throws {
        let file = place.appending(path: "dot.png")
        try PNGWriter.write(width: 1, height: 1, palette: [RGBA(0, 0, 0, 255)], indices: [0], profile: nil).write(to: file)
        let result = await Job.run(file, output: Output(folder: place.appending(path: "Diet")))
        XCTAssertEqual(result, .alreadySmall)
    }
}
