//
//  ContentView.swift
//  SkyTuneLab
//

import SwiftUI
import Foundation
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var engine = PlaybackEngine()
    @State private var showImporter = false
    @State private var showSafety = false

    private let basePitch = 60
    private let keyCount = 15

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    keyboard
                    progressSection
                    controls
                    speedSection
                    messageView
                }
                .padding()
            }
            .navigationTitle("SkyTuneLab")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSafety = true } label: { Image(systemName: "info.circle") }
                }
            }
        }
        .onAppear {
            if engine.score == nil { engine.load(.sampleTwinkle()) }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: allowedTypes,
                      allowsMultipleSelection: false) { result in
            handleImport(result)
        }
        .sheet(item: $engine.report) { report in
            ReportView(report: report)
        }
        .sheet(isPresented: $showSafety) {
            SafetyView()
        }
    }

    // MARK: - 子视图

    private var header: some View {
        VStack(spacing: 4) {
            Text(engine.score?.title ?? "未载入曲谱")
                .font(.headline)
            Text("纯本地 · 不接触《光·遇》· 账号零风险")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var keyboard: some View {
        HStack(spacing: 2) {
            ForEach(0..<keyCount, id: \.self) { i in
                let pitch = basePitch + i
                let active = engine.activePitches.contains(pitch)
                RoundedRectangle(cornerRadius: 4)
                    .fill(active ? Color.accentColor : Color(white: 0.88))
                    .frame(height: 64)
                    .overlay(
                        Text(noteName(pitch))
                            .font(.system(size: 9))
                            .foregroundColor(active ? .white : .black)
                    )
            }
        }
        .padding(4)
        .background(Color(white: 0.1))
        .cornerRadius(8)
    }

    private var progressSection: some View {
        VStack(spacing: 6) {
            ProgressView(value: engine.progress)
            HStack {
                Text("tick \(engine.currentTick)")
                Spacer()
                Text("状态：\(stateText)")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    engine.togglePlay()
                } label: {
                    Label(engine.state == .playing ? "暂停" : "播放",
                          systemImage: engine.state == .playing ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    engine.stop()
                } label: {
                    Label("停止", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            HStack(spacing: 10) {
                Button {
                    engine.selfTest()
                } label: {
                    Label("自测(不发声)", systemImage: "waveform.path.ecg").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    showImporter = true
                } label: {
                    Label("导入曲谱", systemImage: "doc.badge.plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .font(.footnote)
    }

    private var speedSection: some View {
        HStack(spacing: 8) {
            Text("速度").font(.footnote)
            Slider(value: Binding(get: { engine.speed }, set: { engine.setSpeed($0) }),
                   in: 0.25...4.0, step: 0.05)
            Text(String(format: "%.2fx", engine.speed))
                .font(.footnote)
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var messageView: some View {
        if let m = engine.message {
            Text(m)
                .font(.footnote)
                .foregroundColor(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 逻辑

    private var allowedTypes: [UTType] {
        var t: [UTType] = [.json]
        if let mid = UTType(filenameExtension: "mid") { t.append(mid) }
        if let midi = UTType(filenameExtension: "midi") { t.append(midi) }
        return t
    }

    private var stateText: String {
        switch engine.state {
        case .idle: return "待机"
        case .playing: return "演奏中"
        case .paused: return "已暂停"
        case .finished: return "完成"
        }
    }

    private func noteName(_ pitch: Int) -> String {
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let idx = ((pitch % 12) + 12) % 12
        let octave = pitch / 12 - 1
        return "\(names[idx])\(octave)"
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let score = try ScoreParser.parse(url: url)
                engine.load(score)
            } catch {
                engine.message = error.localizedDescription
            }
        case .failure(let err):
            engine.message = "导入失败：\(err.localizedDescription)"
        }
    }
}

// MARK: - 自测报告

struct ReportView: View {
    let report: SelfTestReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(report.text)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("自测报告")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 账号安全与使用边界

struct SafetyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("账号安全与使用边界").font(.title3.bold())
                    Text("""
                    1. 本 App 是独立应用：不注入、不 Hook、不读取《光·遇》进程、不联网上传、不需要你的游戏账号或密码。
                    2. 因此它对《光·遇》账号没有任何影响，不会触发任何游戏侧行为。
                    3. 未越狱的最新 iOS 无法安装越狱 tweak，所以真机注入式自动弹琴在本机不可用；本 App 只做曲谱与节奏的离线验证/试听。
                    4. 真正的账号风险来自：把游戏账号密码交给第三方脚本、代练或“自动弹琴”服务，或使用要求登录你账号的网页/外挂。请不要使用此类服务。
                    5. 建议保持 Apple ID 双重认证开启，不要向任何人透露密码与验证码。
                    """)
                    .font(.footnote)
                    .lineSpacing(4)
                }
                .padding()
            }
            .navigationTitle("说明")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
