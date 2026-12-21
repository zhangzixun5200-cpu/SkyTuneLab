//
//  PlaybackEngine.swift
//  SkyTuneLab
//
//  演奏调度引擎（与越狱版同算法）：
//  CADisplayLink + 绝对时间戳补偿；支持 开始/暂停(续播)/停止/速度调节；
//  自测（dry-run）只计时不发声，输出延迟报告。
//

import Foundation
import UIKit
import QuartzCore
import Combine

enum PlayState: Equatable {
    case idle, playing, paused, finished
}

struct SelfTestReport: Identifiable {
    let id = UUID()
    let isPad: Bool
    let device: String
    let system: String
    let scoreTitle: String
    let noteCount: Int
    let events: Int
    let avgLateMs: Double
    let maxLateMs: Double
    let actualSeconds: Double
    let theorySeconds: Double

    var text: String {
        let dev = "\(device)（\(isPad ? "iPad" : "iPhone")）"
        return """
        设备：\(dev)
        iOS：\(system)

        曲目：\(scoreTitle)（\(noteCount) 音符）
        时序事件：\(events)
        平均触发延迟：\(String(format: "%.1f", avgLateMs)) ms
        最大触发延迟：\(String(format: "%.1f", maxLateMs)) ms
        实际耗时：\(String(format: "%.2f", actualSeconds)) s
        理论耗时：\(String(format: "%.2f", theorySeconds)) s

        判定：最大延迟 ≤ 1 帧（≈16.7ms）为正常。
        """
    }
}

final class PlaybackEngine: NSObject, ObservableObject {

    @Published var state: PlayState = .idle
    @Published var progress: Double = 0
    @Published var currentTick: Int = 0
    @Published var activePitches: Set<Int> = []
    @Published var speed: Double = 1.0
    @Published var score: Score?
    @Published var report: SelfTestReport?
    @Published var message: String?
    @Published var isDryRun: Bool = false

    private let synth = ToneSynth()
    private var displayLink: CADisplayLink?
    private var sortedNotes: [Note] = []
    private var noteIndex = 0
    private var songTime: Double = 0
    private var lastRealTime: CFTimeInterval = 0
    private var activeOffTime: [Int: Double] = [:]
    private var samples: [(pitch: Int, isOn: Bool, late: Double)] = []
    private var testStart: CFTimeInterval = 0

    override init() {
        super.init()
        synth.start()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(willResign),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        displayLink?.invalidate()
    }

    @objc private func willResign() {
        if state == .playing {
            pause()
            message = "已暂停（应用切换），点继续可续播。"
        }
    }

    // MARK: - 载入与控制

    func load(_ s: Score) {
        stopInternal()
        state = .idle
        score = s
        sortedNotes = s.sortedNotes
        progress = 0
        currentTick = 0
        activePitches.removeAll()
        report = nil
        message = "已载入《\(s.title)》，\(s.notes.count) 个音符。"
    }

    func togglePlay() {
        switch state {
        case .playing: pause()
        case .paused: resume()
        case .idle, .finished: start(dryRun: false)
        }
    }

    func start(dryRun: Bool) {
        guard let score = score, !score.notes.isEmpty else {
            message = "请先载入曲谱。"
            return
        }
        stopInternal()
        isDryRun = dryRun
        sortedNotes = score.sortedNotes
        noteIndex = 0
        songTime = 0
        progress = 0
        currentTick = 0
        activePitches.removeAll()
        activeOffTime.removeAll()
        samples.removeAll()
        report = nil
        testStart = CACurrentMediaTime()
        lastRealTime = CACurrentMediaTime()
        if dryRun { synth.allNotesOff() }
        state = .playing
        startDisplayLink()
        message = dryRun ? "自测中（不发声、不接触游戏，只测时序）…" : nil
    }

    func pause() {
        guard state == .playing else { return }
        releaseAll()
        stopDisplayLink()
        state = .paused
    }

    func resume() {
        guard state == .paused else { return }
        lastRealTime = CACurrentMediaTime()
        state = .playing
        startDisplayLink()
    }

    func stop() {
        stopInternal()
        state = .idle
        progress = 0
        currentTick = 0
        activePitches.removeAll()
        message = nil
    }

    func selfTest() {
        guard score != nil else { message = "请先载入曲谱。"; return }
        speed = 1.0
        start(dryRun: true)
    }

    func setSpeed(_ v: Double) {
        let clamped = min(max(v, 0.25), 4.0)
        if abs(clamped - speed) < 0.001 { return }
        lastRealTime = CACurrentMediaTime()
        speed = clamped
    }

    func totalDuration() -> Double {
        guard let score = score else { return 0 }
        return score.seconds(forTicks: score.totalTicks, speed: speed)
    }

    // MARK: - 定时循环

    private func startDisplayLink() {
        stopDisplayLink()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFramesPerSecond = 60
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard state == .playing, let score = score else { return }
        let now = CACurrentMediaTime()
        let delta = (now - lastRealTime) * speed
        lastRealTime = now
        songTime += delta

        // songTime 是"曲谱时间(score-seconds)"，与速度无关；速度只影响 songTime 推进快慢
        // 1) 到点的 note-on
        while noteIndex < sortedNotes.count {
            let note = sortedNotes[noteIndex]
            let onTime = score.seconds(forTicks: note.tick, speed: 1.0)
            if onTime > songTime { break }
            samples.append((note.pitch, true, songTime - onTime))
            if let cutOff = activeOffTime[note.pitch] {
                samples.append((note.pitch, false, songTime - cutOff))
                noteOff(note.pitch)
            }
            noteOn(note.pitch, velocity: note.velocity)
            let offTime = score.seconds(forTicks: note.tick + max(note.duration, 1), speed: 1.0)
            activeOffTime[note.pitch] = offTime
            noteIndex += 1
        }

        // 2) 到点的 note-off
        for (pitch, off) in Array(activeOffTime) {
            if off <= songTime {
                samples.append((pitch, false, songTime - off))
                noteOff(pitch)
            }
        }

        // 3) 进度（songTime 与 totalScore 都是曲谱时间单位）
        let totalScore = score.seconds(forTicks: score.totalTicks, speed: 1.0)
        progress = totalScore > 0 ? min(songTime / totalScore, 1) : 0
        currentTick = Int(songTime * Double(score.tempo) / 60.0 * Double(score.ppq))

        // 4) 结束
        if noteIndex >= sortedNotes.count && activeOffTime.isEmpty && songTime >= totalScore {
            finish(dryRun: isDryRun)
        }
    }

    private func finish(dryRun: Bool) {
        stopDisplayLink()
        state = .finished
        progress = 1.0
        if dryRun {
            let actual = CACurrentMediaTime() - testStart
            let avg = samples.isEmpty ? 0 : (samples.map { $0.late }.reduce(0, +) / Double(samples.count)) * 1000
            let mx = (samples.map { $0.late }.max() ?? 0) * 1000
            report = SelfTestReport(
                isPad: UIDevice.current.userInterfaceIdiom == .pad,
                device: UIDevice.current.model,
                system: UIDevice.current.systemVersion,
                scoreTitle: score?.title ?? "-",
                noteCount: score?.notes.count ?? 0,
                events: samples.count,
                avgLateMs: avg,
                maxLateMs: mx,
                actualSeconds: actual,
                theorySeconds: totalDuration()
            )
            message = "自测完成，已生成报告。"
        } else {
            message = "演奏完成。"
        }
        samples.removeAll()
    }

    // MARK: - 音符事件

    private func noteOn(_ pitch: Int, velocity: Int) {
        activePitches.insert(pitch)
        if !isDryRun { synth.noteOn(pitch: pitch, velocity: velocity) }
    }

    private func noteOff(_ pitch: Int) {
        activeOffTime.removeValue(forKey: pitch)
        activePitches.remove(pitch)
        if !isDryRun { synth.noteOff(pitch: pitch) }
    }

    private func releaseAll() {
        activeOffTime.removeAll()
        activePitches.removeAll()
        if !isDryRun { synth.allNotesOff() }
    }

    private func stopInternal() {
        stopDisplayLink()
        activeOffTime.removeAll()
        activePitches.removeAll()
        synth.allNotesOff()
    }
}
