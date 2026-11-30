import SwiftUI

// gemeinsame bausteine, alles auf liquid glass (iOS 26)

/// dunkler hintergrund mit weichen farbflecken, damit das glas was zum brechen hat
struct AppBackground: View {
    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.62, 0.42], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: [
                .black, Color(red: 0.02, green: 0.09, blue: 0.10), .black,
                Color(red: 0.02, green: 0.20, blue: 0.18), Color(red: 0.06, green: 0.07, blue: 0.18), Color(red: 0.01, green: 0.03, blue: 0.06),
                .black, Color(red: 0.07, green: 0.04, blue: 0.13), .black,
            ]
        )
        .ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

struct BigButton: View {
    enum Style { case primary, secondary }
    var title: String
    var systemImage: String
    var style: Style = .primary
    var action: () -> Void

    var body: some View {
        let label = Label(title, systemImage: systemImage)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 34)
        if style == .primary {
            Button(action: action) { label.foregroundStyle(.black) }
                .buttonStyle(.glassProminent)
                .tint(.mint)
                .controlSize(.large)
        } else {
            Button(action: action) { label }
                .buttonStyle(.glass)
                .controlSize(.large)
        }
    }
}

struct StatusRow: View {
    var ok: Bool
    var title: String
    var detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(ok ? Color.mint : Color.orange)
                .frame(width: 8, height: 8)
                .shadow(color: ok ? .mint : .orange, radius: 4)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ControlRow: View {
    var key: String
    var value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).font(.callout.weight(.semibold))
            Spacer(minLength: 8)
            Text(value).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}

struct HeadingDial: View {
    var degrees: Double
    var live: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                .padding(6)
            Text("N")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .offset(y: -25)
            Image(systemName: "arrowtriangle.up.fill")
                .font(.system(size: 18))
                .foregroundStyle(live ? Color.mint : Color.gray)
                .shadow(color: live ? .mint.opacity(0.8) : .clear, radius: 6)
                .offset(y: -10)
                .rotationEffect(.degrees(degrees))
                .animation(.smooth(duration: 0.15), value: degrees)
        }
        .glassEffect(.regular, in: .circle)
        .accessibilityLabel(live ? "Kopfrichtung \(Int(degrees)) Grad" : "kein Head-Tracking")
    }
}

/// kleine glas-kapsel für status
struct Pill: View {
    var text: String
    var tint: Color
    var body: some View {
        Text(text)
            .font(.caption.weight(.bold))
            .tracking(1.2)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassEffect(.regular.tint(tint.opacity(0.55)), in: .capsule)
    }
}
