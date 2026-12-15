import Foundation

/// What the mail server that received a message found when it checked who sent it: DMARC's verdict (in its
/// Authentication-Results header fields, RFC 8601) on the domain of the From address. A pass says that domain's owner
/// sent the message; nothing else in a message shows that its From address is the sender's, as anyone can write any
/// From address.
public struct SenderAuthentication: Codable, Sendable, Hashable {
    /// Whether DMARC passed (else it failed).
    public var passed: Bool
    /// The From address's domain it was for (header.from), in lowercase.
    public var domain: String

    public init(passed: Bool, domain: String) {
        self.passed = passed
        self.domain = domain.lowercased()
    }

    /// The receiving server's DMARC verdict, from a message's Authentication-Results fields in the order they're in the
    /// message: a server puts its own above the ones the message came with. So only the first field counts, with the
    /// ones right below it from the same server (named by the same domain, as iCloud's bimi.icloud.com and
    /// dmarc.icloud.com are, or unnamed when the first is, as Microsoft's are). A field a sender wrote into the message
    /// sits below the receiving server's, and is passed over; where the server adds none of its own, though, a sender's
    /// counts. Nil when they give no pass or fail.
    public static func read(_ fields: [String]) -> SenderAuthentication? {
        guard let first = fields.first else { return nil }
        let server = serverID(of: first)
        for field in fields {
            guard isFrom(server, serverID(of: field)) else { break }
            if let verdict = dmarc(in: field) { return verdict }
        }
        return nil
    }

    /// Who wrote a field (its authserv-id, in lowercase), or nil when it doesn't say (it starts with a result).
    static func serverID(of field: String) -> String? {
        let first = withoutComments(field).split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        // An optional version number may follow the authserv-id ("mx.example.com 1").
        let id = first.split(whereSeparator: \.isWhitespace).first.map { String($0).lowercased() } ?? ""
        return id.isEmpty || id.contains("=") ? nil : id
    }

    /// Whether a field by `id` is from the same server as the first field, by `server`: the same name, or one in the
    /// same domain (the server's name without its first part, "icloud.com" for "bimi.icloud.com").
    static func isFrom(_ server: String?, _ id: String?) -> Bool {
        guard let server else { return id == nil }
        guard let id else { return false }
        let labels = server.split(separator: ".")
        let domain = labels.count > 2 ? labels.dropFirst().joined(separator: ".") : server
        return id == server || id == domain || id.hasSuffix("." + domain)
    }

    /// The DMARC pass or fail in one field, with the domain it was for.
    static func dmarc(in field: String) -> SenderAuthentication? {
        let parts = withoutComments(field).split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        for part in parts {
            let words = part.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let method = words.first, method.lowercased().hasPrefix("dmarc=") else { continue }
            let result = method.dropFirst("dmarc=".count).lowercased()
            guard result == "pass" || result == "fail" else { continue }
            guard let from = words.first(where: { $0.lowercased().hasPrefix("header.from=") }) else { continue }
            var domain = String(from.dropFirst("header.from=".count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if let at = domain.lastIndex(of: "@") { domain = String(domain[domain.index(after: at)...]) }
            while domain.hasSuffix(".") { domain.removeLast() }
            guard !domain.isEmpty else { continue }
            return SenderAuthentication(passed: result == "pass", domain: domain)
        }
        return nil
    }

    /// A field without its comments (in parentheses, which may nest), which can hold anything, semicolons included.
    static func withoutComments(_ field: String) -> String {
        var depth = 0
        var kept = ""
        var escaped = false
        for character in field {
            if escaped {
                escaped = false
                if depth == 0 { kept.append(character) }
                continue
            }
            switch character {
            case "\\": escaped = true
            case "(": depth += 1
            case ")": depth = max(0, depth - 1)
            default: if depth == 0 { kept.append(character) }
            }
        }
        return kept
    }
}

extension MessageSummary {
    /// The receiving server's DMARC verdict on the From address's own domain, when it gave one.
    private var fromAuthentication: SenderAuthentication? {
        guard let check = senderHints?.authentication, var domain = from?.email.split(separator: "@").last.map({ $0.lowercased() }) else {
            return nil
        }
        while domain.hasSuffix(".") { domain.removeLast() }
        return check.domain == domain ? check : nil
    }

    /// Whether the receiving server found that the From address's domain sent the message (DMARC passed for it). Only
    /// then is mail from someone the person knows treated as theirs.
    public var hasVerifiedSender: Bool { fromAuthentication?.passed == true }

    /// The From address, unless the receiving server found that its domain didn't send the message (DMARC failed for
    /// it): then nil, as no one is known to have sent it.
    public var credibleFrom: MailAddress? { fromAuthentication?.passed == false ? nil : from }
}
