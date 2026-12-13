import AppKit
import PMailKit
import SwiftUI

/// A button with a menu of times to come (for snoozing or scheduling) and "Pick date & time…".
struct LaterPicker<Label: View>: View {
    let help: String
    let heading: String
    let choices: () -> [LaterTimes.Choice]
    let pick: (Date) -> Void
    @ViewBuilder var label: () -> Label
    @State private var showsCustom = false
    @State private var custom = Date()

    var body: some View {
        Menu {
            Text(heading)
            ForEach(choices(), id: \.title) { choice in
                Button("\(choice.title)   \(AppClock.formatting.laterDate(choice.date))") { pick(choice.date) }
            }
            Divider()
            Button("Pick date & time…") {
                custom = Calendar.current.date(byAdding: .hour, value: 1, to: AppClock.now()) ?? AppClock.now()
                showsCustom = true
            }
        } label: {
            label()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help(help)
        .accessibilityLabel(help)
        .popover(isPresented: $showsCustom, arrowEdge: .bottom) {
            CustomTimePicker(title: heading, date: $custom) { date in
                showsCustom = false
                pick(date)
            } cancel: {
                showsCustom = false
            }
        }
    }
}

/// A calendar and a time, for a snooze or a scheduled message at a time of one's own, with Save as a blue paw button.
struct CustomTimePicker: View {
    let title: String
    @Binding var date: Date
    let save: (Date) -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            DatePicker("Date", selection: $date, in: AppClock.now()..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                PawButton("Save", look: .blue, compact: true) { save(date) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(date <= AppClock.now())
            }
            .padding(.top, 2)
        }
        .padding(18)
        .frame(width: 300)
    }
}

/// Send, as a compact blue paw button, with a menu at its end for sending later. While it's sending, the paw is a
/// spinner.
struct SplitSendButton: View {
    let isSending: Bool
    let send: () -> Void
    let schedule: (Date) -> Void

    /// How much of the button's end the menu takes.
    private static let menuWidth: CGFloat = 30

    var body: some View {
        Button(action: send) {
            // Room at the end for the menu, which sits over it.
            Text(isSending ? "Sending…" : "Send").padding(.trailing, Self.menuWidth + 1)
        }
        .buttonStyle(PawButtonStyle(look: .blue, busy: isSending, compact: true))
        .keyboardShortcut(.return, modifiers: .command)
        .help("Send (⌘Return)")
        .overlay(alignment: .trailing) {
            HStack(spacing: 0) {
                // White at 0.4 on the button's blue, to part Send from the menu.
                Rectangle().fill(.white.opacity(0.4)).frame(width: 1, height: 18)
                LaterPicker(help: "Schedule send", heading: "Schedule send", choices: { LaterTimes.scheduleSend(now: AppClock.now()) },
                            pick: schedule) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: Self.menuWidth, height: 34)
            }
            .padding(.trailing, 4)
        }
        .disabled(isSending)
    }
}

/// The note across the top of a panel while PMail can't reach the server: a `Banner`, as the panel's other notes are.
struct OfflineBanner: View {
    var body: some View {
        Banner(text: "You’re offline. New mail, sending and changes wait until PMail can reach the server.", symbol: "wifi.slash")
            .accessibilityElement(children: .combine)
    }
}
