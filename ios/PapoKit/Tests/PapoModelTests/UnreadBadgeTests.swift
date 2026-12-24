import PapoFFI
import Testing

@testable import PapoModel

@Suite struct UnreadBadgeTests {
    @Test func aCountStaysAsShortAsItsMark() {
        #expect(badge(.exact(count: 0)).count == nil)
        #expect(badge(.exact(count: 3)).count == "3")
        #expect(badge(.exact(count: 99)).count == "99")
        #expect(badge(.exact(count: 100)).count == "99+")
        #expect(badge(.exact(count: .max)).count == "99+")
    }

    @Test func aCountThatMayBeTooLowSaysSo() {
        #expect(badge(.atLeast(count: 3)).count == "3+")
        #expect(badge(.atLeast(count: 120)).count == "99+")
        #expect(badge(.atLeast(count: 0)).count == nil)
    }

    @Test func whatIsNotKnownToBeUnreadCountsAsRead() {
        #expect(badge(.atLeast(count: 0), hasUnread: nil).hasUnread == false)
        #expect(badge(.atLeast(count: 0), hasUnread: true).hasUnread)
        #expect(badge(.exact(count: 1), hasUnread: nil).hasUnread)
    }

    private func badge(_ mentions: FfiUnreadCount, hasUnread: Bool? = false) -> UnreadBadge {
        UnreadBadge(mentions: mentions, hasUnread: hasUnread)
    }
}
