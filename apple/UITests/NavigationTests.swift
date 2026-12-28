import XCTest

nonisolated final class NavigationTests: XCTestCase {
    @MainActor func testSampleNavigation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleLibrary"]
        #if os(tvOS)
        app.launch()
        let info = app.buttons["More Info"].firstMatch
        XCTAssertTrue(info.waitForExistence(timeout: 12))
        let remote = XCUIRemote.shared
        for key in [XCUIRemote.Button.right, .right, .down, .right] {
            if info.hasFocus { break }
            remote.press(key)
        }
        XCTAssertTrue(info.hasFocus)
        guard info.hasFocus else { return }
        remote.press(.select)
        XCTAssertTrue(app.buttons["Restart"].firstMatch.waitForExistence(timeout: 6))
        remote.press(.menu)
        XCTAssertTrue(info.waitForExistence(timeout: 6))
        #else
        app.launchArguments.append("-openSettings")
        app.launch()
        let toggle = app.switches["Letterboxd Averages"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["Import Letterboxd Data"].firstMatch.exists)
        #endif
    }
}
