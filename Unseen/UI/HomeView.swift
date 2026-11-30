import SwiftUI
import CoreMotion
import CoreLocation

struct HomeView: View {
    @EnvironmentObject var app: AppModel
    @State private var simulate = false
    @State private var showSettings = false
    @State private var showCalibration = false
    @State private var showWalk = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    StatusCard()
                    walkCard
                    sectionTitle("Arcade")
                    listenCard
                    huntCard
                    controlsCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Einstellungen")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView(settings: app.settings) }
            .sheet(isPresented: $showCalibration) { CalibrationView().environmentObject(app) }
            .sheet(isPresented: $showWalk, onDismiss: { app.launchPendingWalk() }) {
                WalkSetupView().environmentObject(app)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("UNSEEN")
                .font(.system(size: 46, weight: .black, design: .rounded))
                .tracking(8)
                .foregroundStyle(
                    LinearGradient(colors: [.white, .mint.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            Text("iPhone in die Tasche, AirPods rein.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.caption.weight(.bold))
            .tracking(2)
            .foregroundStyle(.secondary)
            .padding(.top, 8)
            .padding(.leading, 4)
    }

    private var walkCard: some View {
        Card {
            HStack {
                Label("Spazieren", systemImage: "figure.walk.motion")
                    .font(.title2.bold())
                Spacer()
                Pill(text: "NEU", tint: .mint)
            }
            Text("Zeit einstellen, UNSEEN baut dir eine Runde ab hier und wieder zurück. Geführt per Stimme oder mit weichen Klängen aus der richtigen Richtung.")
                .font(.callout).foregroundStyle(.secondary)
            BigButton(title: "Runde planen", systemImage: "map") { showWalk = true }
        }
    }

    private var listenCard: some View {
        Card {
            Label("Lauschen", systemImage: "ear")
                .font(.title3.bold())
            Text("Drinnen, im Stehen oder Sitzen. Dreh den Kopf zum Irrlicht und drück. Schatten vorbeiziehen lassen.")
                .font(.callout).foregroundStyle(.secondary)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    BigButton(title: "Start", systemImage: "play.fill") { app.startGame(.listen, simulate: false) }
                    BigButton(title: app.testRunning ? "Test läuft" : "Richtungstest", systemImage: "arrow.left.and.right", style: .secondary) {
                        app.runDirectionTest()
                    }
                    .disabled(app.testRunning)
                }
            }
            if app.testRunning {
                Label("Das Irrlicht steht jetzt rechts von dir. Dreh den Kopf nach rechts – es sollte nach vorne wandern. Wandert es nach hinten: Einstellungen › Richtung umkehren.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.mint)
                    .transition(.opacity)
            }
        }
    }

    private var huntCard: some View {
        Card {
            Label("Echo-Jagd", systemImage: "dot.radiowaves.left.and.right")
                .font(.title3.bold())
            Text("Draußen. Fünf Echos klingen 25–60 m um dich, hingehen sammelt sie ein. Offene Fläche, keine Straße.")
                .font(.callout).foregroundStyle(.secondary)
            Toggle("Simulation (ohne GPS)", isOn: $simulate)
                .font(.callout)
                .tint(.mint)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    BigButton(title: "Start", systemImage: "play.fill") { app.startGame(.hunt, simulate: simulate) }
                    BigButton(title: app.compassCalibrated ? "Ausgerichtet" : "Kompass", systemImage: "location.north.line", style: .secondary) {
                        showCalibration = true
                    }
                }
            }
        }
    }

    private var controlsCard: some View {
        Card {
            Label("Steuerung in der Tasche", systemImage: "airpodspro")
                .font(.headline)
            VStack(alignment: .leading, spacing: 8) {
                ControlRow(key: "AirPod 1×", value: "Aktion / Status")
                ControlRow(key: "AirPod 2×", value: "Ausrichten")
                ControlRow(key: "AirPod 3×", value: "Pause")
                ControlRow(key: "2× aufs iPhone klopfen", value: "Aktion (im Stehen)")
            }
            Text("Der Bildschirm geht in der Tasche aus, die App läuft weiter. Falls „Stereo räumlich“ im Kontrollzentrum an ist: für UNSEEN ausschalten.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct StatusCard: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        Card {
            HStack(alignment: .center, spacing: 16) {
                HeadingDial(degrees: app.headingDeg, live: app.headFresh)
                    .frame(width: 68, height: 68)
                VStack(alignment: .leading, spacing: 10) {
                    StatusRow(ok: app.headFresh, title: "Head-Tracking", detail: headDetail)
                    StatusRow(ok: app.location.isAuthorized, title: "Standort", detail: locationDetail)
                }
            }
        }
    }

    private var headDetail: String {
        if !app.head.isAvailable { return "nicht verfügbar auf diesem Gerät" }
        switch app.head.authorization {
        case .denied, .restricted: return "Zugriff verweigert (Einstellungen › Datenschutz › Bewegung)"
        default: break
        }
        if app.headFresh { return "live · \(Int(app.headingDeg))°" }
        return "AirPods rein, kurz Kopf bewegen"
    }

    private var locationDetail: String {
        switch app.location.authorization {
        case .notDetermined: return "wird beim ersten Rausgehen abgefragt"
        case .denied, .restricted: return "verweigert – nur Lauschen & Simulation"
        default:
            if let a = app.location.lastAccuracy { return "erlaubt · ±\(Int(a)) m" }
            return "erlaubt"
        }
    }
}
