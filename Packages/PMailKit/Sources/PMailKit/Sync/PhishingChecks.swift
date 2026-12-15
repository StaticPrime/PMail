import Foundation

/// What HealthyPaws made of an account's messages it has checked for phishing, by Message-ID, so each is checked once
/// and a flagged one can say why. Kept in a JSON file in the account's folder.
public actor PhishingChecks {
    public struct Result: Codable, Sendable, Equatable {
        /// Why it was flagged; nil when it wasn't.
        public var warning: String?
        public var checkedAt: Date
    }

    public static let fileName = "Phishing Checks.json"

    public let file: URL
    private var results: [String: Result]?

    public init(file: URL) {
        self.file = file
    }

    public func record(_ summaries: [MessageSummary], warning: String?, at date: Date = Date()) {
        guard !summaries.isEmpty else { return }
        var current = loaded()
        for summary in summaries { current[JunkMarks.key(for: summary)] = Result(warning: warning, checkedAt: date) }
        // The oldest go once there are many: a message checked long ago is only checked again if it's opened.
        if current.count > 10_000 {
            current = Dictionary(uniqueKeysWithValues: current.sorted { $0.value.checkedAt > $1.value.checkedAt }.prefix(8_000)
                .map { ($0.key, $0.value) })
        }
        results = current
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(current).write(to: file, options: .atomic)
        } catch {
            // Kept in memory; written with the next change.
        }
    }

    /// What's known of some messages, by message ID.
    public func results(for summaries: [MessageSummary]) -> [String: Result] {
        let current = loaded()
        guard !current.isEmpty else { return [:] }
        var found: [String: Result] = [:]
        for summary in summaries {
            if let result = current[JunkMarks.key(for: summary)] { found[summary.id] = result }
        }
        return found
    }

    private func loaded() -> [String: Result] {
        if let results { return results }
        let read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Result].self, from: $0) } ?? [:]
        results = read
        return read
    }
}

/// The senders the person has said aren't spam (Not spam, Not Junk, or their mail moved out of the spam folder), whose
/// mail isn't checked for phishing. Reporting their mail as spam takes them off again. Kept in a JSON file in the
/// account's folder.
public actor NotSpamSenders {
    public static let fileName = "Not Spam Senders.json"

    public let file: URL
    private var addresses: Set<String>?

    public init(file: URL) {
        self.file = file
    }

    public func add(_ emails: [String]) {
        change { $0.formUnion(Self.addresses(in: emails)) }
    }

    public func remove(_ emails: [String]) {
        change { $0.subtract(Self.addresses(in: emails)) }
    }

    public func all() -> Set<String> {
        if let addresses { return addresses }
        let read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) } ?? []
        addresses = read
        return read
    }

    private static func addresses(in emails: [String]) -> [String] {
        emails.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { $0.contains("@") }
    }

    private func change(_ body: (inout Set<String>) -> Void) {
        var current = all()
        let before = current
        body(&current)
        guard current != before else { return }
        addresses = current
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(current).write(to: file, options: .atomic)
        } catch {
            // Kept in memory; written with the next change.
        }
    }
}

/// Which messages are checked for phishing.
public enum PhishingScreen {
    /// Of these messages, those to check: not drafts, nor mail from a trusted sender (someone in contacts, or one marked
    /// as not spam) that the server that received it found really is from their address's domain, as phishing often
    /// claims to be from someone the person knows; nor mail checked before or taken out of junk by hand.
    public static func needingCheck(_ messages: [MessageSummary], trusted: Set<String>, checked: Set<String>,
                                    kept: Set<String>) -> [MessageSummary] {
        messages.filter { message in
            guard !message.isDraft, !checked.contains(message.id), !kept.contains(message.id) else { return false }
            guard let sender = message.from?.email.lowercased() else { return true }
            return !(trusted.contains(sender) && message.hasVerifiedSender)
        }
    }
}
