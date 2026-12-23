import SwiftUI
import SwiftData
import UIKit
import UserNotifications
import UniformTypeIdentifiers

@MainActor
struct SettingsView: View {
    var isActive = true
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system.rawValue
    @Query private var lessons: [Lesson]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    private let cloud = CloudTranscription.shared
    @State private var isBound = false
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var storageBytes: Int64 = 0
    @State private var showBinding = false
    @State private var confirmRebind = false
    @State private var bindingCode = ""
    @State private var bindingBusy = false
    @State private var error: String?

    private var activeCloudCount: Int {
        lessons.filter { $0.cloudMediaSHA256 != nil }.count
    }

    private var mediaCount: Int {
        lessons.filter { $0.mediaPath != nil }.count
    }

    private var pdfCount: Int {
        lessons.filter { $0.pdfPath != nil }.count
    }

    private var transcriptCount: Int {
        lessons.filter { $0.transcriptData != nil }.count
    }

    private var appVersionLabel: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    private var notificationLabel: String {
        switch notificationStatus {
        case .authorized: return "已允许"
        case .provisional: return "静默授权"
        case .ephemeral: return "临时授权"
        case .denied: return "已关闭"
        case .notDetermined: return "未申请"
        @unknown default: return "未知"
        }
    }

    private var storageSignature: [String] {
        lessons.map { "\($0.mediaPath ?? "")|\($0.pdfPath ?? "")" }
    }

    private var formattedStorage: String {
        ByteCountFormatter.string(fromByteCount: storageBytes, countStyle: .file)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("云转写与设备绑定") {
                    LabeledContent("设备状态") {
                        Label(
                            isBound ? "已保存凭据" : "未绑定",
                            systemImage: isBound ? "checkmark.circle.fill" : "exclamationmark.circle"
                        )
                        .foregroundStyle(isBound ? AppTheme.secondary : AppTheme.textSecondary)
                    }
                    LabeledContent("待完成转写", value: "\(activeCloudCount) 项")
                    if isBound {
                        Button("重新绑定转写设备…") { confirmRebind = true }
                            .disabled(bindingBusy)
                    } else {
                        Button("绑定转写设备…") { showBinding = true }
                            .disabled(bindingBusy)
                    }
                }
                .listRowBackground(AppTheme.card)

                Section("外观") {
                    Picker("显示模式", selection: $appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("appearancePicker")
                }
                .listRowBackground(AppTheme.card)

                Section("通知提醒") {
                    LabeledContent("系统通知权限", value: notificationLabel)
                    if notificationStatus == .notDetermined {
                        Button("开启完成通知") {
                            Task { await requestNotificationPermission() }
                        }
                    } else if notificationStatus == .denied {
                        Button("前往系统设置开启") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                    }
                }
                .listRowBackground(AppTheme.card)

                Section("本地存储") {
                    LabeledContent("课程总数", value: "\(lessons.count) 门")
                    LabeledContent("音视频 / PDF / 字幕", value: "\(mediaCount) / \(pdfCount) / \(transcriptCount)")
                    LabeledContent("音视频与 PDF 占用", value: formattedStorage)
                }
                .listRowBackground(AppTheme.card)

                RecordingPackSettings()

                Section("关于") {
                    LabeledContent("应用版本", value: appVersionLabel)
                    Text("本地播放、PDF 阅读与已保存字幕支持完全离线使用。")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .listRowBackground(AppTheme.card)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppTheme.canvas)
            .navigationTitle("设置")
            .onAppear { Task { await refreshState() } }
            .onChange(of: isActive) { _, active in
                if active { Task { await refreshState() } }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await refreshState() } }
            }
            .onChange(of: storageSignature) { _, _ in
                Task { await refreshStorage() }
            }
            .confirmationDialog("重新绑定转写设备？", isPresented: $confirmRebind, titleVisibility: .visible) {
                Button("输入新绑定码") { showBinding = true }
                Button("取消", role: .cancel) {}
            } message: {
                Text("仅在旧凭据已失效或管理员发放新绑定码时使用。绑定成功后将替换当前设备凭据。")
            }
            .alert("绑定转写设备", isPresented: $showBinding) {
                TextField("一次性绑定码", text: $bindingCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("绑定") {
                    let code = bindingCode
                    bindingCode = ""
                    Task { await bindDevice(code) }
                }
                Button("取消", role: .cancel) { bindingCode = "" }
            } message: {
                Text("输入管理员发给你的一次性绑定码。")
            }
            .alert("操作未完成", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("好") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }

    private func refreshState() async {
        isBound = cloud.hasCredential()
        notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        await refreshStorage()
    }

    private func refreshStorage() async {
        storageBytes = await Task.detached(priority: .utility) {
            LessonFiles.totalBytes()
        }.value
    }

    private func requestNotificationPermission() async {
        do {
            let center = UNUserNotificationCenter.current()
            _ = try await center.requestAuthorization(options: [.alert, .sound])
            await TranscriptionNotifications.shared.refreshRegistration(askPermission: false)
            await refreshState()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func bindDevice(_ code: String) async {
        guard !bindingBusy else { return }
        bindingBusy = true
        defer { bindingBusy = false }
        do {
            try await cloud.bind(code)
            await TranscriptionNotifications.shared.refreshRegistration(askPermission: false)
            await refreshState()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct RecordingPackSettings: View {
    private let library = RecordingLibrary.shared
    @State private var picking = false
    @State private var confirming = false
    @State private var pickerError: String?

    var body: some View {
        Section("离线真人美音") {
            LabeledContent("内置录音", value: "\(QueryAudio.bundledCount) 条")
            if let pack = library.pack {
                LabeledContent("扩展包 v\(pack.version)", value: "\(pack.credits.count) 条")
            }
            if library.busy {
                ProgressView("正在验证录音包…")
            } else {
                Button(library.pack == nil ? "从文件导入录音包" : "更新录音包") {
                    pickerError = nil
                    picking = true
                }
                if library.pack != nil {
                    Button("移除扩展包", role: .destructive) { confirming = true }
                }
            }
            if let pickerError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.warning)
                        .accessibilityHidden(true)
                    Text(pickerError)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
            } else {
                Text(library.message ?? "当前录音已内置，可离线使用。后续如有新扩展包，可在此导入。")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .listRowBackground(AppTheme.card)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url):
                guard url.pathExtension.lowercased() == "uspack" else {
                    pickerError = "请选择 .uspack 录音包。"
                    return
                }
                library.read(url, importing: true)
            case .failure:
                pickerError = "未能打开文件。"
            }
        }
        .confirmationDialog("移除离线扩展包？", isPresented: $confirming) {
            Button("移除扩展包", role: .destructive) { pickerError = nil; library.remove() }
        }
    }
}
