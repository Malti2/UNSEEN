import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Richtung umkehren", isOn: $settings.invertYaw)
                } header: {
                    Text("Head-Tracking")
                } footer: {
                    Text("Nur einschalten, wenn beim Richtungstest das Irrlicht beim Rechtsdrehen nach hinten statt nach vorne wandert.")
                }

                Section("Steuerung") {
                    Toggle("Doppelklopfen aufs iPhone", isOn: $settings.knockEnabled)
                    VStack(alignment: .leading) {
                        Text("Klopf-Empfindlichkeit")
                        Slider(value: $settings.knockSensitivity, in: 0...1)
                    }
                    .disabled(!settings.knockEnabled)
                    Toggle("Haptik", isOn: $settings.haptics)
                }

                Section {
                    Toggle("Hilfs-Ticker beim Zielen", isOn: $settings.helperTicks)
                    Toggle("Atmosphäre (leiser Wind)", isOn: $settings.ambience)
                    VStack(alignment: .leading) {
                        Text("Lautstärke-Limit \(Int(settings.volumeLimit * 100)) %")
                        Slider(value: $settings.volumeLimit, in: 0.2...1)
                    }
                } header: {
                    Text("Audio")
                } footer: {
                    Text("Draußen: Transparenzmodus der AirPods an, Lautstärke so, dass du Verkehr und Menschen hörst.")
                }

                Section {
                    Toggle("Blickrichtung am GPS-Kurs nachziehen", isOn: $settings.courseCorrection)
                } header: {
                    Text("Echo-Jagd")
                } footer: {
                    Text("Gleicht Drift der AirPods langsam aus. Annahme: beim Gehen schaust du im Schnitt nach vorn.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .tint(.mint)
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
        }
    }
}

/// kopf-frame an den kompass hängen: iphone flach vor sich, oberkante nach vorn, geradeaus schauen
struct CalibrationView: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(systemName: "iphone.gen3")
                    .font(.system(size: 56, weight: .light))
                    .rotationEffect(.degrees(-(Geo.deg(app.location.phoneHeading ?? 0))))
                    .foregroundStyle(.mint)
                    .frame(width: 140, height: 140)
                    .glassEffect(.regular, in: .circle)
                Text(headingText)
                    .font(.system(.title, design: .monospaced).bold())
                Text("Halte das iPhone flach vor dir, Oberkante zeigt nach vorn. Schau mit dem Kopf in dieselbe Richtung, dann tippen.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                if failed {
                    Text(app.headFresh ? "Noch kein Kompasswert – kurz warten oder das iPhone in einer 8 bewegen." : "Kein Head-Tracking – AirPods rein und Kopf kurz bewegen.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
                BigButton(title: "Jetzt ausrichten", systemImage: "location.north.line.fill") {
                    if app.calibrateWithCompass() { dismiss() } else { failed = true }
                }
                Spacer()
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .navigationTitle("Kompass-Ausrichtung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
            }
            .onAppear { app.location.start() }
            .onDisappear { if app.session == nil { app.location.stop() } }
        }
    }

    private var headingText: String {
        guard let h = app.location.phoneHeading else { return "–––°" }
        return "\(Int(Geo.deg(h).rounded()))°"
    }
}
