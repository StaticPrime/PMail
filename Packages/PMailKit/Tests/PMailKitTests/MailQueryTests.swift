import Foundation
import Testing
@testable import PMailKit

/// What's typed in the search field, for accounts without a search language of their own.
@Suite struct MailQueryTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func query(_ text: String) -> MailQuery { MailQuery(text, now: day(2026, 11, 21, hour: 15), calendar: calendar) }
    private func terms(_ text: String) -> [MailQuery.Term] { query(text).conditions.map(\.term) }

    @Test func wordsAndPhrases() {
        #expect(terms("  a  \"b c\"d ") == [.text("a"), .text("b c"), .text("d")])
        #expect(terms("“park day” pug") == [.text("park day"), .text("pug")], "curly quotes, as macOS types them")
        #expect(query("").isEmpty && query(" \"\" ").isEmpty && query("-").isEmpty)
        #expect(terms("e-mail") == [.text("e-mail")])
    }

    @Test func operators() {
        #expect(terms("from:alex to:\"Jane Doe\" CC:sam subject:lunch") == [.from("alex"), .to("Jane Doe"), .cc("sam"), .subject("lunch")])
        #expect(query("has:attachment is:unread is:starred").conditions == [.init(.hasAttachment), .init(.isUnread), .init(.isStarred)])
        #expect(query("is:read -is:read is:unstarred").conditions
                == [.init(.isUnread, isExcluded: true), .init(.isUnread), .init(.isStarred, isExcluded: true)])
        #expect(query("-from:news -\"big sale\" tacos").conditions
                == [.init(.from("news"), isExcluded: true), .init(.text("big sale"), isExcluded: true), .init(.text("tacos"))])
    }

    @Test func dates() {
        #expect(terms("after:2026/11/01 before:2026-11-21") == [.since(day(2026, 11, 1)), .before(day(2026, 11, 21))])
        #expect(terms("newer_than:7d older_than:1y newer_than:2m") == [.since(day(2026, 11, 14)), .before(day(2025, 11, 21)), .since(day(2026, 9, 21))])
        // Not a day, or not a length of time: searched for as typed.
        #expect(terms("after:2026/02/30 before:friday newer_than:soon older_than:d")
                == [.text("after:2026/02/30"), .text("before:friday"), .text("newer_than:soon"), .text("older_than:d")])
    }

    @Test func otherColonsAreJustWords() {
        #expect(terms("re: https://example.com/a has:fun from:") == [.text("re:"), .text("https://example.com/a"), .text("has:fun"), .text("from:")])
        #expect(terms("\"from:alex\"") == [.text("from:alex")])
        #expect(terms("subject:re:") == [.subject("re:")])
    }

    @Test func imapKeys() {
        func written(_ text: String) -> [IMAPCommandPart] {
            var builder = IMAPCommandBuilder()
            for (index, key) in query(text).imapKeys.enumerated() {
                if index > 0 { builder.text(" ") }
                key.write(into: &builder)
            }
            return builder.parts
        }
        #expect(written("from:alex is:unread -is:starred") == [.text(#"FROM "alex" UNSEEN UNFLAGGED"#)])
        #expect(written("to:sam -subject:sale") == [.text(#"OR TO "sam" CC "sam" NOT SUBJECT "sale""#)])
        #expect(written("has:attachment") == [.text(#"OR HEADER Content-Type "multipart/mixed" HEADER Content-Type "application/""#)])
        #expect(written("-pug") == [.text(#"NOT OR OR FROM "pug" SUBJECT "pug" TEXT "pug""#)])
        #expect(MailQuery("after:2026/11/01 before:2026/11/21").imapKeys.count == 2)
        #expect(IMAPSearchKey.matching(query: "after:2026/11/01") == [.since(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 1))!)])
    }

    @Test func matchesSummaries() {
        let message = MessageSummary(id: "1", from: MailAddress(name: "Zoë Ñúñez", email: "zoe@example.es"),
                                     to: [MailAddress(name: "Jamie", email: "jamie@example.com")], cc: [MailAddress(email: "sam@example.com")],
                                     subject: "Café crème on Friday", snippet: "Bring the receipt", date: day(2026, 11, 10, hour: 9), isUnread: true,
                                     hasAttachments: true)
        for found in ["CAFE receipt", "from:nunez", "from:zoe@example.es to:sam cc:sam", "subject:\"creme on\" has:attachment", "is:unread is:unstarred",
                      "after:2026/11/10 before:2026/11/11", "-from:jamie", "newer_than:1m"] {
            #expect(query(found).matches(message), "\(found)")
        }
        for missed in ["from:jamie", "subject:receipt", "is:read", "is:starred", "after:2026/11/11", "before:2026/11/10", "-has:attachment", "-friday",
                       "cc:jamie", "older_than:1m", "cafe budget"] {
            #expect(!query(missed).matches(message), "\(missed)")
        }
    }

    @Test func microsoftsWordsForAttachments() {
        #expect(MicrosoftMailService.searchWords("from:alex has:attachment") == "from:alex hasAttachments:true")
        #expect(MicrosoftMailService.searchWords("Has:attachments \"has:attachment\"") == "hasAttachments:true \"has:attachment\"")
        #expect(MicrosoftMailService.searchWords("lunch \"tacos\" has:attachment2") == "lunch \"tacos\" has:attachment2")
    }

    @Test func providersThatNeedAnAppPassword() {
        #expect(ServerPresets.appPassword(forEmail: "pug@yahoo.com")?.provider == "Yahoo")
        #expect(ServerPresets.appPassword(forEmail: "pug@AOL.com")?.provider == "AOL")
        #expect(ServerPresets.appPassword(forEmail: "pug@gmx.com") == nil && ServerPresets.appPassword(forEmail: "pug") == nil)
        // Yahoo's addresses elsewhere, and other domains it handles, are known by the server found for them.
        #expect(ServerPresets.appPassword(forServer: "imap.mail.yahoo.com")?.page.host == "login.yahoo.com")
        #expect(ServerPresets.appPassword(forServer: " POP.aol.com ")?.provider == "AOL")
        #expect(ServerPresets.appPassword(forServer: "imap.fastmail.com")?.provider == "Fastmail")
        #expect(ServerPresets.appPassword(forServer: "mail.example.com") == nil)
    }
}
