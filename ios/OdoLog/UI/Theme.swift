import SwiftUI

/// Visual language: true-black canvas, charcoal cards, thin oversized numerals,
/// lime accent with coral for stop/danger.
enum Theme {
    static let background = Color.black
    static let card = Color(white: 0.09)
    static let cardRaised = Color(white: 0.13)
    static let stroke = Color.white.opacity(0.07)
    static let lime = Color(red: 0.722, green: 0.945, blue: 0.545)
    static let coral = Color(red: 0.95, green: 0.55, blue: 0.51)
    static let amber = Color(red: 0.98, green: 0.78, blue: 0.40)
    static let secondaryText = Color.white.opacity(0.5)
    static let tertiaryText = Color.white.opacity(0.32)
    static let radius: CGFloat = 22
}

extension Font {
    /// Big thin hero numerals, e.g. "74%".
    static func hero(_ size: CGFloat = 72) -> Font { .system(size: size, weight: .thin, design: .default) }
    static func metric(_ size: CGFloat = 22) -> Font { .system(size: size, weight: .medium, design: .rounded).monospacedDigit() }
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16
    var raised = false
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(raised ? Theme.cardRaised : Theme.card, in: .rect(cornerRadius: Theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.stroke))
    }
}

extension View {
    func card(padding: CGFloat = 16, raised: Bool = false) -> some View {
        modifier(CardBackground(padding: padding, raised: raised))
    }
}

/// Grey greeting line over a bold white line, as in the design reference.
struct TwoToneTitle: View {
    let muted: String
    let bold: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(muted).foregroundStyle(Theme.secondaryText)
            Text(bold).foregroundStyle(.white).fontWeight(.medium)
        }
        .font(.system(size: 30, weight: .regular))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionHeader: View {
    let title: String
    var action: (title: String, run: () -> Void)?
    var body: some View {
        HStack {
            Text(title).font(.headline).foregroundStyle(.white)
            Spacer()
            if let action {
                Button(action.title, action: action.run).font(.subheadline).foregroundStyle(Theme.lime)
            }
        }
        .padding(.top, 8)
    }
}

/// Small stat block: caption on top, value below.
struct StatTile: View {
    let caption: String
    let value: String
    var unit: String?
    var tint: Color = .white
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption).font(.caption).foregroundStyle(Theme.secondaryText)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.metric(20)).foregroundStyle(tint)
                if let unit { Text(unit).font(.caption).foregroundStyle(Theme.secondaryText) }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
        .card(padding: 12, raised: true)
    }
}

/// Circular icon button like the back/search buttons in the reference.
struct CircleIconButton: View {
    let systemImage: String
    var tint: Color = .white
    var fill: Color = Theme.cardRaised
    var size: CGFloat = 40
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(fill, in: .circle)
        }
        .buttonStyle(.plain)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(Theme.lime)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .card()
    }
}

// MARK: - Formatting

enum Fmt {
    static func inr(_ v: Double?, decimals: Int = 0) -> String {
        guard let v else { return "—" }
        return "₹" + v.formatted(.number.precision(.fractionLength(decimals)).locale(Locale(identifier: "en_IN")))
    }
    static func num(_ v: Double?, decimals: Int = 1) -> String {
        guard let v else { return "—" }
        return v.formatted(.number.precision(.fractionLength(decimals)).locale(Locale(identifier: "en_IN")))
    }
    static func km(_ v: Double?) -> String {
        guard let v else { return "—" }
        return num(v, decimals: 0) + " km"
    }
    static func day(_ iso: String?) -> String {
        guard let d = ISODate.date(iso) else { return "—" }
        if Calendar.current.isDate(d, equalTo: .now, toGranularity: .year) {
            return d.formatted(.dateTime.day().month(.abbreviated))
        }
        return d.formatted(.dateTime.day().month(.abbreviated).year())
    }
}
