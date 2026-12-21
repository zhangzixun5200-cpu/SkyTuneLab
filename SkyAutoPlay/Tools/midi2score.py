#!/usr/bin/env python3
"""
midi2score.py — 将标准 MIDI (Type 0/1) 转换为 SkyAutoPlay 原生 JSON 曲谱。

用法:
    python midi2score.py input.mid -o output.json [--title "曲名"] [--ppq 480]
    python midi2score.py input.mid --print       # 仅打印到 stdout 不写文件

依赖: pip install mido
"""

import argparse
import json
import os
import sys

try:
    import mido
except ImportError:
    print("缺少依赖 mido，请先执行: pip install mido", file=sys.stderr)
    sys.exit(1)


def midi_to_score(path: str, title: str | None = None, target_ppq: int = 480) -> dict:
    mid = mido.MidiFile(path)
    if mid.type not in (0, 1):
        raise ValueError(f"不支持的 MIDI 类型: {mid.type}（仅支持 Type 0/1）")

    ticks_per_beat = mid.ticks_per_beat
    if not ticks_per_beat or ticks_per_beat <= 0:
        raise ValueError("MIDI 未使用 PPQ 时间基准，无法转换")

    # 缩放 tick 到目标 ppq
    scale = target_ppq / ticks_per_beat

    # 合并所有轨道，按绝对 tick 收集 note on/off
    abs_tick = 0
    tempo = 500000
    tempos = []
    active = {}   # (channel, pitch) -> (start_tick, velocity)
    notes = []

    for track in mid.tracks:
        t = 0
        for msg in track:
            t += msg.time
            if msg.type == "set_tempo":
                tempo = msg.tempo
                tempos.append((t, tempo))
            elif msg.type == "note_on" and msg.velocity > 0:
                active[(msg.channel, msg.note)] = (t, msg.velocity)
            elif msg.type == "note_off" or (msg.type == "note_on" and msg.velocity == 0):
                key = (msg.channel, msg.note)
                if key in active:
                    start, vel = active.pop(key)
                    dur = max(t - start, 1)
                    notes.append({
                        "pitch": msg.note,
                        "tick": int(round(start * scale)),
                        "duration": int(round(dur * scale)),
                        "velocity": vel,
                    })

    notes.sort(key=lambda n: (n["tick"], n["pitch"]))
    bpm = int(round(mido.tempo2bpm(tempos[0][1] if tempos else tempo)))

    return {
        "title": title or os.path.splitext(os.path.basename(path))[0],
        "ppq": target_ppq,
        "tempo": bpm,
        "instrument": "piano",
        "notes": notes,
    }


def main():
    ap = argparse.ArgumentParser(description="MIDI → SkyAutoPlay JSON 曲谱")
    ap.add_argument("input", help="输入 .mid 文件")
    ap.add_argument("-o", "--output", help="输出 .json 文件")
    ap.add_argument("--title", help="曲谱标题")
    ap.add_argument("--ppq", type=int, default=480, help="目标 PPQ（默认 480）")
    ap.add_argument("--print", action="store_true", dest="to_print", help="打印到 stdout")
    args = ap.parse_args()

    try:
        score = midi_to_score(args.input, args.title, args.ppq)
    except Exception as e:
        print(f"转换失败: {e}", file=sys.stderr)
        sys.exit(1)

    text = json.dumps(score, ensure_ascii=False, indent=2)
    if args.to_print or not args.output:
        print(text)
    else:
        with open(args.output, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"已写入 {args.output}（{len(score['notes'])} 个音符, {score['tempo']} BPM）")


if __name__ == "__main__":
    main()
