//
//  ScoreParser.swift
//  SkyTuneLab
//
//  曲谱解析：原生 JSON 与标准 MIDI(Type 0/1)
//

import Foundation

enum ScoreParseError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        }
    }
}

enum ScoreParser {

    static func parse(url: URL) throws -> Score {
        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.lowercased()
        if ext == "json" { return try parseJSON(data) }
        if ext == "mid" || ext == "midi" { return try parseMIDI(data) }
        throw ScoreParseError.message("不支持的曲谱格式：.\(ext)")
    }

    // MARK: - JSON

    static func parseJSON(_ data: Data) throws -> Score {
        do {
            return try JSONDecoder().decode(Score.self, from: data)
        } catch {
            throw ScoreParseError.message("曲谱 JSON 解析失败：\(error.localizedDescription)")
        }
    }

    // MARK: - MIDI（轻量解析器，与越狱版同算法）

    static func parseMIDI(_ data: Data) throws -> Score {
        let b = [UInt8](data)

        func be16(_ o: Int) -> Int { (Int(b[o]) << 8) | Int(b[o + 1]) }
        func be32(_ o: Int) -> Int {
            (Int(b[o]) << 24) | (Int(b[o + 1]) << 16) | (Int(b[o + 2]) << 8) | Int(b[o + 3])
        }
        func vlq(_ p: inout Int, _ end: Int) -> Int {
            var v = 0
            while p < end {
                let x = b[p]; p += 1
                v = (v << 7) | Int(x & 0x7f)
                if (x & 0x80) == 0 { break }
            }
            return v
        }

        guard b.count >= 14, String(bytes: b[0..<4], encoding: .ascii) == "MThd" else {
            throw ScoreParseError.message("不是有效的 MIDI 文件（缺少 MThd）")
        }
        let headerLen = be32(4)
        let format = be16(8)
        let ntrks = be16(10)
        let division = be16(12)
        guard format <= 1 else {
            throw ScoreParseError.message("该 MIDI 格式暂不支持（仅支持 Type 0/1）")
        }
        guard (division & 0x8000) == 0 else {
            throw ScoreParseError.message("该 MIDI 使用 SMPTE 时间码，暂不支持，请导出为 PPQ 格式")
        }
        let ppq = division

        var pos = 8 + headerLen
        var notes: [Note] = []
        var pending: [Int: (tick: Int, vel: Int)] = [:]
        var tempo = 500000
        var firstTempo: Int?

        for _ in 0..<ntrks {
            guard pos + 8 <= b.count, String(bytes: b[pos..<pos + 4], encoding: .ascii) == "MTrk" else {
                throw ScoreParseError.message("MIDI 轨道损坏（缺少 MTrk）")
            }
            let trkLen = be32(pos + 4)
            var p = pos + 8
            let end = min(p + trkLen, b.count)
            var absTick = 0
            var running: UInt8 = 0

            while p < end {
                let delta = vlq(&p, end)
                absTick += delta
                if p >= end { break }
                var status = b[p]
                if (status & 0x80) != 0 { running = status; p += 1 } else { status = running }

                if status == 0xFF { // meta
                    guard p < end else { break }
                    let metaType = b[p]; p += 1
                    let l = vlq(&p, end)
                    if metaType == 0x51 && l == 3 && p + 2 < end {
                        tempo = (Int(b[p]) << 16) | (Int(b[p + 1]) << 8) | Int(b[p + 2])
                        if firstTempo == nil { firstTempo = tempo }
                    }
                    p += l
                    continue
                }
                if status == 0xF0 || status == 0xF7 { // sysex
                    let l = vlq(&p, end); p += l; continue
                }

                let type = status & 0xF0
                if type == 0x90 { // note on
                    guard p + 1 < end else { break }
                    let pitch = Int(b[p]); let vel = Int(b[p + 1]); p += 2
                    if vel > 0 {
                        pending[pitch] = (absTick, vel)
                    } else if let st = pending.removeValue(forKey: pitch) {
                        notes.append(Note(pitch: pitch, tick: st.tick,
                                          duration: max(absTick - st.tick, 1), velocity: st.vel))
                    }
                } else if type == 0x80 { // note off
                    guard p + 1 < end else { break }
                    let pitch = Int(b[p]); p += 2
                    if let st = pending.removeValue(forKey: pitch) {
                        notes.append(Note(pitch: pitch, tick: st.tick,
                                          duration: max(absTick - st.tick, 1), velocity: st.vel))
                    }
                } else if type == 0xA0 || type == 0xB0 || type == 0xE0 {
                    p += 2
                } else if type == 0xC0 || type == 0xD0 {
                    p += 1
                } else {
                    throw ScoreParseError.message("MIDI 含未知事件，解析中止")
                }
            }
            pos = end
        }

        let useTempo = firstTempo ?? tempo
        let bpm = Int((60_000_000.0 / Double(useTempo)).rounded())
        return Score(title: "导入的 MIDI", ppq: ppq, tempo: max(bpm, 1), instrument: "piano", notes: notes)
    }
}
