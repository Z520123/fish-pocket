import SwiftUI

/// 手机控制：用 skydive-ios 的手机控制组件（cell-use / DeviceHub）直接操作这台 iPhone，
/// 不再依赖第三方 iCTRL App。
///
/// 配对走系统的开发者模式：点「开始配对」后，在 设置 → 隐私与安全性 → 开发者模式 里
/// 选择「Fish Pocket」并输入页面上的 6 位配对码。连接前先打开 LocalDevVPN（Device IP
/// 10.7.0.1），它把本机开发者服务的流量路由回这台手机。智能体通过 127.0.0.1:8200 的
/// 本地接口读屏和注入输入（用法写在 skill 的 `references/phone-control.md`）。
struct PhoneControlView: View {
    @State private var engine = PhoneControlEngine.shared
    @Environment(\.scenePhase) private var scenePhase

    private var tint: Color {
        switch engine.phase {
        case .ready: .green
        case .failed: .red
        case .pairing, .pairPending: .orange
        default: .gray
        }
    }

    var body: some View {
        statsBody
    }

    @ViewBuilder private var statsBody: some View {
        List {
            Section {
                LabeledContent {
                    HStack(spacing: 6) {
                        Circle().fill(tint).frame(width: 8, height: 8)
                        Text(engine.phase.title)
                    }
                    .foregroundStyle(.secondary)
                } label: {
                    Label("手机控制", systemImage: "hand.tap")
                }

                if case .pairing(let code) = engine.phase {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("配对码").font(.footnote).foregroundStyle(.secondary)
                        Text(code)
                            .font(.system(size: 34, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .textSelection(.enabled)
                        Text("打开 设置 → 隐私与安全性 → 开发者模式，选择「Fish Pocket」，输入这个配对码。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                switch engine.phase {
                case .ready:
                    Button("断开", role: .destructive) {
                        Task { await engine.disconnect() }
                    }
                case .connecting:
                    Button("取消连接", role: .destructive) {
                        Task { await engine.disconnect() }
                    }
                case .pairPending:
                    Button("取消配对", role: .destructive) { engine.stopPairing() }
                case .pairing:
                    Button("取消配对", role: .destructive) { engine.stopPairing() }
                case .paired:
                    Button("连接") { engine.connect() }
                    Button("开始配对") { engine.startPairing() }
                case .idle, .failed:
                    Button("开始配对") { engine.startPairing() }
                    if !engine.devices.isEmpty {
                        Button("连接") { engine.connect() }
                    }
                case .preparing:
                    EmptyView()
                }
            } footer: {
                Text(engine.message.isEmpty ? "配对一次后，以后直接点「连接」即可。" : engine.message)
            }
            .groupedRow()

            if !engine.devices.isEmpty {
                Section {
                    ForEach(engine.devices, id: \.id) { device in
                        Button {
                            engine.connect(device)
                        } label: {
                            LabeledContent {
                                Text(device.reachability == .reachable ? "在线" : "不在本机")
                                    .font(.footnote)
                                    .foregroundStyle(device.reachability == .reachable ? .green : .secondary)
                            } label: {
                                Label(device.name, systemImage: "iphone")
                            }
                        }
                        .disabled(engine.phase == .connecting || engine.phase == .ready)
                    }
                } header: {
                    Text("已配对的设备")
                } footer: {
                    Text("配对信息保存在本机钥匙串里。")
                }
                .groupedRow()
            }

            Section {
                LabeledContent("本地接口", value: engine.isReady ? "127.0.0.1:8200" : "未就绪")
                LabeledContent("画面", value: engine.frameSize == .zero ? "—" : "\(Int(engine.frameSize.width)) × \(Int(engine.frameSize.height))")
                LabeledContent("输入通道", value: engine.inputReady ? "就绪" : "未就绪")
                LabeledContent("已收画面", value: "\(engine.frameCount) 帧")
            } header: {
                Text("状态")
            } footer: {
                Text("智能体通过这个只在本机监听的接口读屏、点按、滑动和输入；令牌保存在 ~/.phonecontrol/token。")
            }
            .groupedRow()

            if !engine.debugLog.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(engine.debugLog.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("诊断日志")
                }
                .groupedRow()
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("先打开 LocalDevVPN", systemImage: "vpn")
                        .font(.subheadline.weight(.semibold))
                    Text("连接前先打开 LocalDevVPN；它的 Device IP 是 10.7.0.1。没有它，配对和连接都到不了本机的开发者服务。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 8) {
                    Label("第一次先配对", systemImage: "key")
                        .font(.subheadline.weight(.semibold))
                    Text("点「开始配对」后，在 设置 → 隐私与安全性 → 开发者模式 里选择「Fish Pocket」，输入页面显示的 6 位配对码。开发者模式需要先在 设置 → 隐私与安全性 里打开。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 8) {
                    Label("第一次连接会准备开发者镜像", systemImage: "arrow.down.circle")
                        .font(.subheadline.weight(.semibold))
                    Text("如果这台 iPhone 还没装好匹配的开发者镜像，第一次「连接」会下载约 21 MB 的 Apple 开发者镜像并请 Apple 个性化（会把设备标识发给 Apple），保持解锁等 1–2 分钟即可，之后不用再下。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 8) {
                    Label("截图会发给模型服务商", systemImage: "eye")
                        .font(.subheadline.weight(.semibold))
                    Text("智能体看到的其他 App 画面，会随对话发给你选的模型服务商。付款、删除、替你发消息前，它会先问你；密码和验证码由你自己输入。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } header: {
                Text("使用须知")
            }
            .groupedRow()
        }
        .listStyle(.insetGrouped)
        .navigationTitle("操控手机")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            PhoneControlServer.shared.start()
            await engine.prepare()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await engine.prepare() } }
        }
    }
}

/// 侧栏和「探索」里的状态行用：把引擎状态映射成原来的四个状态。
@MainActor @Observable
final class PhoneControlService {
    enum State: Equatable {
        case checking, notInstalled, stopped, running

        var title: String {
            switch self {
            case .checking: String(localized: "检查中…")
            case .notInstalled: String(localized: "未安装")
            case .stopped: String(localized: "未运行")
            case .running: String(localized: "运行中")
            }
        }

        var tint: Color {
            switch self {
            case .running: .green
            case .stopped: .orange
            case .notInstalled, .checking: .gray
            }
        }
    }

    private(set) var state: State = .checking

    func refresh() async {
        await PhoneControlEngine.shared.prepare()
        state = PhoneControlEngine.shared.isReady ? .running : .stopped
    }
}
