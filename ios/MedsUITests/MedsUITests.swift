import XCTest

/// Walks through the main screens on demo data (the app runs with `-uitest`: no server,
/// a throwaway data file) and attaches a screenshot of every step.
///   scripts/uitest.sh   runs it and saves the screenshots to build/uitest-shots
@MainActor
final class MedsUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest"]
        app.launch()
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func tap(_ id: String) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 5), "no element \(id)")
        e.tap()
    }

    /// A person's night pill: prefilled dose, the dose menu, adding a second med with a typed dose.
    func testPersonIntake() {
        shot("01-main-me")
        // One chip per med, whatever doses it was given in.
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "med:Мелатонин").count, 1)
        tap("med:Мелатонин")
        XCTAssertTrue(el("quick:save").waitForExistence(timeout: 5))
        shot("01b-quick-selected")
        tap("quick:details")
        let dose = el("dose:Мелатонин")
        XCTAssertTrue(dose.waitForExistence(timeout: 5))
        XCTAssertTrue(dose.label.contains("3 мг"), "dose not prefilled: \(dose.label)")
        shot("02-editor-prefilled")

        dose.tap()
        XCTAssertTrue(app.buttons["1.5 мг"].waitForExistence(timeout: 5))
        shot("03-dose-menu")
        app.buttons["1.5 мг"].tap()
        XCTAssertTrue(el("dose:Мелатонин").label.contains("1.5 мг"))

        let add = el("editor:add")
        add.tap()
        add.typeText("цинк\n")
        XCTAssertTrue(el("dose:Цинк").waitForExistence(timeout: 5))
        shot("04-editor-two-meds")

        tap("dose:Цинк")
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("10 мг")
        shot("05-dose-alert")
        app.alerts.buttons["Готово"].tap()
        XCTAssertTrue(el("dose:Цинк").label.contains("10 мг"))

        // Swipe to remove, then put it back.
        el("dose:Цинк").swipeLeft()
        shot("06-swipe-remove")
        app.buttons["Убрать"].firstMatch.tap()
        XCTAssertFalse(el("dose:Цинк").exists)

        tap("editor:save")
        XCTAssertTrue(el("quick:other").waitForExistence(timeout: 5))
        shot("07-main-after-save")
    }

    /// Quick log without the editor: tick, move the time back, save; then undo.
    func testQuickLogAndUndo() {
        tap("med:Магний")
        app.buttons["−1 ч"].tap()
        let save = el("quick:save")
        XCTAssertTrue(save.label.contains("в "), "time not shown: \(save.label)")
        shot("08-quick-hour-ago")
        save.tap()
        XCTAssertTrue(el("banner:undo").waitForExistence(timeout: 5))
        XCTAssertFalse(el("quick:save").exists, "selection not cleared")
        shot("09-saved-banner")
        tap("banner:undo")
        XCTAssertFalse(el("banner:undo").waitForExistence(timeout: 2))
        shot("10-after-undo")
    }

    /// A pet: switching profile, a set as a shortcut, unticking one med of it.
    func testPetSet() {
        tap("profile:Песик")
        shot("11-main-pet")
        tap("set:Пробиотик+Омега-3+Глюкозамин+Хондроитин")
        XCTAssertTrue(el("quick:save").waitForExistence(timeout: 5))
        shot("12-set-selected")
        tap("med:Глюкозамин")   // not today
        shot("13-set-minus-one")
        tap("quick:details")
        XCTAssertTrue(el("dose:Хондроитин").waitForExistence(timeout: 5))
        XCTAssertFalse(el("dose:Глюкозамин").exists)
        shot("14-editor-three")
        tap("dose:Пробиотик")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        shot("15-pet-dose-alert")
    }

    /// Adding a profile and the settings screen.
    func testProfilesAndSettings() {
        tap("profile:add")
        shot("21-new-profile")
        app.typeText("Мама")
        app.buttons["👵"].tap()
        shot("22-new-profile-filled")
        app.navigationBars["Новый профиль"].buttons["Добавить"].tap()
        XCTAssertTrue(el("profile:Мама").waitForExistence(timeout: 5))
        shot("23-main-new-profile")

        tap("settings")
        XCTAssertTrue(app.navigationBars["Настройки"].waitForExistence(timeout: 5))
        shot("24-settings")
    }
}
