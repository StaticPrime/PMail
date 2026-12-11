#if DEBUG
import Foundation

/// HealthyPaws as sample runs have it: made up here, so they never reach the real one or the person's mail. It takes a
/// file with "malware-sample" in it for a threat, one with "suspicious-sample" for suspicious, mail with "phishing-sample"
/// in it for phishing, and can't check anything with "unreadable-sample" in it.
final class SampleHealthyPaws: HealthyPawsService {
    var isInstalled: Bool
    /// HealthyPaws' side of the answer.
    var theirs = LinkConsent()
    /// Whether it answers at all.
    var isReachable = true
    /// Whether PMail last said its question was on screen.
    private(set) var heardAsking = false
    /// What it has been given to check.
    private(set) var checked: [(name: String, purpose: LinkPurpose)] = []

    init(isInstalled: Bool = false) {
        self.isInstalled = isInstalled
    }

    struct Silent: LocalizedError {
        var errorDescription: String? { "HealthyPaws is off. Open HealthyPaws to turn it on." }
    }

    func consent(_ mine: LinkConsent) async throws -> LinkConsent {
        guard isReachable else { throw Silent() }
        heardAsking = mine.isAsking
        theirs = theirs.merged(with: mine)
        return theirs
    }

    func scan(_ file: FileHandle, name: String, purpose: LinkPurpose) async throws -> LinkVerdict {
        guard isReachable else { throw Silent() }
        let data = try file.readToEnd() ?? Data()
        checked.append((name, purpose))
        func has(_ marker: String) -> Bool { data.range(of: Data(marker.utf8)) != nil }
        if has("unreadable-sample") { return LinkVerdict(result: .failed, error: "HealthyPaws couldn’t read it.") }
        if purpose == .phishing {
            guard has("phishing-sample") else { return LinkVerdict(result: .clean, checked: 1) }
            let threat = LinkThreat(name: "Heuristics.Phishing.Email.SpoofedDomain", type: "email", isCertain: false,
                                    reason: "It looks like phishing: a link in it doesn’t go where it says.")
            return LinkVerdict(result: .suspicious, threats: [threat], checked: 1)
        }
        if has("malware-sample") {
            let threat = LinkThreat(name: "Sample.Threat", type: "windows", isCertain: true, reason: "It matches a known threat.")
            return LinkVerdict(result: .threat, threats: [threat], checked: 1)
        }
        if has("suspicious-sample") {
            let threat = LinkThreat(name: "Sample.Suspicious", type: "documents", isCertain: false, reason: "It looks suspicious.")
            return LinkVerdict(result: .suspicious, threats: [threat], checked: 1)
        }
        return LinkVerdict(result: .clean, checked: 1)
    }
}
#endif
