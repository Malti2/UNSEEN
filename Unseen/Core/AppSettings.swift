import Foundation
import Combine

final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    /// falls links/rechts beim kopfdrehen vertauscht wirkt
    @Published var invertYaw: Bool { didSet { d.set(invertYaw, forKey: "invertYaw") } }
    @Published var knockEnabled: Bool { didSet { d.set(knockEnabled, forKey: "knockEnabled") } }
    /// 0 = stumpf, 1 = sehr empfindlich
    @Published var knockSensitivity: Double { didSet { d.set(knockSensitivity, forKey: "knockSensitivity") } }
    /// geigerzähler-ticks wenn man nah dran ist
    @Published var helperTicks: Bool { didSet { d.set(helperTicks, forKey: "helperTicks") } }
    @Published var ambience: Bool { didSet { d.set(ambience, forKey: "ambience") } }
    /// blickrichtung langsam am gps-kurs nachziehen
    @Published var courseCorrection: Bool { didSet { d.set(courseCorrection, forKey: "courseCorrection") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    /// master-limit 0.2 ... 1
    @Published var volumeLimit: Double { didSet { d.set(volumeLimit, forKey: "volumeLimit") } }

    var knockThreshold: Double { 2.4 - knockSensitivity * 1.8 }   // 0.6 ... 2.4 g

    init() {
        d.register(defaults: [
            "invertYaw": false,
            "knockEnabled": true,
            "knockSensitivity": 0.5,
            "helperTicks": true,
            "ambience": true,
            "courseCorrection": true,
            "haptics": true,
            "volumeLimit": 0.8,
        ])
        invertYaw = d.bool(forKey: "invertYaw")
        knockEnabled = d.bool(forKey: "knockEnabled")
        knockSensitivity = d.double(forKey: "knockSensitivity")
        helperTicks = d.bool(forKey: "helperTicks")
        ambience = d.bool(forKey: "ambience")
        courseCorrection = d.bool(forKey: "courseCorrection")
        haptics = d.bool(forKey: "haptics")
        volumeLimit = d.double(forKey: "volumeLimit")
    }
}
