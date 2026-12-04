import AppKit
import SwiftUI
import SSHConfigKit

/// Visual language shared with DockUnstick: indigo brand colour, one warm yellow
/// accent, compact GroupBox cards and label/value rows.
extension Color {
    /// #4F46E5
    static let brand = Color(red: 0x4F / 255, green: 0x46 / 255, blue: 0xE5 / 255)
    static let brandLight = Color(red: 0x67 / 255, green: 0x77 / 255, blue: 0xF4 / 255)
    static let brandDark = Color(red: 0x27 / 255, green: 0x37 / 255, blue: 0x85 / 255)
    /// Warm yellow used for "special" things: wildcard hosts, highlights.
    static let accentYellow = Color(red: 0xFF / 255, green: 0xC8 / 255, blue: 0x6B / 255)
    /// Page background: white in light mode, like System Settings.
    static let page = Color(nsColor: .controlBackgroundColor)
    /// Fill for grouped cards sitting on `page`.
    static let cardFill = Color.primary.opacity(0.04)
}

/// The kind-specific rounded icon used in the sidebar and headers.
struct BlockIcon: View {
    let block: ConfigBlock
    var size: CGFloat = 26

    var body: some View {
        IconTile(symbol: symbol, style: style, size: size)
    }

    private var symbol: String {
        switch block.kind {
        case .preamble: "globe"
        case .match: "line.3.horizontal.decrease"
        case .host: block.isWildcard ? "asterisk" : "server.rack"
        }
    }

    private var style: IconTile.Style {
        switch block.kind {
        case .preamble: .neutral
        case .match: .yellow
        case .host: block.isWildcard ? .yellow : .brand
        }
    }
}

struct IconTile: View {
    enum Style { case brand, yellow, neutral }

    let symbol: String
    var style: Style = .brand
    var size: CGFloat = 26

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(fill)
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
            )
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(foreground)
            )
            .frame(width: size, height: size)
            .shadow(color: shadow, radius: size * 0.08, y: size * 0.04)
    }

    private var fill: LinearGradient {
        let colors: [Color] = switch style {
        case .brand: [.brandLight, .brand]
        case .yellow: [Color(red: 1, green: 0.85, blue: 0.5), .accentYellow]
        case .neutral: [Color(white: 0.62), Color(white: 0.48)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var foreground: Color {
        style == .yellow ? Color(red: 0.42, green: 0.27, blue: 0.0) : .white
    }

    private var shadow: Color {
        switch style {
        case .brand: .brand.opacity(0.25)
        case .yellow: .orange.opacity(0.2)
        case .neutral: .black.opacity(0.12)
        }
    }
}

/// A label on the left (fixed width) and an editor on the right.
struct FieldRow<Content: View>: View {
    let label: String
    var help: String?
    @ViewBuilder let content: Content

    init(_ label: String, help: String? = nil, @ViewBuilder content: () -> Content) {
        self.label = label
        self.help = help
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .frame(width: 104, alignment: .leading)
                .help(help ?? "")
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A titled group on a light rounded fill, like System Settings sections.
struct Card<Content: View, Accessory: View>: View {
    let title: String
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder accessory: () -> Accessory = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.callout.weight(.semibold))
                Spacer()
                accessory
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 10) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color.cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

struct Warning: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Small rounded tag, e.g. the file a host lives in.
struct Chip: View {
    let text: String
    var systemImage: String?
    var color: Color = .secondary

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.12), in: Capsule())
    }
}

extension ConfigBlock {
    var displayTitle: String {
        switch kind {
        case .preamble: "全局设置"
        case .host: headerValue.isEmpty ? "（未命名）" : headerValue
        case .match: "Match " + headerValue
        }
    }

    /// `user@hostname:port`, or nil if none of those are set.
    var connectionSummary: String? {
        var s = firstValue(for: "HostName") ?? ""
        if let user = firstValue(for: "User") { s = s.isEmpty ? user : "\(user)@\(s)" }
        if let port = firstValue(for: "Port"), port != "22" { s += ":\(port)" }
        return s.isEmpty ? nil : s
    }
}
