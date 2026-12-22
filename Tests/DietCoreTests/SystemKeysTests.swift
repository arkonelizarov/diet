import XCTest
@testable import DietCore

final class SystemKeysTests: XCTestCase {
    private struct Keys: Codable, Equatable { let code: UInt32 }

    func testFindsTheKeysThatMacOSUses() {
        let list: [[String: Any]] = [
            ["kHISymbolicHotKeyEnabled": true, "kHISymbolicHotKeyCode": 2, "kHISymbolicHotKeyModifiers": 4352],
            ["kHISymbolicHotKeyEnabled": false, "kHISymbolicHotKeyCode": 3, "kHISymbolicHotKeyModifiers": 4352],
        ]
        XCTAssertTrue(SystemKeys.use(code: 2, modifiers: 4352, in: list))
        XCTAssertFalse(SystemKeys.use(code: 2, modifiers: 256, in: list))
        // Turned off in System Settings: free.
        XCTAssertFalse(SystemKeys.use(code: 3, modifiers: 4352, in: list))
        XCTAssertFalse(SystemKeys.use(code: 2, modifiers: 4352, in: [["kHISymbolicHotKeyCode": "2"]]))
    }

    func testReadsTheSavedShortcut() throws {
        let standard = Keys(code: 2)
        XCTAssertEqual(SystemKeys.saved(nil, standard: standard), standard)
        XCTAssertNil(SystemKeys.saved(Data(), standard: standard))
        XCTAssertEqual(SystemKeys.saved(try JSONEncoder().encode(Keys(code: 7)), standard: standard), Keys(code: 7))
        // Damaged settings turn it off rather than stop the app.
        XCTAssertNil(SystemKeys.saved(Data("{".utf8), standard: standard))
        XCTAssertEqual(SystemKeys.saved("text", standard: standard), standard)
    }
}
