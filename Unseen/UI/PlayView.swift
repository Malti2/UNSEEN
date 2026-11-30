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
                if let w = session.walkState {
                    WalkDashboard(state: w, paused: session.paused)
                    Spacer(minLength: 0)
                    DisclosureGroup("Details") { hudLines }
                        .font(.caption)
                        .tint(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .glassEffect(.regular, in: .rect(cornerRadius: 18))
                } else {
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
                }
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
            if session.musicMode {
                Image(systemName: "music.note")
                    .font(.caption.weight(.bold))
                    .padding(8)
                    .glassEffect(.regular, in: .circle)
                    .accessibilityLabel("Musik läuft mit")
            }
            Pill(text: session.paused ? "PAUSE" : "LÄUFT", tint: session.paused ? .orange : .mint)
        }
    }

    private var hud: some View {
        hudLines
            .padding(16)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private var hudLines: some View {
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

/// live-ansicht beim spazieren: fortschrittsring, nächste abbiegung, zahlen
struct WalkDashboard: View {
    var state: WalkState
    var paused: Bool

    var body: some View {
        VStack(spacing: 16) {
            ring
            turnCard
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    stat(km(state.walked), "km gelaufen")
                    stat(clock(state.elapsed), "Zeit")
                    stat(km(state.total), "km Runde")
                }
            }
        }
    }

    private var accent: Color {
        switch state.status {
        case .offRoute, .wrongWay: return .orange
        case .finished: return .mint
        default: return paused ? .gray : .mint
        }
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: 12)
            Circle()
                .trim(from: 0, to: max(0.005, state.progress))
                .stroke(accent.gradient, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: accent.opacity(0.6), radius: 8)
                .animation(.smooth(duration: 0.6), value: state.progress)
            VStack(spacing: 2) {
                if state.status == .finished {
                    Image(systemName: "checkmark")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(.mint)
                    Text("geschafft").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("\(state.remainingMinutes)")
                        .font(.system(size: 50, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                        .animation(.smooth, value: state.remainingMinutes)
                    Text(paused ? "pausiert" : "min übrig").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 170, height: 170)
        .padding(12)
        .glassEffect(.regular, in: .circle)
    }

    private var turnCard: some View {
        HStack(spacing: 14) {
            Image(systemName: turnIcon)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 48, height: 48)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                Text(turnTitle).font(.headline)
                Text(turnSubtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular.tint(state.status == .offRoute || state.status == .wrongWay ? Color.orange.opacity(0.25) : .clear), in: .rect(cornerRadius: 24))
        .animation(.smooth, value: state.status)
    }

    private var turnIcon: String {
        switch state.status {
        case .waitingGPS: return "location.slash"
        case .offRoute: return "exclamationmark.triangle"
        case .wrongWay: return "arrow.uturn.backward"
        case .finished: return "flag.checkered"
        case .onRoute:
            guard state.nextTurnText != nil, state.nextTurnDistance < 250 else { return "arrow.up" }
            let a = Geo.deg(abs(state.nextTurnDelta))
            let r = state.nextTurnDelta > 0
            if a < 70 { return r ? "arrow.up.right" : "arrow.up.left" }
            if a < 140 { return r ? "arrow.turn.up.right" : "arrow.turn.up.left" }
            return r ? "arrow.uturn.right" : "arrow.uturn.left"
        }
    }

    private var turnTitle: String {
        switch state.status {
        case .waitingGPS: return "Suche GPS"
        case .offRoute: return "Vom Weg ab"
        case .wrongWay: return "Falsche Richtung"
        case .finished: return "Zurück am Start"
        case .onRoute:
            guard state.nextTurnText != nil, state.nextTurnDistance < 250 else { return "Geradeaus" }
            return "In \(Int((state.nextTurnDistance / 10).rounded() * 10)) m"
        }
    }

    private var turnSubtitle: String {
        switch state.status {
        case .waitingGPS: return "kurz unter freien Himmel"
        case .offRoute: return "\(Int(state.offDistance)) m daneben – folg dem dumpfen Ton"
        case .wrongWay: return "der Weg liegt hinter dir"
        case .finished: return "\(km(state.total)) km in \(clock(state.elapsed))"
        case .onRoute:
            guard let t = state.nextTurnText, state.nextTurnDistance < 250 else { return "folg dem Klang" }
            return t.prefix(1).uppercased() + t.dropFirst()
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 60)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }

    private func km(_ m: Double) -> String {
        String(format: "%.1f", m / 1000).replacingOccurrences(of: ".", with: ",")
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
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
