import AppKit
import PMailKit
import SwiftUI

/// The account switcher, from the picture at the top right: the account showing, the others to switch to, adding one
/// and the account's settings.
struct AccountMenu: View {
    let app: AppModel
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let current = app.current?.account {
                HStack {
                    Spacer()
                    Text(current.email).font(.pm(13, .medium)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Spacer()
                }
                .overlay(alignment: .trailing) { IconButton(symbol: "xmark", help: "Close", size: 28, iconSize: 11, action: dismiss) }
                .padding(.bottom, 14)
                AccountAvatar(account: current, size: 80)
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                Text("Hi, \(current.name.split(separator: " ").first.map(String.init) ?? current.email)!")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 10)
                HStack(spacing: 6) {
                    ProviderLogo(kind: current.kind, size: 14)
                    Text(current.kind == .other ? (current.incoming?.mailProtocol.displayName ?? "Mail") + " account" : "\(current.kind.displayName) account")
                        .font(.pm(12))
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.top, 4)
                OutlinePillButton(title: "Account settings") {
                    dismiss()
                    app.sheet = .accountSettings(current.id)
                }
                .padding(.top, 14)
            }
            // From All Inboxes, the account whose folders show is one to switch to as well.
            let showsAll = app.module == .mail && app.allInboxes.isShowing
            let others = app.accounts.accounts.filter { showsAll || $0.id != app.accounts.currentID }
            VStack(spacing: 0) {
                if app.allInboxes.isAvailable, !showsAll {
                    MenuRow(symbol: "tray.full", title: "All Inboxes") {
                        dismiss()
                        app.show(.mail)
                        app.allInboxes.show()
                    }
                }
                ForEach(others) { account in
                    AccountRow(account: account, unread: app.sync?.unread(for: account.id) ?? 0) {
                        dismiss()
                        app.switchAccount(to: account.id)
                    }
                }
                MenuRow(symbol: "person.badge.plus", title: "Add another account") {
                    dismiss()
                    app.sheet = .addAccount(nil)
                }
            }
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.divider.opacity(0.7)))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 18)
        }
        .padding(18)
        .frame(width: 380)
    }
}

private struct AccountRow: View {
    let account: Account
    var unread = 0
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                AccountAvatar(account: account, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(account.name.isEmpty ? account.email : account.name).font(.pm(13, .medium)).foregroundStyle(Theme.textPrimary)
                    Text(account.email).font(.pm(12)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if unread > 0 {
                    Text(unread > 999 ? "999+" : "\(unread)").font(.pm(12, .semibold)).foregroundStyle(Theme.textSecondary)
                        .accessibilityLabel("\(unread) unread")
                }
                ProviderLogo(kind: account.kind, size: 16)
            }
            .padding(.horizontal, 18)
            .frame(height: 54)
            .background(hovering ? Theme.hover : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Switch to \(account.email)")
    }
}

/// A row of the menu that does something, with its symbol on a tile as wide as an account's picture.
private struct MenuRow: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                IconTile(symbol: symbol, palette: .blue, size: 32)
                Text(title).font(.pm(13, .medium)).foregroundStyle(Theme.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 18)
            .frame(height: 50)
            .background(hovering ? Theme.hover : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Who the account is: its picture, address and kind.
struct AccountHeader: View {
    let account: Account

    var body: some View {
        HStack(spacing: 14) {
            AccountAvatar(account: account, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(account.email).font(.system(size: 16, weight: .semibold, design: .rounded))
                HStack(spacing: 5) {
                    ProviderLogo(kind: account.kind, size: 13)
                    Text(account.kind == .other ? "Mail account" : "\(account.kind.displayName) account").font(.pm(12)).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
}

/// An account's own settings: the name on sent mail, the signature, its servers, signing in again and removing it.
/// The account menu's sheet and Settings ▸ Accounts both show these.
struct AccountSettingsSections: View {
    let app: AppModel
    @Binding var account: Account
    /// Runs before leaving for the sign-in sheet or removing the account (the sheet closes itself).
    var beforeLeaving: () -> Void = {}

    var body: some View {
        Section("Sending") {
            TextField("Name on sent mail", text: $account.name)
            let session = app.accounts.session(for: account.id)
            SignatureEditor(account: account, syncsWithServer: session?.services.mail.capabilities.syncsSignature == true) { html, plain in
                account.signatureHTML = html
                account.signature = plain
            }
            // A new editor when another account shows, or when the signature changed on the server.
            .id("\(account.id)-\(session?.signatureRevision ?? 0)")
        }
        .task(id: account.id) { await app.accounts.refreshSignature(of: account.id) }
        if let incoming = account.incoming {
            Section("Servers") {
                LabeledContent("Incoming (\(incoming.mailProtocol.displayName))", value: "\(incoming.host):\(incoming.port), \(incoming.security.displayName)")
                if let outgoing = account.outgoing {
                    LabeledContent("Outgoing (SMTP)", value: "\(outgoing.host):\(outgoing.port), \(outgoing.security.displayName)")
                }
                if let calendar = account.calendarServer { LabeledContent("Calendar", value: calendar.host ?? calendar.absoluteString) }
                if let contacts = account.contactsServer { LabeledContent("Contacts", value: contacts.host ?? contacts.absoluteString) }
            }
            if incoming.mailProtocol == .pop3 {
                Section {
                    // Never is kept as no choice at all, so picking it back doesn't count as a change of server.
                    Picker("Remove messages from the server", selection: Binding(
                        get: { account.incoming?.removeFromServer ?? .never },
                        set: { account.incoming?.removeFromServer = $0 == .never ? nil : $0 })) {
                        ForEach(RemoveFromServer.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                } footer: {
                    Text("A message removed from the server stays in PMail, but other devices can’t download it anymore.")
                        .font(.pm(11.5)).foregroundStyle(.secondary)
                }
            }
        }
        Section {
            Button("Sign In Again…") {
                beforeLeaving()
                (NSApp.delegate as? AppDelegate)?.showMainWindow(nil)
                app.sheet = .addAccount(account.kind)
            }
            Button("Remove This Account…", role: .destructive) { confirmRemove() }
        }
    }

    private func confirmRemove() {
        let alert = NSAlert()
        alert.messageText = "Remove \(account.email) from PMail?"
        alert.informativeText = "Its mail, calendars and contacts stay on the server; PMail just stops showing them and forgets its password or sign-in."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        beforeLeaving()
        app.removeAccount(account.id)
    }
}

/// An account's settings, from the account menu: the name on sent mail, the signature, its servers, signing in again
/// and removing it.
struct AccountSettingsView: View {
    let app: AppModel
    @State var account: Account
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                AccountHeader(account: account)
                Spacer()
                IconButton(symbol: "xmark", help: "Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(20)
            Form {
                AccountSettingsSections(app: app, account: $account) { dismiss() }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                PawButton("Save", look: .blue, compact: true) {
                    app.accounts.update(account)
                    app.show("Account settings saved.")
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(20)
        }
        .frame(width: 560, height: account.incoming == nil ? 480 : 600)
        .background(Theme.surface)
    }
}
