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

    func testWholeAmountsAreReplaced() {
        XCTAssertEqual(fixed("خمسين ألف، قصدي أربعين ألف"), "أربعين ألف")
        XCTAssertEqual(fixed("السعر 3 ألف، لأ 4 ألف جنيه"), "السعر 4 ألف جنيه")
        XCTAssertEqual(fixed("خمسة وعشرين ألف، قصدي سبعة"), "سبعة")
        XCTAssertEqual(fixed("تلتمية ألف، قصدي ربعمية ألف"), "ربعمية ألف")
        XCTAssertEqual(fixed("تلات آلاف، قصدي خمس تلاف"), "خمس تلاف")
        XCTAssertEqual(fixed("ألف ومية، قصدي ألف وخمسين"), "ألف وخمسين")
        XCTAssertEqual(fixed("ثلاث آلاف، أقصد ثماني آلاف"), "ثماني آلاف")
        XCTAssertEqual(fixed("خمسة وستين، قصدي خمسين"), "خمسين")
        XCTAssertEqual(fixed("سبعين، قصدي تسعين"), "تسعين")
    }

    func testOneOClockAndTimeOfDay() {
        XCTAssertEqual(fixed("الساعة واحدة، قصدي اتنين"), "الساعة اتنين")
        XCTAssertEqual(fixed("الساعة تلاتة، قصدي الساعة واحدة"), "الساعة واحدة")
        XCTAssertEqual(fixed("الساعة 3 العصر، قصدي 4"), "الساعة 4 العصر")
        XCTAssertEqual(fixed("الساعة 3 ونص العصر، قصدي الساعة 9 الصبح"), "الساعة 9 الصبح")
        XCTAssertEqual(fixed("الساعة 3، قصدي الساعة 4 مش 5"), "الساعة 4 مش 5")
    }

    func testOrdinarySpeechIsLeftAlone() {
        for text in [
            "هتيجي الساعة 3 ولا لأ",
            "مش عارف 3 ولا 4، لأ مش متأكد",
            "آسف على التأخير",
            "قصدي إن الاجتماع مهم",
            "أنا عندي 3 لا 4",
            "جاي يوم الخميس، لا تنسى",
            "هنتقابل الاتنين، آسف التلات عندي دكتور",
            "هنتقابل الاتنين، معلش التلات الصبح محجوز",
            "الاجتماع الساعة 3، لا الساعة 4 مش هينفع",
            "الاجتماع الساعة 3، لا الساعة 4 ونص مش هينفع",
            "الاجتماع الساعة 3، لأ 4 مينفعش",
        ] {
            XCTAssertEqual(fixed(text), text)
        }
    }
}
