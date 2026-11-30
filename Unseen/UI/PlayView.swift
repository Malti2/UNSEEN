import SwiftUI

/// läuft während des spiels. kurz draufschauen, dann ab in die tasche
struct PlayView: View {
    @ObservedObject var session: GameSession
    @EnvironmentObject var app: AppModel
    @State private var holding = false

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 18) {
                topBar
                Spacer(minLength: 0)
                PulseOrb(icon: icon, active: !session.paused)
                    .frame(width: 168, height: 168)
                Text(session.paused ? "Pausiert" : "Jetzt ab in die Tasche")
                    .font(.title3.weight(.semibold))
                Text("Der Bildschirm geht aus, sobald er verdeckt ist. Gespielt wird mit den AirPods.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Spacer(minLength: 0)
                hud
                controls
                endButton
            }
            .padding(16)
        }
        .statusBarHidden()
    }

    private var icon: String {
        switch session.kind {
        case .listen: return "ear"
        case .hunt: return "dot.radiowaves.left.and.right"
        case .walk: return "figure.walk"
        }
    }

    private var topBar: some View {
        HStack {
            Text(session.title.uppercased())
                .font(.system(size: 24, weight: .black, design: .rounded))
                .tracking(4)
            Spacer()
            Pill(text: session.paused ? "PAUSE" : "LÄUFT", tint: session.paused ? .orange : .mint)
        }
    }

    private var hud: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(session.hud.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(.footnote, design: .monospaced))
                    .lineLimit(2)
            }
            if !session.lastInput.isEmpty {
                Text("letzte Eingabe: \(session.lastInput)")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private var controls: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    pad("Aktion", "hand.tap") { session.handle(.tap) }
                    pad("Ausrichten", "scope") { session.handle(.doubleTap) }
                    pad(session.paused ? "Weiter" : "Pause", session.paused ? "play.fill" : "pause.fill") { session.handle(.tripleTap) }
                }
                if session.kind == .walk && session.simulate {
                    HStack(spacing: 10) {
                        pad(session.simWalking ? "Stehen" : "Gehen", session.simWalking ? "figure.stand" : "figure.walk") { session.toggleSimWalk() }
                        pad(session.simDrift ? "Zum Weg" : "Abweichen", "arrow.turn.up.right") { session.toggleSimDrift() }
                        pad(session.simReverse ? "Vorwärts" : "Umdrehen", "arrow.uturn.backward") { session.toggleSimReverse() }
                    }
                }
                if session.kind == .hunt {
                    HStack(spacing: 10) {
                        if session.simulate {
                            pad(session.simWalking ? "Stehen" : "Gehen", session.simWalking ? "figure.stand" : "figure.walk") { session.toggleSimWalk() }
                        }
                        pad("Neu verteilen", "arrow.triangle.2.circlepath") { session.respawn() }
                    }
                }
            }
        }
    }

    // lang drücken zum beenden, damit's in der tasche nicht aus versehen passiert
    private var endButton: some View {
        Label(holding ? "Loslassen bricht ab" : "Gedrückt halten zum Beenden", systemImage: "xmark")
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .glassEffect(holding ? Glass.regular.tint(.red.opacity(0.7)).interactive() : Glass.regular.interactive(), in: .capsule)
            .animation(.smooth, value: holding)
            .onLongPressGesture(minimumDuration: 0.9, perform: {
                app.endGame()
            }, onPressingChanged: { holding = $0 })
            .accessibilityLabel("Spiel beenden")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { app.endGame() }
    }

    private func pad(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 58)
        }
        .buttonStyle(.glass)
    }
}

/// atmende glas-kugel in der mitte
struct PulseOrb: View {
    var icon: String
    var active: Bool
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [.mint.opacity(active ? 0.45 : 0.12), .clear], center: .center, startRadius: 4, endRadius: 90))
                .scaleEffect(pulse ? 1.12 : 0.92)
                .blur(radius: 8)
            Image(systemName: icon)
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(active ? Color.mint : Color.secondary)
                .frame(width: 128, height: 128)
                .glassEffect(.regular.tint(.mint.opacity(active ? 0.15 : 0)), in: .circle)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}
