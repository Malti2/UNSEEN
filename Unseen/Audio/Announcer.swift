import Foundation
import AVFoundation

/// sprachansagen (deutsch). duckt die spielwelt während gesprochen wird
final class Announcer: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private let voice = AVSpeechSynthesisVoice(language: "de-DE")
    weak var audio: SpatialAudioEngine?

    var isSpeaking: Bool { synth.isSpeaking }

    override init() {
        super.init()
        synth.delegate = self
    }

    func say(_ text: String, interrupt: Bool = false) {
        if interrupt, synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = 0.52
        u.preUtteranceDelay = 0.05
        synth.speak(u)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        audio?.duck(false)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        audio?.duck(true)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        if !synthesizer.isSpeaking { audio?.duck(false) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        if !synthesizer.isSpeaking { audio?.duck(false) }
    }
}
