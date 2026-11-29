import SwiftUI
import CoreMotion
import CoreLocation

struct HomeView: View {
    @EnvironmentObject var app: AppModel
    @State private var simulate = false
    @State private var showSettings = false
    @State private var showCalibration = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    StatusCard()
                    listenCard
                    huntCard
                    controlsCard
                }
                .padding(16)
            }
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        .accessibilityLabel("Einstellungen")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView(settings: app.settings) }
            .sheet(isPresented: $showCalibration) { CalibrationView().environmentObject(app) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("UNSEEN")
                .font(.system(size: 44, weight: .black, design: .rounded))
                .tracking(6)
            Text("Audio-AR Prototyp · iPhone in die Tasche, AirPods rein.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    private var listenCard: some View {
        Card {
            Label("Lauschen", systemImage: "ear")
                .font(.title3.bold())
            Text("Drinnen, im Stehen oder Sitzen. Ein Irrlicht schwirrt um dich – dreh den Kopf, bis es genau vorne klingt, dann drücken. Schatten (tiefes Fauchen) vorbeiziehen lassen.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                BigButton(title: "Start", systemImage: "play.fill") { app.startGame(.listen, simulate: false) }
                BigButton(title: app.testRunning ? "Test läuft …" : "Richtungstest", systemImage: "arrow.left.and.right", style: .secondary) {
                    app.runDirectionTest()
                }
                .disabled(app.testRunning)
            }
        }
    }

    private var huntCard: some View {
        Card {
            Label("Echo-Jagd", systemImage: "figure.walk")
                .font(.title3.bold())
            Text("Draußen, gehend. Fünf Echos klingen 25–60 m um dich. Hingehen = einsammeln. Such dir eine offene Fläche (Park, Wiese), keine Straße.")
                .font(.callout).foregroundStyle(.secondary)
            Toggle("Simulation (ohne GPS, zum Testen drinnen)", isOn: $simulate)
                .font(.callout)
            HStack {
                BigButton(title: "Start", systemImage: "play.fill") { app.startGame(.hunt, simulate: simulate) }
                BigButton(title: app.compassCalibrated ? "Ausgerichtet" : "Kompass", systemImage: "location.north.line", style: .secondary) {
                    showCalibration = true
                }
            }
            Text(app.compassCalibrated
                 ? "Kopf ist am Kompass ausgerichtet."
                 : "Optional: vorher per Kompass ausrichten. Sonst richtet sich das Spiel beim Geradeausgehen selbst aus.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var controlsCard: some View {
        Card {
            Label("Steuerung in der Tasche", systemImage: "airpodspro")
                .font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                ControlRow(key: "AirPod 1× drücken", value: "Aktion / Sonar / weiter")
                ControlRow(key: "AirPod 2× drücken", value: "Ausrichten / Zentrieren")
                ControlRow(key: "AirPod 3× drücken", value: "Pause")
                ControlRow(key: "2× aufs iPhone klopfen", value: "Aktion (nur im Stehen)")
            }
            Text("Bildschirm geht in der Tasche automatisch aus (Näherungssensor), die App bleibt aktiv. Falls „Stereo räumlich“ im Kontrollzentrum an ist: für diese App ausschalten.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: status

struct StatusCard: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        Card {
            HStack(alignment: .center, spacing: 16) {
                HeadingDial(degrees: app.headingDeg, live: app.headFresh)
                    .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 8) {
                    StatusRow(ok: app.headFresh, title: "Head-Tracking", detail: headDetail)
                    StatusRow(ok: app.location.isAuthorized, title: "Standort", detail: locationDetail)
                }
            }
        }
    }

    private var headDetail: String {
        if !app.head.isAvailable { return "nicht verfügbar auf diesem Gerät" }
        switch app.head.authorization {
        case .denied, .restricted: return "Bewegungszugriff verweigert (Einstellungen › Datenschutz › Bewegung)"
        default: break
        }
        if app.headFresh { return "live · \(Int(app.headingDeg))°" }
        return "AirPods (Pro/3/Max) rein, kurz Kopf bewegen"
    }

    private var locationDetail: String {
        switch app.location.authorization {
        case .notDetermined: return "wird bei Echo-Jagd abgefragt"
        case .denied, .restricted: return "verweigert – nur Lauschen & Simulation"
        default:
            if let a = app.location.lastAccuracy { return "erlaubt · ±\(Int(a)) m" }
            return "erlaubt"
        }
    }
}

struct HeadingDial: View {
    var degrees: Double
    var live: Bool

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.15), lineWidth: 2)
            Text("N").font(.caption2.bold()).foregroundStyle(.secondary).offset(y: -28)
            Image(systemName: "arrowtriangle.up.fill")
                .font(.system(size: 22))
                .foregroundStyle(live ? Color.mint : Color.gray)
                .offset(y: -12)
                .rotationEffect(.degrees(degrees))
                .animation(.linear(duration: 0.1), value: degrees)
        }
        .accessibilityLabel(live ? "Kopfrichtung \(Int(degrees)) Grad" : "kein Head-Tracking")
    }
}

// MARK: bausteine

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.06)))
    }
}

struct StatusRow: View {
    var ok: Bool
    var title: String
    var detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(ok ? Color.mint : Color.orange).frame(width: 9, height: 9).padding(.top, 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.bold())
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
            Text(key).font(.callout.bold())
            Spacer(minLength: 8)
            Text(value).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }
}

struct BigButton: View {
    enum Style { case primary, secondary }
    var title: String
    var systemImage: String
    var style: Style = .primary
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(style == .primary ? Color.black : Color.white)
                .background(RoundedRectangle(cornerRadius: 14).fill(style == .primary ? Color.mint : Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}
