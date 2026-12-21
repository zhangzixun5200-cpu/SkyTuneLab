//
//  Models.swift
//  SkyTuneLab
//
//  曲谱数据模型（纯逻辑，不依赖 UIKit / 游戏）
//

import Foundation

/// 单个音符
struct Note: Decodable, Equatable, Hashable {
    var pitch: Int       // MIDI 音高 0–127
    var tick: Int        // 起始 tick
    var duration: Int    // 持续 tick
    var velocity: Int    // 力度 1–127

    init(pitch: Int, tick: Int, duration: Int, velocity: Int = 90) {
        self.pitch = pitch
        self.tick = tick
        self.duration = duration
        self.velocity = velocity
    }

    private enum CodingKeys: String, CodingKey { case pitch, tick, duration, velocity }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pitch = try c.decode(Int.self, forKey: .pitch)
        tick = try c.decode(Int.self, forKey: .tick)
        duration = try c.decode(Int.self, forKey: .duration)
        velocity = try c.decodeIfPresent(Int.self, forKey: .velocity) ?? 90
    }
}

/// 曲谱
struct Score: Decodable, Equatable {
    var title: String
    var ppq: Int
    var tempo: Int
    var instrument: String
    var notes: [Note]

    init(title: String, ppq: Int = 480, tempo: Int = 120, instrument: String = "piano", notes: [Note]) {
        self.title = title
        self.ppq = ppq
        self.tempo = tempo
        self.instrument = instrument
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey { case title, ppq, tempo, instrument, notes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "未命名"
        ppq = try c.decodeIfPresent(Int.self, forKey: .ppq) ?? 480
        tempo = try c.decodeIfPresent(Int.self, forKey: .tempo) ?? 120
        instrument = try c.decodeIfPresent(String.self, forKey: .instrument) ?? "piano"
        notes = try c.decode([Note].self, forKey: .notes)
    }

    var totalTicks: Int {
        notes.map { $0.tick + $0.duration }.max() ?? 0
    }

    var sortedNotes: [Note] {
        notes.sorted { ($0.tick, $0.pitch) < ($1.tick, $1.pitch) }
    }

    /// tick → 秒（受 tempo 与 speed 影响）
    func seconds(forTicks ticks: Int, speed: Double = 1.0) -> Double {
        guard ppq > 0, tempo > 0, speed > 0 else { return 0 }
        let beatsPerSecond = Double(tempo) / 60.0 * speed
        return (Double(ticks) / Double(ppq)) / beatsPerSecond
    }

    /// 内置示例：小星星（14 音符，120BPM，理论 8.0s）
    static func sampleTwinkle() -> Score {
        let pitches = [60, 60, 67, 67, 69, 69, 67, 65, 65, 64, 64, 62, 62, 60]
        let ticks    = [0, 480, 960, 1440, 1920, 2400, 2880, 3840, 4320, 4800, 5280, 5760, 6240, 6720]
        var ns: [Note] = []
        for (i, t) in ticks.enumerated() {
            let dur = (t == 2880 || t == 6720) ? 960 : 480
            ns.append(Note(pitch: pitches[i], tick: t, duration: dur, velocity: 90))
        }
        return Score(title: "小星星（内置）", ppq: 480, tempo: 120, instrument: "piano", notes: ns)
    }
}
