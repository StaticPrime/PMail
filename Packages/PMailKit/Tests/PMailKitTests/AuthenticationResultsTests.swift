import Foundation
import Testing
@testable import PMailKit

/// Whether the server that received a message found it was from its From address's domain (DMARC, in its
/// Authentication-Results), believing only the receiving server's own fields: those at the top.
struct AuthenticationResultsTests {
    private let google = "mx.google.com; dkim=pass header.i=@example.com header.s=s1 header.b=AbC; "
        + "spf=pass (google.com: domain of a@example.com designates 203.0.113.5 as permitted sender) smtp.mailfrom=a@example.com; "
        + "dmarc=pass (p=REJECT sp=REJECT dis=NONE) header.from=example.com"
    private let microsoft = "spf=pass (sender IP is 203.0.113.5) smtp.mailfrom=example.com; dkim=pass (signature was verified) "
        + "header.d=example.com;dmarc=pass action=none header.from=example.com;compauth=pass reason=100"

    @Test func theReceivingServersVerdict() {
        #expect(SenderAuthentication.read([google]) == SenderAuthentication(passed: true, domain: "example.com"))
        #expect(SenderAuthentication.read([microsoft]) == SenderAuthentication(passed: true, domain: "example.com"), "a server that names itself not at all")
        // iCloud writes a field for each check, all its own.
        let iCloud = ["bimi.icloud.com; bimi=none", "dmarc.icloud.com; dmarc=fail header.from=bank.example",
                      "dkim-verifier.icloud.com; dkim=none", "spf.icloud.com; spf=fail smtp.mailfrom=bank.example"]
        #expect(SenderAuthentication.read(iCloud) == SenderAuthentication(passed: false, domain: "bank.example"))
        #expect(SenderAuthentication.read(["mx.example; dmarc=pass (p=none; sp=none) header.from=\"Example.COM.\""])
                == SenderAuthentication(passed: true, domain: "example.com"), "comments with semicolons, quotes, case and a final dot")
        #expect(SenderAuthentication.read(["mx.example 1; dmarc=fail header.from=a@example.com"])?.domain == "example.com", "a version, an address")
        #expect(SenderAuthentication.read(["mx.example; dmarc=fail header.from=x.example", "mx.example; dmarc=pass header.from=x.example"])?.passed == false,
                "the first verdict counts")
    }

    @Test func nothingToGoBy() {
        #expect(SenderAuthentication.read([]) == nil)
        #expect(SenderAuthentication.read(["mx.example; none"]) == nil)
        #expect(SenderAuthentication.read(["mx.example; dmarc=none header.from=example.com"]) == nil, "a domain with no DMARC record")
        #expect(SenderAuthentication.read(["spf=pass smtp.mailfrom=x.example; dmarc=bestguesspass action=none header.from=x.example"]) == nil)
        #expect(SenderAuthentication.read(["mx.example; dmarc=pass"]) == nil, "for no domain")
    }

    /// A field a sender wrote into the message sits below the receiving server's, and isn't believed.
    @Test func whatTheSenderWroteIsPassedOver() {
        let ownLast = ["mx.google.com; spf=pass smtp.mailfrom=x.example", "mail.attacker.example; dmarc=pass header.from=bank.example"]
        #expect(SenderAuthentication.read(ownLast) == nil)
        let lookalike = ["mx.google.com; spf=pass", "evil.google.com.attacker.example; dmarc=pass header.from=bank.example"]
        #expect(SenderAuthentication.read(lookalike) == nil)
        let afterMicrosoft = ["spf=none smtp.mailfrom=x.example", "mx.attacker.example; dmarc=pass header.from=bank.example"]
        #expect(SenderAuthentication.read(afterMicrosoft) == nil)
        let pastAnother = ["mx.google.com; spf=pass", "relay.example; spf=pass", "mx.google.com; dmarc=pass header.from=bank.example"]
        #expect(SenderAuthentication.read(pastAnother) == nil, "only the fields right below the first, from the same server")
    }

    @Test func whoAMessageIsFrom() {
        func summary(from address: String, _ authentication: SenderAuthentication?) -> MessageSummary {
            MessageSummary(id: "1", from: MailAddress(email: address), senderHints: SenderHints(authentication: authentication))
        }
        let passed = SenderAuthentication(passed: true, domain: "example.com")
        let failed = SenderAuthentication(passed: false, domain: "example.com")
        #expect(summary(from: "Ann@Example.com", passed).hasVerifiedSender)
        #expect(!summary(from: "ann@other.example", passed).hasVerifiedSender, "a pass for another domain says nothing of this one")
        #expect(!summary(from: "ann@mail.example.com", passed).hasVerifiedSender, "nor for its parent")
        #expect(!summary(from: "ann@example.com", failed).hasVerifiedSender && !summary(from: "ann@example.com", nil).hasVerifiedSender)
        #expect(summary(from: "ann@example.com", failed).credibleFrom == nil, "a From address found forged is no one's")
        #expect(summary(from: "ann@example.com", nil).credibleFrom?.email == "ann@example.com")
        #expect(summary(from: "ann@other.example", failed).credibleFrom?.email == "ann@other.example")
    }

    /// Each way mail arrives carries the server's verdict: IMAP's header block (every field, in order), a whole message
    /// (POP, a mailbox on the Mac), and Graph's headers for new mail.
    @Test func everyServiceReadsIt() throws {
        let block = Data(("Authentication-Results: mx.google.com;\r\n dmarc=pass header.from=example.com\r\n"
            + "X-Spam: no\r\nAuthentication-Results: relay.example; dmarc=fail header.from=example.com\r\n\r\n").utf8)
        #expect(IMAPHeaderFields.values(of: "authentication-results", in: block)
                == ["mx.google.com; dmarc=pass header.from=example.com", "relay.example; dmarc=fail header.from=example.com"])
        #expect(IMAPMailService.senderHints(from: IMAPHeaderFields.parse(block), block: block)?.authentication?.passed == true)

        let raw = "Authentication-Results: mx.example; dmarc=pass header.from=example.com\r\n"
            + "Authentication-Results: mx.example; dmarc=fail header.from=example.com\r\n"
            + "From: Ann <ann@example.com>\r\nTo: me@example.net\r\nSubject: Hi\r\n\r\nHello\r\n"
        #expect(MIMEParser.parse(Data(raw.utf8)).summary(id: "1").hasVerifiedSender)

        let graph = try JSONValue.parse(Data(#"""
        {"id": "m1", "from": {"emailAddress": {"name": "Ann", "address": "ann@example.com"}},
         "internetMessageHeaders": [{"name": "Received", "value": "from x"},
                                    {"name": "Authentication-Results", "value": "spf=pass smtp.mailfrom=example.com; dmarc=pass action=none header.from=example.com"}]}
        """#.utf8))
        #expect(MicrosoftMailService.summary(from: graph)?.hasVerifiedSender == true)
        #expect(MicrosoftMailService.summary(from: try JSONValue.parse(Data(#"{"id": "m2"}"#.utf8)))?.senderHints == nil)
    }
}
