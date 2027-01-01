import Testing
@testable import Shush

@Suite("Review fixes")
@MainActor
struct ReliabilityFixTests {
    @Test("A stop inside a word doesn't capitalise what follows")
    func addressesKeepTheirCase() async {
        let formatter = RuleBasedFormatter()
        #expect(await formatter.format("see google.com. then reply") == "See google.com. Then reply.")
        #expect(await formatter.format("done!\nnext") == "Done!\nNext.")
    }

    @Test("Stuck work that ignores cancellation still times out")
    func stuckWorkTimesOut() async {
        var release: CheckedContinuation<Void, Never>?
        let finished = await DictationController.completes(within: .milliseconds(50)) {
            await withCheckedContinuation { release = $0 }
        }
        #expect(!finished)
        release?.resume()
    }

    @Test("Work that ends in time is reported as finished")
    func quickWorkFinishes() async {
        #expect(await DictationController.completes(within: .seconds(5)) {})
    }
}
