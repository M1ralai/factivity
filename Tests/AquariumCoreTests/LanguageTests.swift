import XCTest
@testable import AquariumCore

final class LanguageTests: XCTestCase {
    func testPicksSystemLanguageUnlessChosen() {
        XCTAssertEqual(Language.pick(saved: nil, system: ["tr-TR", "en-US"]), .tr)
        XCTAssertEqual(Language.pick(saved: nil, system: ["de-DE", "tr-TR"]), .en)
        XCTAssertEqual(Language.pick(saved: nil, system: []), .en)
        XCTAssertEqual(Language.pick(saved: "en", system: ["tr-TR"]), .en)
        XCTAssertEqual(Language.pick(saved: "xx", system: ["tr-TR"]), .tr)
    }
    func testTextAndNumbersFollowLanguage() {
        let before = Language.current
        defer { Language.current = before }
        Language.current = .en
        XCTAssertEqual(L("Quit", "Çıkış"), "Quit"); XCTAssertEqual(Language.en.percent(31.6), "32%")
        Language.current = .tr
        XCTAssertEqual(L("Quit", "Çıkış"), "Çıkış"); XCTAssertEqual(Language.tr.percent(31.6), "%32")
    }
}
