//
//  ExperienceNarrator.swift
//  SSC27
//
//  Created by Ulisses Bonfim on 14/12/26.
//

import AVFoundation

@MainActor
final class ExperienceNarrator: NSObject, AVSpeechSynthesizerDelegate {
    
    private let synthesizer = AVSpeechSynthesizer()

    private var activeUtterances: Set<ObjectIdentifier> = []
    private var onCaptionChange: ((String) -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }
    
    func speak(
        _ blocks: [String],
        onCaptionChange: @escaping (String) -> Void
    ) {
        stop()
        self.onCaptionChange = onCaptionChange

        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "pt-BR" }

        let preferredVoice =
            voices.first { $0.quality == .premium }
            ?? voices.first { $0.quality == .enhanced }
            ?? AVSpeechSynthesisVoice(language: "pt-BR")

        guard let voice = preferredVoice else {
            print("Brazilian Portuguese voice is unavailable.")
            return
        }

        print(
            "Narration voice:",
            voice.name,
            "quality:",
            voice.quality.rawValue
        )

        for block in blocks {
            let utterance = AVSpeechUtterance(string: block)
            utterance.voice = voice
            utterance.rate = 0.43
            utterance.postUtteranceDelay = 0.35

            activeUtterances.insert(ObjectIdentifier(utterance))
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        activeUtterances.removeAll()
        onCaptionChange?("")
        onCaptionChange = nil

        synthesizer.stopSpeaking(at: .immediate)
    }
    
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didStart utterance: AVSpeechUtterance
    ) {
        let identifier = ObjectIdentifier(utterance)
        let text = utterance.speechString

        Task { @MainActor [weak self] in
            guard let self,
                  self.activeUtterances.contains(identifier) else {
                return
            }

            self.onCaptionChange?(text)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let identifier = ObjectIdentifier(utterance)

        Task { @MainActor [weak self] in
            guard let self,
                  self.activeUtterances.remove(identifier) != nil else {
                return
            }

            if self.activeUtterances.isEmpty {
                self.onCaptionChange?("")
                self.onCaptionChange = nil
            }
        }
    }
}
