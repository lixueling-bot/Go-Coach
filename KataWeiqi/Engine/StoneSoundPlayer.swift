import AVFoundation
import UIKit

/// 程序化生成榧木棋盘清脆落子声与 iPhone 触感反馈（零外部音频素材依赖）
final class StoneSoundPlayer {
    static let shared = StoneSoundPlayer()

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var stoneBuffer: AVAudioPCMBuffer?
    private var isEngineReady = false
    private let impactLight = UIImpactFeedbackGenerator(style: .medium)
    private let impactSoft = UIImpactFeedbackGenerator(style: .light)

    var soundEnabled: Bool = true
    var hapticsEnabled: Bool = true

    private init() {
        setupAudio()
    }

    private func setupAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        let sampleRate: Double = 44100
        let duration: Double = 0.065
        let frameCount = AVAudioFrameCount(sampleRate * duration)

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return
        }

        buffer.frameLength = frameCount
        if let samples = buffer.floatChannelData?[0] {
            // 合成云子/蛤碁石落在榧木棋盘上的短促木质共振“嗒”声
            for i in 0..<Int(frameCount) {
                let t = Double(i) / sampleRate
                let attack = min(1.0, t / 0.0012)
                let decayWood = exp(-t * 95.0)
                let decayClick = exp(-t * 320.0)
                let woodResonance = sin(2.0 * .pi * 420.0 * t) * 0.45
                    + sin(2.0 * .pi * 890.0 * t) * 0.25
                let stoneClick = sin(2.0 * .pi * 2450.0 * t) * 0.30
                let sample = attack * (woodResonance * decayWood + stoneClick * decayClick)
                samples[i] = Float(sample * 0.65)
            }
        }

        stoneBuffer = buffer
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
            isEngineReady = true
        } catch {
            isEngineReady = false
        }
    }

    func playStonePlace(isCapture: Bool = false) {
        if hapticsEnabled {
            DispatchQueue.main.async {
                if isCapture {
                    self.impactLight.impactOccurred(intensity: 1.0)
                } else {
                    self.impactSoft.impactOccurred(intensity: 0.75)
                }
            }
        }

        guard soundEnabled, isEngineReady, let buffer = stoneBuffer else { return }
        if !engine.isRunning {
            try? engine.start()
        }
        playerNode.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !playerNode.isPlaying {
            playerNode.play()
        }
    }
}
