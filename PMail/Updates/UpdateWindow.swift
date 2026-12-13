import AppKit
import PuggleUpdate
import SwiftUI

/// What the splash screen shows, and then, while PMail updates itself, the update's progress.
@Observable
final class UpdateWindowModel {
    enum Stage: Equatable {
        /// The logo, while PMail opens.
        case splash
        /// Downloading the new version: `received` of `total` bytes.
        case downloading
        /// macOS's installer is putting it in place (after asking for an administrator's password).
        case installing
        /// Opening the new version.
        case restarting
    }

    var stage: Stage = .splash
    var version = ""
    var received: Int64 = 0
    var total: Int64 = 0
    /// The installer has started (the password was given): `installFraction` and `phase` come from it.
    var installStarted = false
    var installFraction: Double = 0
    var phase = ""
    var canCancel = false
    var onCancel: () -> Void = {}
}

/// The splash screen: a borderless window with PMail's pug and name, in the middle of the screen while PMail opens. When
/// PMail updates itself as it opens, the same window says so and shows the download's and then the installation's
/// progress. It's always dark: the pug on its disc, on Mail's deep blue.
final class UpdateWindowController: NSWindowController {
    let model = UpdateWindowModel()
    static let size = NSSize(width: 380, height: 380)
    static let cornerRadius: CGFloat = 18
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init() {
        let window = SplashWindow(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.isExcludedFromWindowsMenu = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.level = .floating
        let host = NSHostingView(rootView: UpdateView(model: model))
        host.wantsLayer = true
        host.layer?.cornerRadius = Self.cornerRadius
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        window.contentView = host
        super.init(window: window)
        // Above PMail's other windows while it's in front, but not over other apps' when it isn't.
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated { window?.level = .normal }
        })
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated { window?.level = .floating }
        })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func present() {
        guard let window else { return }
        if !window.isVisible { window.center() }
        window.alphaValue = 1
        window.orderFrontRegardless()
        window.makeKey()
        DispatchQueue.main.async { window.invalidateShadow() }
    }

    func fadeOut(then completion: @escaping @MainActor () -> Void) {
        guard let window, window.isVisible else {
            completion()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            window.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                window.orderOut(nil)
                completion()
            }
        })
    }
}

/// A borderless window that can still take clicks on its Cancel button.
private final class SplashWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

struct UpdateView: View {
    let model: UpdateWindowModel

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ProcessInfo.processInfo.processName
    }

    private var isSplash: Bool { model.stage == .splash }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UpdateWindowController.cornerRadius, style: .continuous)
        VStack(spacing: 0) {
            PugDisc(size: isSplash ? 200 : 140, busy: !isSplash)
            if isSplash {
                Text(appName)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.onBackdrop)
                    .padding(.top, 10)
                Text(AboutView.version)
                    .font(.pm(12))
                    .foregroundStyle(Theme.onBackdropSecondary)
                    .padding(.top, 2)
            } else {
                progress
                    .padding(.top, 14)
            }
        }
        .padding(.horizontal, 36)
        .frame(width: UpdateWindowController.size.width, height: UpdateWindowController.size.height)
        .background { SceneBackdrop(.mail) }
        // A fine edge, so the window stands out from a dark desktop as well as a light one.
        .overlay(shape.strokeBorder(.white.opacity(0.16)))
        .clipShape(shape)
        .onBackdrop()
        .animation(.easeInOut(duration: 0.25), value: model.stage)
    }

    /// The download's or the installation's progress: a light blue bar and white words.
    private var progress: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(appName) is Updating")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.onBackdrop)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 14)
            ProgressView(value: fraction)
                .progressViewStyle(UpdateBarStyle())
                .accessibilityLabel(caption)
            HStack(alignment: .firstTextBaseline) {
                Text(caption)
                    .font(.pm(12, .medium))
                    .foregroundStyle(Theme.onBackdrop)
                    .monospacedDigit()
                Spacer(minLength: 8)
                if model.canCancel {
                    Button("Cancel") { model.onCancel() }
                        .buttonStyle(PillButtonStyle(compact: true))
                        .keyboardShortcut(.cancelAction)
                }
            }
            .frame(height: 30)
            .padding(.top, 6)
            Text(detail)
                .font(.pm(11))
                .foregroundStyle(Theme.onBackdropSecondary)
                .lineLimit(2, reservesSpace: true)
                .padding(.top, 2)
        }
    }

    /// The bar: the download, then the installation.
    private var fraction: Double {
        switch model.stage {
        case .splash: 0
        case .downloading: model.total > 0 ? min(1, Double(model.received) / Double(model.total)) : 0
        case .installing: model.installStarted ? model.installFraction : 0
        case .restarting: 1
        }
    }

    private var caption: String {
        switch model.stage {
        case .splash:
            ""
        case .downloading:
            model.total > 0
                ? "Downloading… \(Self.bytes(model.received)) of \(Self.bytes(model.total))"
                : "Downloading…"
        case .installing:
            "Updating…"
        case .restarting:
            "Opening \(appName) \(model.version)…"
        }
    }

    private var detail: String {
        switch model.stage {
        case .splash, .restarting: ""
        case .downloading: "Version \(model.version)"
        case .installing: model.installStarted ? model.phase : "macOS asks for an administrator’s password to install version \(model.version)."
        }
    }

    private static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }
}

/// The update's bar: PMail's light blue on a frosted track, whether or not the window is the one in use. The bar stands
/// out from its track at 3.5:1 or better, and from the deep blue at 5:1 or better.
private struct UpdateBarStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(Theme.onBackdropAccent)
                    .frame(width: proxy.size.width * min(max(configuration.fractionCompleted ?? 0, 0), 1))
            }
        }
        .frame(height: 6)
    }
}

/// The banner across the top of the window's content column when there's a newer version, as TidyPaws' and HealthyPaws'
/// are: a card on the backdrop with Update (which installs it or, for a copy from the App Store, opens its page there)
/// and a way to dismiss it. It draws its own backdrop under the card, Mail's unless it's given the part's, so it reads
/// the same wherever it's put: white words on it read at 6.4:1 or better.
struct UpdateBannerView: View {
    let banner: UpdateBanner
    var backdrop = Backdrop.mail

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ProcessInfo.processInfo.processName
    }

    var body: some View {
        if let update = banner.visibleUpdate {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            let colors = backdrop.colors
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.onBackdrop)
                    .accessibilityHidden(true)
                Text(update.isFromAppStore
                     ? "A new version of \(appName) (\(update.version.description)) is available on the App Store."
                     : "A new version of \(appName) (\(update.version.description)) is available.")
                    .font(.pm(13, .medium))
                    .foregroundStyle(Theme.onBackdrop)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button("Update") { UpdateController.shared.installFromBanner() }
                    .buttonStyle(PillButtonStyle(prominent: true, compact: true))
                    .help(update.isFromAppStore ? "Open \(appName) in the App Store" : "Download and install version \(update.version.description)")
                IconButton(symbol: "xmark", help: "Dismiss", size: 26, iconSize: 11, tint: Theme.onBackdrop) { banner.isDismissed = true }
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .padding(.vertical, 8)
            .background {
                shape.fill(LinearGradient(colors: [colors.top, colors.bottom], startPoint: .leading, endPoint: .trailing))
                shape.fill(Theme.cardFill)
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.06)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            .onBackdrop()
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .accessibilityElement(children: .contain)
        }
    }
}
