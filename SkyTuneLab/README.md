# SkyTuneLab — 未越狱 iPad 的曲谱/节奏验证 App

> 给**未越狱、最新 iOS** 的 iPad 用的独立 App：导入曲谱、可视化琴键、发声试听、
> 开始/暂停/停止/速度调节、时序自测。
>
> **它不接触《光·遇》**：不注入、不 Hook、不读游戏内存、不联网、不需要游戏账号。
> 所以对你的游戏账号 **零风险**。

---

## 先说清楚：为什么不是"真机自动弹琴"

| 事实 | 说明 |
|---|---|
| 最新 iOS 无可用越狱 | 越狱 tweak 装不上、跑不了 |
| iOS 沙盒禁止跨 App 注入触摸 | 普通 App 无法替你在《光·遇》里点琴键 |
| 因此 | 在未越狱最新 iOS 上，**任何**"自动弹琴进游戏"的方案都做不到；能做的只有离线验证与试听 |

`SkyAutoPlay/`（越狱 tweak）在本机 **无法使用**，保留作参考即可。
`SkyTuneLab/`（本 App）是你能在 iPad 上实际运行的替代：验证**曲谱解析、音符时序、速度控制、暂停续播、音色发声**，并给出时序精度报告。

---

## 账号安全（单列）

- 本 App **没有任何网络代码**，没有账号登录，没有统计上报。
- 不请求任何敏感权限（无通讯录/相册/定位/麦克风/网络）。
- 不触碰《光·遇》进程；游戏检测不到它，也不会有任何游戏内行为。
- 真正的风险是外部服务：**不要把游戏账号密码交给第三方脚本、代练、"自动弹琴"服务或要求登录你账号的网站**。
- 用 Sideloadly/AltStore 签名时，你的 Apple ID 只在本机与 Apple 服务器之间完成签名，不经第三方服务器；请开启双重认证。

---

## 功能

- **曲谱**：内置小星星；`.json` / `.mid` / `.midi` 从"文件"导入
- **演奏**：CADisplayLink 时间戳补偿，按 tick 换算时间触发音符
- **控制**：播放/暂停（续播）/停止 / 速度 0.25×–4×
- **可视化**：15 键琴键高亮当前发声键
- **发声**：AVAudioEngine 合成正弦音，验证节奏听感
- **自测**："自测(不发声)"按钮 → dry-run 计时 → 弹出报告（设备/iOS/音符数/事件数/平均与最大延迟/实际 vs 理论耗时）
- **说明页**：内置"账号安全与使用边界"

## 运行原理（怎么跑起来的）

一次"演奏"是一条流水线：

```
曲谱(Score) → 解析 → 音符按 tick 排序 → 每帧推进 songTime → 到点触发 note-on/off → 发声 + 高亮
```

1. **载入**：`ScoreParser.parse(url:)` 按扩展名分发 `parseJSON` / `parseMIDI`，得到 `Score{ppq, tempo, notes[]}`；`notes` 按 `(tick, pitch)` 排序。
2. **时间基准**：`songTime` 是"曲谱时间"(score-seconds)，与速度无关。音符时刻 `scoreSeconds(tick) = tick/ppq ÷ (tempo/60)` 也是固定的。
3. **每帧**：`CADisplayLink`（或浏览器 rAF）回调里 `songTime += (now - lastReal) * speed`。
   - 速度只改 songTime 的流速，不改音符时刻 → 不会把速度乘两次。
   - 用绝对时间戳（`CACurrentMediaTime` / `performance.now`）避免 RunLoop 抖动累积成误差。
4. **触发**：`while songTime ≥ onTime` 取下一个音符 → `noteOn`；`activeOffTime[pitch]` 到点 → `noteOff`。
5. **输出**：Swift App 里 `noteOn` 做两件事——写 `activePitches`（琴键高亮）+ `ToneSynth.noteOn`（合成正弦音）。越狱版则是合成 `UITouch` 投递给游戏。
6. **控制**：暂停=抬起所有按住的键+停表；继续=重设 `lastReal`（songTime 不丢）；停止=songTime 归零；变速=重设 `lastReal` 后改 speed。
7. **自测**：同样跑调度，但不发声、只记录每次触发比计划晚了多少；结束时算平均/最大延迟、实际 vs 理论耗时。

> 修正记录：早先版本把 speed 用在两处（`songTime += Δ×speed` 且 `onTime` 又除以 speed），导致 2× 实际是 4×。现已改为"onTime 用 speed=1 的曲谱时间，songTime 按 speed 推进"，并用 Node 测试覆盖。

## 浏览器即时演示（不用装任何东西）

`demo/index.html` + `demo/scheduler.js` 是同一算法的纯 JS 版：WebAudio 发声、琴键高亮、事件日志、自测。

- **电脑**：直接双击 `SkyTuneLab/demo/index.html` 用浏览器打开。
- **iPad Safari**：在电脑的 `SkyTuneLab/demo` 目录跑 `python -m http.server 8000`，iPad 与电脑同一 Wi-Fi，Safari 打开 `http://<电脑局域网IP>:8000/`。
- **命令行验证**：`node SkyTuneLab/demo/verify.js` —— 多速度时长、中途变速、暂停续播，全部通过。

---

## 构建与安装到 iPad（Windows 可用）

### 方式 A：GitHub Actions 云端构建（推荐，无需 Mac）

1. 把本仓库推到 GitHub。
2. 打开 Actions → 运行 **Build SkyTuneLab** → 下载 Artifacts 里的 `SkyTuneLab-unsigned.ipa`。
3. Windows 上装 [Sideloadly](https://sideloadly.io/)（另需安装 Apple 设备驱动/iTunes）。
4. 数据线连接 iPad → 把 `.ipa` 拖进 Sideloadly → 填你的 Apple ID → Start。
5. iPad：设置 → 通用 → VPN与设备管理 → 信任你的开发者证书。
6. 免费 Apple ID 签名的 App **7 天过期**，到期重签一次即可（AltStore 可自动续签）。

### 方式 B：有 Mac 时直接 Xcode 运行
```bash
cd SkyTuneLab
xcodegen generate
open SkyTuneLab.xcodeproj   # 选你的 iPad，Run
```

---

## 在 iPad 上怎么测

1. 打开 App → 默认载入"小星星（内置）"。
2. 点 **播放** → 应听到按 120BPM 的旋律，琴键逐个高亮；拖动速度滑块可实时变速。
3. 点 **暂停** → 声音停、进度停；再点 **播放** 从暂停处续播；点 **停止** 复位。
4. 点 **导入曲谱** → 选你的 `.json` 或 `.mid` → 载入后播放。
5. 点 **自测(不发声)** → 跑完弹报告：
   - 最大触发延迟应 ≤ 1 帧（≈16.7ms）
   - 实际耗时 ≈ 理论耗时（小星星 14 音符 @120BPM → 8.0s）
6. 点右上角 ⓘ 可随时看账号安全与使用边界。

---

## 文件结构

## 样例曲谱（测导入用）
`Samples/twinkle.json`（原生 JSON）和 `Samples/twinkle.mid`（标准 MIDI，14 音符 / 120BPM / 8.0s）。
用 AirDrop / iCloud Drive / “文件” App 拷到 iPad，然后在 App 里点 **导入曲谱** 选择它们即可。

---

## 文件结构

```
SkyTuneLab/
├── project.yml                  # XcodeGen 工程定义（iOS 17+，iPhone/iPad）
├── README.md
├── demo/
│   ├── index.html               # 浏览器运行原理演示（WebAudio + 琴键 + 日志 + 自测）
│   ├── scheduler.js             # 纯 JS 调度核心（与 Swift 同算法）
│   └── verify.js                # Node 验证脚本（多速度/变速/暂停续播）
├── Samples/
│   ├── twinkle.json             # 导入测试：JSON 曲谱
│   └── twinkle.mid              # 导入测试：标准 MIDI
└── SkyTuneLab/
    ├── SkyTuneLabApp.swift      # App 入口
    ├── Models.swift             # Note / Score（JSON 解码 + 内置曲谱）
    ├── ScoreParser.swift        # JSON / MIDI Type0-1 解析
    ├── ToneSynth.swift          # AVAudioEngine 合成器
    ├── PlaybackEngine.swift     # 调度 + 状态 + 自测报告
    └── ContentView.swift        # SwiftUI 界面 + 报告/说明页
```
