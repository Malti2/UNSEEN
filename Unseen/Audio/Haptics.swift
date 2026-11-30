import UIKit

/// taptic-vokabular laut spec: tick = navigation, success = treffer, warning = zustand, error = schaden.
/// geht nur solange die app aktiv ist (pocket-modus mit näherungssensor hält sie aktiv).
@MainActor
enum Haptics {
    static var enabled = true

    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let notifier = UINotificationFeedbackGenerator()

    static func prepare() {
        rigid.prepare()
        notifier.prepare()
    }

    static func tick(_ intensity: Double = 0.5) {
        guard enabled else { return }
        rigid.impactOccurred(intensity: CGFloat(Geo.clamp(intensity, 0.05, 1)))
    }

    /// abbiegung fühlbar machen: rechts = zwei kurze, links = ein kräftiger
    static func turn(right: Bool) {
        guard enabled else { return }
        if right {
            rigid.impactOccurred(intensity: 0.7)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 160_000_000)
                rigid.impactOccurred(intensity: 0.7)
            }
        } else {
            rigid.impactOccurred(intensity: 1.0)
        }
    }

    static func success() {
        guard enabled else { return }
        notifier.notificationOccurred(.success)
    }

    static func warning() {
        guard enabled else { return }
        notifier.notificationOccurred(.warning)
    }

    static func error() {
        guard enabled else { return }
        notifier.notificationOccurred(.error)
    }
}
