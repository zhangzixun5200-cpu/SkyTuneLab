# 曲谱格式说明

## 原生 JSON 格式

顶层字段：

| 字段 | 类型 | 必填 | 默认 | 说明 |
|---|---|---|---|---|
| `title` | string | 否 | 未命名 | 曲谱标题 |
| `ppq` | int | 否 | 480 | 每拍 tick 数（pulses per quarter note） |
| `tempo` | int | 否 | 120 | 速度（BPM） |
| `instrument` | string | 否 | piano | piano / guitar / harp（仅标注，不影响映射） |
| `notes` | array | 是 | — | 音符数组 |

每个音符：

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `pitch` | int | 是 | MIDI 音高 0–127，60 = C4 |
| `tick` | int | 是 | 起始拍点，单位 tick |
| `duration` | int | 是 | 持续 tick 数 |
| `velocity` | int | 否 | 力度 1–127，默认 90 |

示例见 `twinkle.json`。

## 音高 → 琴键映射

演奏时取曲谱最低音为基准 `basePitch`：`keyIndex = pitch - basePitch`。
`basePitch` 与琴键屏幕坐标由“校准”步骤确定；校准后按 `keyIndex` 在琴键首尾坐标间线性插值得到触摸 X 坐标。

> 提示：若一首曲子音域超过乐器琴键数（默认 15 键），超出范围的音会被夹到边界键。可通过校准设置更大的 `keyCount` 或分段演奏。

## MIDI 支持

支持标准 MIDI Type 0 / 1，解析 note-on/note-off、tempo meta（0x51），按 PPQ 换算 tick。
SMPTE 时间码的 MIDI 暂不支持，请导出为 PPQ 格式。

转换工具：见 `Tools/midi2score.py`（Python 3，依赖 `mido`）。
