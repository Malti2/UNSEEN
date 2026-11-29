import SwiftUI

/// läuft während des spiels. gedacht für: kurz draufschauen, dann ab in die tasche
struct PlayView: View {
    @ObservedObject var session: GameSession
    @EnvironmentObject var app: AppModel
    @State private var holdProgress = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(session.title.uppercased())
                        .font(.system(size: 28, weight: .black, design: .rounded))
                        .tracking(4)
                    Spacer()
                    Text(session.paused ? "PAUSE" : "LÄUFT")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(session.paused ? Color.orange : Color.mint))
                        .foregroundStyle(.black)
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(session.hud.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.system(.callout, design: .monospaced))
                    }
                    if !session.lastInput.isEmpty {
                        Text("letzte Eingabe: \(session.lastInput)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))

                Text("Jetzt ab in die Tasche. Der Bildschirm geht aus, sobald er verdeckt ist. Gespielt wird mit den AirPods.")
                    .font(.footnote).foregroundStyle(.secondary)

                Spacer()

                // test-buttons, simulieren die airpods-tasten
                HStack(spacing: 10) {
                    padButton("Aktion", "hand.tap") { session.handle(.tap) }
                    padButton("Ausrichten", "scope") { session.handle(.doubleTap) }
                    padButton(session.paused ? "Weiter" : "Pause", session.paused ? "play.fill" : "pause.fill") { session.handle(.tripleTap) }
                }

                if session.kind == .hunt {
                    HStack(spacing: 10) {
                        if session.simulate {
                            padButton(session.simWalking ? "Stehen" : "Gehen (Sim)", session.simWalking ? "figure.stand" : "figure.walk") {
                                session.toggleSimWalk()
                            }
                        }
                        padButton("Neu verteilen", "arrow.triangle.2.circlepath") { session.respawn() }
                    }
                }

                // lang drücken zum beenden, damit's in der tasche nicht aus versehen passiert
                Text("Gedrückt halten zum Beenden")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(RoundedRectangle(cornerRadius: 14).fill(holdProgress ? Color.red.opacity(0.7) : Color.white.opacity(0.1)))
                    .onLongPressGesture(minimumDuration: 0.9, perform: {
                        app.endGame()
                    }, onPressingChanged: { holdProgress = $0 })
                    .accessibilityLabel("Spiel beenden")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { app.endGame() }
            }
            .padding(16)
        }
        .statusBarHidden()
    }

    private func padButton(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(title).font(.caption.bold())
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}
