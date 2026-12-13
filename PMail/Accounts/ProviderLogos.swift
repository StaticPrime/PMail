import PMailKit
import SwiftUI

/// Each provider's mark, for choosing an account kind: the multicolored G, the four squares, the cloud, and an
/// envelope for every other mail service.
struct ProviderLogo: View {
    let kind: AccountKind
    var size: CGFloat = 40

    var body: some View {
        switch kind {
        case .google: GoogleMark().frame(width: size, height: size)
        case .microsoft: MicrosoftMark().frame(width: size * 0.9, height: size * 0.9).frame(width: size, height: size)
        case .icloud:
            Image(systemName: "icloud.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(LinearGradient(colors: [Theme.hex(0x5AC8FA), Theme.hex(0x007AFF)], startPoint: .top, endPoint: .bottom))
                .frame(width: size, height: size * 0.75)
                .frame(width: size, height: size)
        case .other:
            Image(systemName: "envelope.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Theme.accent)
                .frame(width: size * 0.82, height: size * 0.62)
                .frame(width: size, height: size)
        }
    }
}

/// The four-colored G: a ring open at the upper right, with a bar into its middle.
private struct GoogleMark: View {
    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let stroke = side * 0.19
            let ring = side - stroke
            ZStack {
                arc(0.0, 0.125, Theme.hex(0x4285F4), ring: ring, stroke: stroke)
                arc(0.125, 0.375, Theme.hex(0x34A853), ring: ring, stroke: stroke)
                arc(0.375, 0.56, Theme.hex(0xFBBC05), ring: ring, stroke: stroke)
                arc(0.56, 0.875, Theme.hex(0xEA4335), ring: ring, stroke: stroke)
                Rectangle()
                    .fill(Theme.hex(0x4285F4))
                    .frame(width: side * 0.47, height: stroke)
                    .offset(x: side * 0.235, y: 0)
            }
            .frame(width: side, height: side)
        }
    }

    private func arc(_ from: CGFloat, _ to: CGFloat, _ color: Color, ring: CGFloat, stroke: CGFloat) -> some View {
        Circle()
            .trim(from: from, to: to)
            .stroke(color, style: StrokeStyle(lineWidth: stroke, lineCap: .butt))
            .frame(width: ring, height: ring)
    }
}

/// Four squares in a window: red, green, blue and yellow.
private struct MicrosoftMark: View {
    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let gap = side * 0.06
            let square = (side - gap) / 2
            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    Rectangle().fill(Theme.hex(0xF25022)).frame(width: square, height: square)
                    Rectangle().fill(Theme.hex(0x7FBA00)).frame(width: square, height: square)
                }
                HStack(spacing: gap) {
                    Rectangle().fill(Theme.hex(0x00A4EF)).frame(width: square, height: square)
                    Rectangle().fill(Theme.hex(0xFFB900)).frame(width: square, height: square)
                }
            }
        }
    }
}

/// A provider's mark on a white rounded square, as an app's icon sits, so its colours read on a light panel, a dark
/// one, or a backdrop.
struct ProviderBadge: View {
    let kind: AccountKind
    var size: CGFloat = 44

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        ProviderLogo(kind: kind, size: size * 0.6)
            // The envelope's blue as on a light panel (5.9:1 on the white).
            .environment(\.colorScheme, .light)
            .frame(width: size, height: size)
            .background(shape.fill(.white))
            .overlay(shape.strokeBorder(.black.opacity(0.1), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: size * 0.08, y: size * 0.04)
            .accessibilityHidden(true)
    }
}

/// The four ways to add an account, as cards with the provider's mark. On a backdrop (the welcome page) they're drawn
/// darker than the card they sit on, with white words.
struct ProviderGrid: View {
    let app: AppModel
    let choose: (AccountKind) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
            ForEach(AccountKind.allCases, id: \.self) { kind in
                ProviderTile(kind: kind, subtitle: subtitle(kind)) { choose(kind) }
            }
        }
    }

    private func subtitle(_ kind: AccountKind) -> String {
        switch kind {
        case .google, .microsoft: "Mail, calendar, contacts and \(kind == .google ? "Meet" : "Teams") meetings"
        case .icloud: "Mail, calendar, contacts and FaceTime links"
        case .other: "Any IMAP, POP and SMTP mail account"
        }
    }
}

private struct ProviderTile: View {
    let kind: AccountKind
    let subtitle: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isOnBackdrop) private var isOnBackdrop

    private var title: String { kind == .other ? "Other mail account" : kind.displayName }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: action) {
            HStack(spacing: 14) {
                ProviderBadge(kind: kind, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(isOnBackdrop ? Theme.onBackdrop : Theme.textPrimary)
                    Text(subtitle)
                        .font(.pm(12))
                        .foregroundStyle(isOnBackdrop ? Theme.onBackdropSecondary : Theme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isOnBackdrop ? Theme.onBackdropSecondary : Theme.textTertiary)
            }
            .padding(.horizontal, 16)
            .frame(height: 78)
            .background { background(shape) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
    }

    @ViewBuilder private func background(_ shape: RoundedRectangle) -> some View {
        if isOnBackdrop {
            // Darker than the card it's on, so white words on it read at 7.2:1 or better and its quieter words at 6:1,
            // on any backdrop even where the glow is brightest; frosted under the pointer, 5.9:1 and 5:1.
            shape.fill(.black.opacity(0.18))
            if hovering { shape.fill(.white.opacity(0.08)) }
            shape.strokeBorder(.white.opacity(hovering ? 0.3 : 0.18))
        } else {
            shape.fill(hovering ? Theme.hover : Theme.surfaceRaised)
            shape.strokeBorder(Theme.divider)
        }
    }
}
