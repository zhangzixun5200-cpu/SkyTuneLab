//
//  ToneSynth.swift
//  SkyTuneLab
//
//  轻量合成器：用 AVAudioEngine + AVAudioSourceNode 合成正弦波，
//  让"演奏"可听（只发声，不接触《光·遇》）。
//

import AVFoundation
import Foundation

final class ToneSynth {

    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var sampleRate: Double = 44100
    private var source: AVAudioSourceNode?

    private struct Voice {
        var pitch: Int = -1
        var freq: Double = 0
        var phase: Double = 0
        var amp: Float = 0
        var target: Float = 0
        var on: Bool = false
    }
    private var voices = [Voice](repeating: Voice(), count: 32)

    init() {
        let hwRate = engine.outputNode.inputFormat(forBus: 0).sampleRate
        sampleRate = hwRate > 0 ? hwRate : 44100
        // 用标准浮点格式，避免硬件格式异常导致 connect 失败
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)
            ?? AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let node = AVAudioSourceNode(format: fmt) { [weak self] _, _, frameCount, abl -> OSStatus in
            guard let self = self else { return noErr }
            let list = UnsafeMutableAudioBufferListPointer(abl)
            self.render(abl: list, frames: Int(frameCount))
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: fmt)
        source = node
    }

    func start() {
        if !engine.isRunning {
            do { try engine.start() } catch { print("[ToneSynth] start failed: \(error)") }
        }
    }

    func noteOn(pitch: Int, velocity: Int) {
        lock.lock(); defer { lock.unlock() }
        var idx = 0
        if let free = voices.firstIndex(where: { !$0.on && $0.amp < 0.001 }) {
            idx = free
        } else if let any = voices.firstIndex(where: { !$0.on }) {
            idx = any
        }
        var v = Voice()
        v.pitch = pitch
        v.freq = 440.0 * pow(2.0, Double(pitch - 69) / 12.0)
        v.phase = 0
        v.amp = 0
        v.target = Float(max(1, min(127, velocity))) / 127.0 * 0.5
        v.on = true
        voices[idx] = v
    }

    func noteOff(pitch: Int) {
        lock.lock(); defer { lock.unlock() }
        for i in 0..<voices.count where voices[i].on && voices[i].pitch == pitch {
            voices[i].on = false
            voices[i].target = 0
        }
    }

    func allNotesOff() {
        lock.lock(); defer { lock.unlock() }
        for i in 0..<voices.count {
            voices[i].on = false
            voices[i].target = 0
        }
    }

    private func render(abl: UnsafeMutableAudioBufferListPointer, frames: Int) {
        var out = [Float](repeating: 0, count: frames)
        lock.lock()
        for vi in 0..<voices.count {
            var v = voices[vi]
            if v.amp < 0.0001 && v.target < 0.0001 { voices[vi] = v; continue }
            for i in 0..<frames {
                v.phase += 2.0 * Double.pi * v.freq / sampleRate
                if v.phase > 2.0 * Double.pi { v.phase -= 2.0 * Double.pi }
                v.amp += (v.target - v.amp) * 0.005
                out[i] += Float(sin(v.phase)) * v.amp * 0.25
            }
            if !v.on && v.amp < 0.0005 { v.amp = 0; v.target = 0 }
            voices[vi] = v
        }
        lock.unlock()

        for b in 0..<abl.count {
            guard let m = abl[b].mData else { continue }
            let ptr = m.assumingMemoryBound(to: Float.self)
            let n = min(frames, Int(abl[b].mDataByteSize) / MemoryLayout<Float>.size)
            for i in 0..<n { ptr[i] = out[i] }
        }
    }
}
