import Foundation
import Testing
@testable import PMailKit

/// Several inboxes in one list: the order, whose next page is needed, and what's filed away meanwhile.
@Suite struct CombinedInboxTests {
    private let work = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    private let home = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!

    private func date(_ minutes: Int) -> Date { Date(timeIntervalSinceReferenceDate: Double(minutes) * 60) }

    private func conversation(_ id: String, _ minutes: Int, unread: Bool = false) -> Conversation {
        Conversation(id: id, messages: [MessageSummary(id: "m-\(id)", threadID: id, subject: id, date: date(minutes), isUnread: unread)])
    }

    private func page(_ conversations: [Conversation], next: String? = nil, total: Int? = nil) -> ConversationPage {
        ConversationPage(conversations: conversations, totalCount: total, nextPageToken: next)
    }

    private func subjects(_ inbox: CombinedInbox) -> [String] { inbox.entries.map(\.conversation.id) }

    @Test func mergesNewestFirstAndKeepsTheSameConversationInTwoAccountsApart() {
        var inbox = CombinedInbox()
        inbox.setAccounts([work, home])
        #expect(inbox.accountsNeeded(for: 50) == [work, home] && inbox.totalCount == nil)
        inbox.add(page([conversation("a", 9), conversation("shared", 5)], total: 2), from: work)
        #expect(inbox.accountsNeeded(for: 50) == [home], "the other inbox may have anything")
        inbox.add(page([conversation("b", 7), conversation("shared", 5)], total: 2), from: home)
        #expect(subjects(inbox) == ["a", "b", "shared", "shared"])
        #expect(Set(inbox.entries.map(\.id)).count == 4)
        #expect(inbox.totalCount == 4 && !inbox.hasMore && inbox.accountsNeeded(for: 50).isEmpty)
    }

    @Test func asksOnlyForPagesThatCouldChangeTheRowsShowing() {
        var inbox = CombinedInbox()
        inbox.setAccounts([work, home])
        // Work gets a lot of mail; home's page goes much further back.
        inbox.add(page([conversation("w1", 100), conversation("w2", 90)], next: "1"), from: work)
        inbox.add(page([conversation("h1", 95), conversation("h2", 10)], next: "1"), from: home)
        #expect(inbox.accountsNeeded(for: 2).isEmpty, "the first two rows can't change")
        #expect(inbox.accountsNeeded(for: 4) == [work], "work's next page may come before home's old conversation")
        #expect(inbox.nextPage(of: work) == (1, "1"))
        inbox.add(page([conversation("w3", 80), conversation("w4", 5)]), from: work)
        #expect(subjects(inbox) == ["w1", "h1", "w2", "w3", "h2", "w4"])
        #expect(inbox.accountsNeeded(for: 4).isEmpty && inbox.hasMore)
        #expect(inbox.accountsNeeded(for: 6) == [home])
        // Offline, home isn't waited for.
        inbox.stopWaiting(for: home)
        #expect(inbox.accountsNeeded(for: 6).isEmpty && !inbox.hasMore)
    }

    @Test func aConversationOnTwoPagesIsOneRow() {
        var inbox = CombinedInbox()
        inbox.setAccounts([work])
        let newer = MessageSummary(id: "2", threadID: "t", date: date(20)), older = MessageSummary(id: "1", threadID: "t", date: date(2))
        inbox.add(page([Conversation(id: "t", messages: [newer])], next: "1"), from: work)
        inbox.add(page([Conversation(id: "t", messages: [older]), conversation("x", 1)]), from: work)
        #expect(subjects(inbox) == ["t", "x"])
        #expect(inbox.entries.first?.conversation.messages.map(\.id) == ["1", "2"])
        // Loaded again from the start, what was there goes.
        inbox.add(page([conversation("new", 30)]), from: work, startingOver: true)
        #expect(subjects(inbox) == ["new"])
    }

    @Test func filedMailStaysAwayUntilItsSettled() {
        var inbox = CombinedInbox()
        inbox.setAccounts([work, home])
        inbox.add(page([conversation("a", 9), conversation("b", 8)], total: 2), from: work)
        inbox.add(page([conversation("a", 7)], total: 1), from: home)
        inbox.hide(["m-a"], in: work)
        #expect(inbox.entries.map(\.accountID) == [work, home] && inbox.totalCount == 2, "only that account's copy goes")
        // The server still lists it when the inbox is loaded again meanwhile.
        inbox.add(page([conversation("a", 9), conversation("b", 8)], total: 2), from: work, startingOver: true)
        #expect(subjects(inbox) == ["b", "a"])
        inbox.settle(["m-a"], in: work, areGone: false)
        #expect(subjects(inbox) == ["a", "b", "a"] && inbox.totalCount == 3, "undone, it's back")
        inbox.hide(["m-a"], in: work)
        inbox.settle(["m-a"], in: work, areGone: true)
        #expect(subjects(inbox) == ["b", "a"] && inbox.totalCount == 2)
        // Moved back to the inbox later, with the same ID, it shows again.
        inbox.add(page([conversation("a", 9), conversation("b", 8)], total: 2), from: work, startingOver: true)
        #expect(subjects(inbox) == ["a", "b", "a"])
    }

    @Test func changesAndRemovedAccounts() {
        var inbox = CombinedInbox()
        inbox.setAccounts([work, home])
        inbox.add(page([conversation("a", 9, unread: true)]), from: work)
        inbox.add(page([conversation("a", 7, unread: true)]), from: home)
        inbox.update(["m-a"], in: home) { $0.isUnread = false }
        #expect(inbox.entries.map(\.conversation.isUnread) == [true, false])
        #expect(inbox.messages(of: home).map(\.id) == ["m-a"])
        inbox.setAccounts([home])
        #expect(inbox.entries.map(\.accountID) == [home])
        inbox.add(page([conversation("late", 99)]), from: work)
        #expect(subjects(inbox) == ["a"], "a page for an account that's gone is dropped")
        inbox.clear()
        #expect(inbox.entries.isEmpty && inbox.accountsNeeded(for: 1) == [home])
    }
}
