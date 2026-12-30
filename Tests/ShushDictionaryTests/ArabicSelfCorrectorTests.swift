import XCTest
@testable import ShushDictionary

final class ArabicSelfCorrectorTests: XCTestCase {
    private func fixed(_ text: String) -> String { SelfCorrector.apply(to: text).text }

    func testTimesNumbersAndDays() {
        XCTAssertEqual(fixed("الاجتماع الساعة 3، قصدي الساعة 4 ونص."), "الاجتماع الساعة 4 ونص.")
        XCTAssertEqual(fixed("الاجتماع الساعة تلاتة، قصدي أربعة"), "الاجتماع الساعة أربعة")
        XCTAssertEqual(fixed("عندنا 12، لأ 15 تذكرة"), "عندنا 15 تذكرة")
        XCTAssertEqual(fixed("هنتقابل يوم الاتنين، آسف، يوم التلات"), "هنتقابل يوم التلات")
        XCTAssertEqual(fixed("ابعته بكرة قصدي النهاردة"), "ابعته النهاردة")
        XCTAssertEqual(fixed("خمسة وعشرين، لأ قصدي تلاتين"), "تلاتين")
    }

    func testOrdinarySpeechIsLeftAlone() {
        for text in [
            "هتيجي الساعة 3 ولا لأ",
            "مش عارف 3 ولا 4، لأ مش متأكد",
            "آسف على التأخير",
            "قصدي إن الاجتماع مهم",
            "أنا عندي 3 لا 4",
            "جاي يوم الخميس، لا تنسى",
        ] {
            XCTAssertEqual(fixed(text), text)
        }
    }
}
