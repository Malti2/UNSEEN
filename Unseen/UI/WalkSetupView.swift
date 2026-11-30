import SwiftUI
import MapKit
import AVFoundation

/// zeit einstellen, runde generieren, auf der karte anschauen, los
struct WalkSetupView: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss

    @AppStorage("walkMinutes") private var minutes = 20
    @AppStorage("walkGuidance") private var guidanceRaw = WalkGuidance.both.rawValue
    @State private var simulate = false
    @State private var music = false
    @State private var route: WalkRoute?
    @State private var planning = false
    @State private var errorText: String?
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    private var guidance: WalkGuidance { WalkGuidance(rawValue: guidanceRaw) ?? .both }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    map
                        .frame(height: 320)
                        .clipShape(.rect(cornerRadius: 28))
                        .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.12)))

                    if let r = route {
                        GlassEffectContainer(spacing: 8) {
                            HStack(spacing: 8) {
                                stat("\(km(r.distance)) km", "point.topleft.down.to.point.bottomright.curvepath")
                                stat("\(Int(r.minutes.rounded())) min", "clock")
                                stat("\(r.turnCount) Abzweige", "arrow.triangle.turn.up.right.diamond")
                            }
                        }
                    }

                    Card {
                        Stepper("Dauer: \(minutes) min", value: $minutes, in: 10...120, step: 5)
                        Picker("Führung", selection: $guidanceRaw) {
                            ForEach(WalkGuidance.allCases) { g in Text(g.label).tag(g.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        .tint(.mint)
                        Text(guidance.explanation)
                            .font(.footnote).foregroundStyle(.secondary)
                        Toggle("Eigene Musik nebenbei", isOn: $music)
                            .font(.callout)
                            .tint(.mint)
                        if music {
                            Text("UNSEEN mischt sich über deine Musik. Die AirPod-Tasten steuern dann die Musik – Restzeit per Doppelklopfen, Pause über den Screen.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Toggle("Simulation (Runde virtuell ablaufen)", isOn: $simulate)
                            .font(.callout)
                            .tint(.mint)
                    }

                    if let e = errorText {
                        Text(e).font(.callout).foregroundStyle(.orange)
                    }
                    if app.location.currentCoordinate == nil {
                        Text("Warte auf deinen Standort …")
                            .font(.callout).foregroundStyle(.secondary)
                    }

                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            BigButton(title: planning ? "Plane …" : (route == nil ? "Runde erstellen" : "Neue Runde"),
                                      systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                      style: route == nil ? .primary : .secondary) {
                                plan()
                            }
                            .disabled(planning || app.location.currentCoordinate == nil)
    
                            if route != nil {
                                BigButton(title: "Los", systemImage: "figure.walk") { go() }
                            }
                        }
                    }

                    Text("Halte beim Tippen auf „Los“ das iPhone vor dich und schau geradeaus, dann richtet sich der Klang direkt aus. Danach ab in die Tasche. Abzweigungen spürst du auch: rechts = zweimal kurz, links = einmal kräftig. AirPod 1× = Restzeit, 3× = Pause.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Spazieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
            }
            .onAppear {
                app.location.start()
                // läuft schon musik? dann gleich vorschlagen
                music = AVAudioSession.sharedInstance().isOtherAudioPlaying
            }
            .onDisappear {
                if app.pendingWalk == nil && app.session == nil { app.location.stop() }
            }
            .onChange(of: minutes) { route = nil }
        }
    }

    private func stat(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .glassEffect(.regular, in: .capsule)
    }

    private var map: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            UserAnnotation()
            if let r = route {
                MapPolyline(coordinates: r.coordinates)
                    .stroke(Color.mint, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                Marker("Start", systemImage: "flag.fill", coordinate: r.start)
                    .tint(.mint)
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
    }

    private func plan() {
        guard let start = app.location.currentCoordinate else { return }
        planning = true
        errorText = nil
        let mins = Double(minutes)
        Task {
            do {
                let r = try await WalkPlanner.plan(from: start, minutes: mins)
                route = r
                camera = .automatic
            } catch {
                errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            planning = false
        }
    }

    private func go() {
        guard let r = route else { return }
        app.pendingWalk = WalkConfig(route: r, guidance: guidance, simulate: simulate, music: music)
        dismiss()
    }

    private func km(_ m: Double) -> String {
        String(format: "%.1f", m / 1000).replacingOccurrences(of: ".", with: ",")
    }
}
