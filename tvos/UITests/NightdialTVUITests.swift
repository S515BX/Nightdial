import XCTest

/// Drives Nightdial with the Siri Remote in the Apple TV simulator, against the pretend provider in mock_provider.py
/// (it must be running on port 8099). Screenshots go to /tmp/nightdial-shots.
final class NightdialTVUITests: XCTestCase {
    private let app = XCUIApplication()
    private let remote = XCUIRemote.shared
    private static let shots = URL(fileURLWithPath: "/tmp/nightdial-shots")

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
    }

    private func press(_ b: XCUIRemote.Button, _ times: Int = 1, pause: TimeInterval = 0.45) {
        for _ in 0..<times { remote.press(b); wait(pause) }
    }

    private func hold(_ b: XCUIRemote.Button, _ seconds: TimeInterval = 0.9) { remote.press(b, forDuration: seconds); wait(0.6) }

    private func wait(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: Self.shots.appendingPathComponent(name + ".png"))
    }

    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func see(_ id: String, _ seconds: TimeInterval = 6, _ note: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(any(id).waitForExistence(timeout: seconds), "\(id) isn't on screen. \(note)", file: file, line: line)
    }

    private func gone(_ id: String, _ note: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(any(id).exists, "\(id) is still on screen. \(note)", file: file, line: line)
    }

    private var hero: String { any("hero").label }

    /// The words of whatever is selected right now, in the top menu or list.
    private var selected: [String] {
        app.descendants(matching: .any).matching(NSPredicate(format: "isSelected == true")).allElementsBoundByIndex.map { $0.label }
    }

    private func launch(_ args: [String] = []) {
        app.launchArguments = args
        app.launch()
    }

    // MARK: Demo channels: the guide, menus and settings

    func test1Demo() {
        launch(["-nightdial.debug.demo", "YES"])
        see("hero", 20)
        wait(3)
        XCTAssertTrue(hero.contains("101"), hero)
        shot("01-guide")
        press(.down, 2)
        XCTAssertTrue(hero.contains("103"), hero)
        press(.right, 2)
        shot("02-guide-later")
        press(.select)
        see("panel-Program")
        shot("03-program")
        press(.menu)
        gone("panel-Program")
        press(.menu)
        XCTAssertTrue(hero.contains("101"), "Back returns to the playing channel: " + hero)
        hold(.select)
        see("panel-Channel options")
        shot("04-channel-options")
        press(.down, 11)
        shot("05-channel-options-end")
        press(.menu)
        press(.menu)
        see("menu")
        shot("06-menu-groups")
        press(.down, 3)
        hold(.select)
        press(.down)
        shot("07-group-moving")
        press(.select)
        press(.left)
        shot("08-menu-screens")
        press(.down, 9)
        press(.select)
        see("panel-Settings")
        shot("09-settings")
        press(.down, 30, pause: 0.12)
        wait(0.5)
        shot("10-settings-end")
        press(.up, 32, pause: 0.12)
        wait(0.5)
        shot("11-settings-top")
        press(.menu)
        press(.up, 2)
        press(.select)
        see("panel-Themes & look")
        shot("12-themes")
        press(.right)
        press(.select)
        wait(1)
        shot("13-theme-changed")
        press(.left)
        press(.select)
        press(.down, 5)
        press(.right)
        shot("14-themes-lower")
        press(.menu)
        press(.menu)
        wait(1)
        gone("menu")
        shot("15-guide-again")
    }

    func test2DemoLibrary() {
        launch(["-nightdial.debug.demo", "YES", "-nightdial.debug.sheet", "ondemand"])
        see("library", 20)
        wait(1.5)
        shot("20-library")
        press(.right)
        press(.down)
        press(.right, 2)
        shot("21-library-poster")
        press(.select)
        see("title-screen")
        wait(1)
        shot("22-movie")
        press(.menu)
        press(.menu)
        press(.up, 2)
        press(.right)
        shot("23-series")
        press(.down)
        press(.right)
        press(.select)
        see("title-screen")
        wait(1.5)
        shot("24-show")
        press(.down, 3)
        shot("25-show-episode")
    }

    // MARK: A provider: signing in, live TV, VLC, catch-up and movies

    func test3SignIn() {
        launch()
        see("panel-Add a playlist", 20)
        shot("30-sign-in")
        press(.down)
        type("http://127.0.0.1:8099", "31-keyboard")
        type("demo")
        type("demo")
        shot("32-sign-in-filled")
        press(.select)
        see("hero", 25)
        wait(6)
        shot("33-signed-in")
        gone("panel-Add a playlist", "The sign-in screen should close.")
        XCTAssertTrue(hero.contains("Harbor News"), hero)
    }

    /// Opens the selected field's keyboard, types and presses Done.
    private func type(_ text: String, _ name: String? = nil) {
        press(.select)
        wait(1.2)
        if let name { shot(name) }
        app.typeText(text)
        wait(0.5)
        press(.down, 4, pause: 0.35)       // to the keyboard's own "done" button
        press(.select)
        wait(1.5)
    }

    func test4LiveTV() {
        launch(["-nightdial.vlcAll", "NO"])
        wait(9)
        see("banner", 12, "Nightdial opens on the last channel in full screen.")
        shot("40-opens-full-screen")
        press(.menu)
        gone("banner", "Back clears the banner first.")
        shot("41-picture-only")
        press(.down)
        see("banner")
        wait(3)
        shot("42-next-channel")
        press(.select)
        see("panel")
        shot("43-player-panel")
        press(.left, 3, pause: 0.25)
        shot("44-scrubbing")
        wait(2)
        press(.down)
        press(.right)
        shot("45-panel-buttons")
        press(.menu)
        gone("panel")
        press(.left)
        see("channel-strip")
        shot("46-channel-list")
        // the 24/7 channels are HEVC: they must show their picture in VLC
        press(.down, 6)
        press(.select)
        wait(8)
        shot("47-247-in-vlc")
        press(.select)
        wait(1)
        shot("48-247-panel")
        XCTAssertTrue(any("panel").label.contains("VLC") || app.staticTexts["VLC"].exists, "24/7 channels play in VLC")
        press(.menu)
        hold(.select)
        see("panel-Options")
        shot("49-watching-options")
        press(.menu)
        press(.menu, 2)
        wait(1.5)
        see("hero")
        shot("50-guide-with-vlc-preview")
    }

    func test5CatchUpAndMovies() {
        launch(["-nightdial.startFull", "NO"])
        see("hero", 25)
        wait(6)
        shot("60-guide")
        press(.left, 3)
        press(.select)
        see("panel-Program")
        shot("61-past-program")
        press(.menu)
        press(.menu)
        press(.menu)
        see("menu")
        press(.left)
        press(.down)
        press(.select)
        see("library")
        wait(3)
        shot("62-provider-library")
        press(.right)
        press(.right)
        press(.select)
        see("title-screen")
        wait(1.5)
        shot("63-mkv-title")
        press(.select)
        see("movie-player", 10)
        wait(9)
        press(.up)
        shot("64-mkv-in-vlc")
        press(.right, 3, pause: 0.25)
        wait(3)
        press(.up)
        shot("65-mkv-after-seek")
        press(.down)
        press(.right, 3)
        shot("66-mkv-buttons")
        press(.menu)
        press(.menu)
        wait(1.5)
        gone("movie-player")
        shot("67-title-with-resume")
        press(.menu)
        press(.left)
        press(.select)
        see("title-screen")
        wait(1.5)
        press(.select)
        wait(8)
        shot("68-mp4-apple-player")
        press(.menu)
        wait(1)
        press(.menu)
        wait(1)
        shot("69-after-mp4")
    }

    /// Back twice at the top level goes to the Apple TV's Home Screen.
    func test6Leaving() {
        launch(["-nightdial.startFull", "NO"])
        see("hero", 25)
        wait(3)
        press(.menu, 1, pause: 0.5)
        press(.menu, 1, pause: 0.5)
        wait(2)
        XCTAssertNotEqual(app.state, .runningForeground, "Back twice leaves Nightdial")
        shot("70-left")
        app.activate()
        wait(5)
        shot("71-back-again")
        wait(8)
        shot("72-back-later")
        see("hero")
        press(.down)
        shot("73-remote-works")
    }
}
