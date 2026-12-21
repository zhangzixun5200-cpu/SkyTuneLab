#!/usr/bin/env python3
"""
midi2score.py — 将标准 MIDI (Type 0/1) 转换为 SkyAutoPlay 原生 JSON 曲谱。

用法:
    python midi2score.py input.mid -o output.json [--title "曲名"]
    python midi2score.py input.mid --print
    python midi2score.py input.mid -o out.json --ppq 480   # 显式重缩放 tick

零依赖：仅使用 Python 标准库，解析口径与 Swift ScoreParser.parseMIDI 一致。
"""

import argparse
import json
import os
import struct
import sys


def _be16(b, o):
    return (b[o] << 8) | b[o + 1]


def _be32(b, o):
    return (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]


def _vlq(b, p, end):
    v = 0
    while p < end:
        x = b[p]
        p += 1
        v = (v << 7) | (x & 0x7F)
        if (x & 0x80) == 0:
            break
    return v, p


def parse_midi(path):
    with open(path, "rb") as f:
        b = f.read()
    if len(b) < 14 or b[0:4] != b"MThd":
        raise ValueError("不是有效的 MIDI 文件（缺少 MThd）")
    header_len = _be32(b, 4)
    fmt = _be16(b, 8)
    ntrks = _be16(b, 10)
    division = _be16(b, 12)
    if fmt > 1:
        raise ValueError("该 MIDI 格式暂不支持（仅支持 Type 0/1）")
    if division & 0x8000:
        raise ValueError("该 MIDI 使用 SMPTE 时间码，暂不支持，请导出为 PPQ 格式")
    ppq = division

    pos = 8 + header_len
    notes = []
    pending = {}
    tempo = 500000
    first_tempo = None

    for _ in range(ntrks):
        if pos + 8 > len(b) or b[pos:pos + 4] != b"MTrk":
            raise ValueError("MIDI 轨道损坏（缺少 MTrk）")
        trk_len = _be32(b, pos + 4)
        p = pos + 8
        end = min(p + trk_len, len(b))
        abs_tick = 0
        running = 0

        while p < end:
            delta, p = _vlq(b, p, end)
            abs_tick += delta
            if p >= end:
                break
            status = b[p]
            if status & 0x80:
                running = status
                p += 1
            else:
                status = running

            if status == 0xFF:  # meta
                if p >= end:
                    break
                meta_type = b[p]
                p += 1
                l, p = _vlq(b, p, end)
                if meta_type == 0x51 and l == 3 and p + 2 < end:
                    tempo = (b[p] << 16) | (b[p + 1] << 8) | b[p + 2]
                    if first_tempo is None:
                        first_tempo = tempo
                p += l
                continue
            if status in (0xF0, 0xF7):  # sysex
                l, p = _vlq(b, p, end)
                p += l
                continue

            typ = status & 0xF0
            if typ == 0x90:  # note on
                if p + 1 >= end:
                    break
                pitch = b[p]
                vel = b[p + 1]
                p += 2
                if vel > 0:
                    pending[pitch] = (abs_tick, vel)
                else:
                    st = pending.pop(pitch, None)
                    if st:
                        notes.append({"pitch": pitch, "tick": st[0],
                                      "duration": max(abs_tick - st[0], 1),
                                      "velocity": st[1]})
            elif typ == 0x80:  # note off
                if p + 1 >= end:
                    break
                pitch = b[p]
                p += 2
                st = pending.pop(pitch, None)
                if st:
                    notes.append({"pitch": pitch, "tick": st[0],
                                  "duration": max(abs_tick - st[0], 1),
                                  "velocity": st[1]})
            elif typ in (0xA0, 0xB0, 0xE0):
                p += 2
            elif typ in (0xC0, 0xD0):
                p += 1
            else:
                raise ValueError("MIDI 含未知事件，解析中止")

        pos = end

    use_tempo = first_tempo if first_tempo is not None else tempo
    bpm = int(round(60000000.0 / use_tempo))
    return notes, ppq, max(bpm, 1)


def main():
    ap = argparse.ArgumentParser(description="MIDI → SkyAutoPlay JSON 曲谱（零依赖）")
    ap.add_argument("input", help="输入 .mid 文件")
    ap.add_argument("-o", "--output", help="输出 .json 文件")
    ap.add_argument("--title", help="曲谱标题")
    ap.add_argument("--ppq", type=int, default=None,
                    help="目标 PPQ（默认保留源文件 PPQ；给定则等比重缩放）")
    ap.add_argument("--print", action="store_true", dest="to_print", help="打印到 stdout")
    args = ap.parse_args()

    try:
        notes, src_ppq, bpm = parse_midi(args.input)
    except Exception as e:
        print(f"转换失败: {e}", file=sys.stderr)
        sys.exit(1)

    if args.ppq and args.ppq != src_ppq:
        scale = args.ppq / src_ppq
        for n in notes:
            n["tick"] = int(round(n["tick"] * scale))
            n["duration"] = int(round(n["duration"] * scale))
        out_ppq = args.ppq
    else:
        out_ppq = src_ppq

    notes.sort(key=lambda n: (n["tick"], n["pitch"]))
    score = {
        "title": args.title or os.path.splitext(os.path.basename(args.input))[0],
        "ppq": out_ppq,
        "tempo": bpm,
        "instrument": "piano",
        "notes": notes,
    }
    text = json.dumps(score, ensure_ascii=False, indent=2)
    if args.to_print or not args.output:
        print(text)
    else:
        with open(args.output, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"已写入 {args.output}（{len(notes)} 个音符, {bpm} BPM）")


if __name__ == "__main__":
    main()