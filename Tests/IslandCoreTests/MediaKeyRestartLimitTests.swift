import Testing
@testable import IslandCore

struct MediaKeyRestartLimitTests {
    @Test func allowsThreeReconnectsAnHour() {
        var limit = MediaKeyRestartLimit()
        #expect(limit.allow(at: 0) && limit.allow(at: 10) && limit.allow(at: 20))
        #expect(!limit.allow(at: 30) && !limit.allow(at: 3599))
        // Refused attempts do not extend the wait.
        #expect(limit.allow(at: 3600) && !limit.allow(at: 3601))
    }
}
