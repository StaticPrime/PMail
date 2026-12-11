import Foundation
import Testing
@testable import PMailKit

@Suite("Phishing checks")
struct PhishingChecksTests {
    private func message(_ id: String, from sender: String, isDraft: Bool = false) -> MessageSummary {
        MessageSummary(id: id, from: MailAddress(email: sender), subject: id, isDraft: isDraft, messageIDHeader: "<\(id)@example.com>")
    }

    private var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("PhishingChecks-\(UUID().uuidString)", isDirectory: true)
    }

    @Test("Mail from a trusted sender, checked before, kept out of junk or not sent yet isn't checked")
    func choosing() {
        let messages = [message("stranger", from: "who@example.net"), message("friend", from: "Friend@Example.com"),
                        message("seen", from: "who@example.net"), message("kept", from: "who@example.net"),
                        message("draft", from: "me@example.com", isDraft: true)]
        let wanted = PhishingScreen.needingCheck(messages, trusted: ["friend@example.com"], checked: ["seen"], kept: ["kept"])
        #expect(wanted.map(\.id) == ["stranger"])
    }

    @Test("What was found is kept with the message, wherever it's listed")
    func results() async {
        let file = folder.appendingPathComponent(PhishingChecks.fileName)
        let checks = PhishingChecks(file: file)
        await checks.record([message("a", from: "x@example.net")], warning: "A link doesn’t go where it says.")
        await checks.record([message("b", from: "x@example.net")], warning: nil)
        // The same message under another ID, as after it's moved.
        var moved = message("a", from: "x@example.net")
        moved.id = "elsewhere"
        let found = await PhishingChecks(file: file).results(for: [moved, message("b", from: "x@example.net"), message("c", from: "y@example.net")])
        #expect(found["elsewhere"]?.warning == "A link doesn’t go where it says.")
        #expect(found["b"] != nil && found["b"]?.warning == nil)
        #expect(found["c"] == nil)
    }

    @Test("Senders marked as not spam are remembered, whatever the case of their address, until taken off")
    func notSpam() async {
        let file = folder.appendingPathComponent(NotSpamSenders.fileName)
        let senders = NotSpamSenders(file: file)
        await senders.add([" News@Example.com ", "other@example.org", "not an address"])
        #expect(await NotSpamSenders(file: file).all() == ["news@example.com", "other@example.org"])
        await senders.remove(["NEWS@example.com"])
        #expect(await NotSpamSenders(file: file).all() == ["other@example.org"])
    }
}
