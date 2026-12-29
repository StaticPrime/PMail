import Foundation

/// What someone typed in the search field, for accounts whose servers have no search language of their own (IMAP and
/// POP): words and "quoted phrases", and the operators people know from Gmail. A minus sign in front of any of them leaves
/// out what matches it.
///
/// - `from:`, `to:` (To and Cc), `cc:` and `subject:`, with a word or a "quoted phrase"
/// - `has:attachment`
/// - `is:unread`, `is:read`, `is:starred` and `is:unstarred`
/// - `after:` and `before:` with a date (2026/11/21 or 2026-11-21): that day and later, and earlier than that day
/// - `newer_than:` and `older_than:` with a number of days, months or years (7d, 2m, 1y)
///
/// Anything else with a colon in it ("re:", a web address, an operator whose value makes no sense) is searched for as it is.
public struct MailQuery: Sendable, Hashable {
    public enum Term: Sendable, Hashable {
        /// In the sender, the subject or the text.
        case text(String)
        case from(String)
        case to(String)
        case cc(String)
        case subject(String)
        case hasAttachment
        case isUnread
        case isStarred
        /// Arrived at this moment (the start of a day) or later.
        case since(Date)
        /// Arrived before this moment (the start of a day).
        case before(Date)
    }

    public struct Condition: Sendable, Hashable {
        public var term: Term
        /// Whether messages that match the term are left out, rather than the only ones found.
        public var isExcluded: Bool

        public init(_ term: Term, isExcluded: Bool = false) {
            self.term = term
            self.isExcluded = isExcluded
        }
    }

    /// The most conditions a search has; the rest of a very long one is ignored.
    static let limit = 12

    /// Conditions that must all be met.
    public let conditions: [Condition]

    public var isEmpty: Bool { conditions.isEmpty }

    public init(_ text: String, now: Date = Date(), calendar: Calendar = .current) {
        conditions = Self.pieces(of: text).prefix(Self.limit).map { Self.condition(for: $0, now: now, calendar: calendar) }
    }

    // MARK: Reading what was typed

    /// A word or phrase as typed: `name` is what's before the colon of something like `from:alex`, and `value` the rest.
    private struct Piece {
        var isExcluded = false
        var name: String?
        var value = ""
    }

    private static func pieces(of text: String) -> [Piece] {
        var pieces: [Piece] = []
        var current = Piece()
        var hasStarted = false
        var inQuotes = false
        func finish() {
            if !current.value.isEmpty {
                pieces.append(current)
            } else if let name = current.name {
                // "from:" with nothing after it is just a word.
                pieces.append(Piece(isExcluded: current.isExcluded, value: name + ":"))
            }
            current = Piece()
            hasStarted = false
        }
        for character in text {
            if character == "\"" || character == "“" || character == "”" {
                // A quote starts a phrase of its own, unless it's an operator's value; a closing one ends either.
                if inQuotes || !(current.value.isEmpty && hasStarted) { finish() }
                inQuotes.toggle()
                if inQuotes { hasStarted = true }
            } else if inQuotes {
                current.value.append(character)
            } else if character.isWhitespace {
                finish()
            } else if character == "-", !hasStarted {
                current.isExcluded = true
                hasStarted = true
            } else if character == ":", current.name == nil, operators.contains(current.value.lowercased()) {
                current.name = current.value
                current.value = ""
            } else {
                current.value.append(character)
                hasStarted = true
            }
        }
        finish()
        return pieces
    }

    private static let operators: Set<String> = ["from", "to", "cc", "subject", "has", "is", "after", "before", "newer_than", "older_than"]

    private static func condition(for piece: Piece, now: Date, calendar: Calendar) -> Condition {
        guard let name = piece.name else { return Condition(.text(piece.value), isExcluded: piece.isExcluded) }
        let value = piece.value
        var term: Term?
        var isOpposite = false
        switch name.lowercased() {
        case "from": term = .from(value)
        case "to": term = .to(value)
        case "cc": term = .cc(value)
        case "subject": term = .subject(value)
        case "has": if ["attachment", "attachments"].contains(value.lowercased()) { term = .hasAttachment }
        case "is":
            switch value.lowercased() {
            case "unread": term = .isUnread
            case "read": (term, isOpposite) = (.isUnread, true)
            case "starred": term = .isStarred
            case "unstarred": (term, isOpposite) = (.isStarred, true)
            default: break
            }
        case "after": term = day(value, calendar: calendar).map(Term.since)
        case "before": term = day(value, calendar: calendar).map(Term.before)
        case "newer_than": term = ago(value, from: now, calendar: calendar).map(Term.since)
        case "older_than": term = ago(value, from: now, calendar: calendar).map(Term.before)
        default: break
        }
        guard let term else { return Condition(.text("\(name):\(value)"), isExcluded: piece.isExcluded) }
        return Condition(term, isExcluded: piece.isExcluded != isOpposite)
    }

    /// The start of a day written year first (2026/11/21, 2026-11-21), or nil when there's no such day.
    private static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.split(whereSeparator: { $0 == "/" || $0 == "-" }).map { Int($0) }
        guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2], (1900...9999).contains(year) else { return nil }
        let wanted = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: wanted), calendar.dateComponents([.year, .month, .day], from: date) == wanted else { return nil }
        return date
    }

    /// The start of the day this long ago: 7d, 2m or 1y.
    private static func ago(_ text: String, from now: Date, calendar: Calendar) -> Date? {
        guard let unit = text.lowercased().last, let count = Int(text.dropLast()), (1...10_000).contains(count) else { return nil }
        let component: Calendar.Component
        switch unit {
        case "d": component = .day
        case "m": component = .month
        case "y": component = .year
        default: return nil
        }
        return calendar.date(byAdding: component, value: -count, to: calendar.startOfDay(for: now))
    }

    // MARK: Messages on this Mac

    /// Whether a message matches, by what its summary says: its subject, the start of its text, its people, date, marks and
    /// files. Case and accents don't matter.
    public func matches(_ summary: MessageSummary) -> Bool {
        conditions.allSatisfy { Self.matches($0.term, summary) != $0.isExcluded }
    }

    private static func matches(_ term: Term, _ summary: MessageSummary) -> Bool {
        func holds(_ fields: [String], _ words: String) -> Bool { folded(fields.joined(separator: " ")).contains(folded(words)) }
        func people(_ addresses: [MailAddress]) -> [String] { addresses.flatMap { [$0.name ?? "", $0.email] } }
        let from = summary.from.map { [$0] } ?? []
        switch term {
        case let .text(words): return holds([summary.subject, summary.snippet] + people(from + summary.to + summary.cc), words)
        case let .from(words): return holds(people(from), words)
        case let .to(words): return holds(people(summary.to + summary.cc), words)
        case let .cc(words): return holds(people(summary.cc), words)
        case let .subject(words): return holds([summary.subject], words)
        case .hasAttachment: return summary.hasAttachments
        case .isUnread: return summary.isUnread
        case .isStarred: return summary.isStarred
        case let .since(date): return summary.date >= date
        case let .before(date): return summary.date < date
        }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    // MARK: IMAP

    /// The keys that find the same messages with UID SEARCH. IMAP can't search for attachments, so `has:attachment` goes by
    /// the kind of message: ones made of several parts, or that are a file themselves.
    var imapKeys: [IMAPSearchKey] {
        conditions.map { condition in
            let key: IMAPSearchKey
            switch condition.term {
            case let .text(words): key = .or(.or(.from(words), .subject(words)), .text(words))
            case let .from(words): key = .from(words)
            case let .to(words): key = .or(.to(words), .cc(words))
            case let .cc(words): key = .cc(words)
            case let .subject(words): key = .subject(words)
            case .hasAttachment: key = .or(.header("Content-Type", "multipart/mixed"), .header("Content-Type", "application/"))
            case .isUnread: return condition.isExcluded ? .seen : .unseen
            case .isStarred: return condition.isExcluded ? .unflagged : .flagged
            case let .since(date): key = .since(date)
            case let .before(date): key = .before(date)
            }
            return condition.isExcluded ? .not(key) : key
        }
    }
}
