import SwiftUI

struct IMAPreview {
    let body: String
    let omitted: [String]

    init(export: VocabularyExport, omitted: [String]) {
        self.omitted = omitted
        var blocks: [String] = []
        for (index, row) in export.rows.enumerated() {
            var lines = ["第 \(index + 1) 条 · \(row.kind) · \(row.original)"]
            for (name, value) in [("中文", row.translation), ("词性", row.partOfSpeech),
                                  ("美式音标", row.ipa), ("关联短句", row.context), ("课程", row.title),
                                  ("备注", row.note), ("来源", row.attribution)] where !value.isEmpty {
                lines.append(name + "　" + value)
            }
            blocks.append(lines.joined(separator: "\n"))
        }
        body = blocks.joined(separator: "\n\n")
    }
}

struct IMAView: View {
    let batch: VocabularyExportBatch
    @Environment(\.dismiss) private var dismiss
    @State private var account = ""
    @State private var key = ""
    @State private var client: IMAClient?
    @State private var receipt: IMAReceipt?
    @State private var libraries: [IMATarget] = []
    @State private var library: IMATarget?
    @State private var media: [IMATarget] = []
    @State private var selected: IMATarget?
    @State private var noteID: String?
    @State private var append = false
    @State private var title = "英语生词本"
    @State private var permissions: [UUID: String] = [:]
    @State private var preview: IMAPreview?
    @State private var confirmed = false
    @State private var busy = false
    @State private var message: String?
    @State private var confirmWrite = false

    var body: some View {
        NavigationStack {
            Form {
                if busy {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在处理…")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .listRowBackground(AppTheme.card)
                }
                if let message {
                    let ok = message == "已核对知识库、笔记和本批正文。" || message == "上次写入已回读核实。"
                    Section {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(ok ? AppTheme.secondary : AppTheme.warning)
                                .padding(.top, 1)
                                .accessibilityHidden(true)
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(ok ? AppTheme.secondarySoft : AppTheme.warningSoft)
                }
                if let client {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.secondary)
                                .frame(width: 30, height: 30)
                                .background(AppTheme.secondarySoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("已连接 ima 账号")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("尾号 · \(account.suffix(6))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            Spacer(minLength: 8)
                            AppTheme.statusPill("已连接", foreground: AppTheme.secondary, background: AppTheme.secondarySoft)
                                .fixedSize()
                        }
                        Button("断开并删除本机密钥", role: .destructive) {
                            perform {
                                try IMAVault.save(nil, as: "key." + account)
                                self.client = nil
                                key = ""
                                resetTarget()
                                libraries = []
                                permissions = [:]
                                receipt = nil
                            }
                        }
                    }
                    .listRowBackground(AppTheme.card)
                    if let receipt, receipt.phase != .verified {
                        recovery(receipt, client: client)
                    } else if receipt?.snapshot == batch.id {
                        Section {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(AppTheme.secondary)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(receipt?.library.label ?? "")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Text(receipt?.title ?? "")
                                        .font(.subheadline)
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Text("本批已写入一次。关闭后仍可使用同一快照导出文件。")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                            }
                            .padding(.vertical, 2)
                        } header: {
                            Text("已回读核对")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .listRowBackground(AppTheme.card)
                    } else {
                        destination(client)
                        if library != nil && (!append || noteID != nil) {
                            authorization
                            if let preview { review(preview) }
                        }
                    }
                } else {
                    connection
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.canvas)
            .scrollDismissesKeyboard(.interactively)
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .navigationTitle("写入 ima 知识库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }.disabled(busy).accessibilityIdentifier("closeIMA")
                }
            }
            .onAppear {
                if account.isEmpty, let data = try? IMAVault.read("recent") {
                    account = String(decoding: data, as: UTF8.self)
                }
            }
            .confirmationDialog("确认写入「\(library?.name ?? "")」中的「\(targetTitle)」？",
                                isPresented: $confirmWrite, titleVisibility: .visible) {
                Button(append ? "确认追加到末尾" : "确认新建并入库") { submit() }
                Button("取消", role: .cancel) {}
            }
        }
        .tint(AppTheme.primary)
    }

    private var connection: some View {
        Section {
            TextField("ima Client ID", text: $account)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .onChange(of: account) { _, _ in key = "" }
            SecureField("API Key（已保存可留空）", text: $key)
            Button {
                perform {
                    let saved = key.isEmpty ? try IMAVault.read("key." + account) : nil
                    let token = saved.map { String(decoding: $0, as: UTF8.self) } ?? key
                    let api = try IMAClient(account: account, key: token)
                    let pending = try IMAReceipt.load(account)
                    let items = try await api.libraries()
                    try IMAVault.save(Data(token.utf8), as: "key." + account)
                    try IMAVault.save(Data(account.utf8), as: "recent")
                    key = ""
                    receipt = pending
                    libraries = items
                    client = api
                }
            } label: {
                let ready = !account.isEmpty
                Label("连接并读取可写知识库", systemImage: "link")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ready ? Color.white : AppTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        ready ? AnyShapeStyle(AppTheme.primaryGradient) : AnyShapeStyle(AppTheme.pillBackground),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
            .buttonStyle(.borderless)
            .disabled(account.isEmpty)
            .accessibilityLabel("连接并读取可写知识库")
        } header: {
            Text("账号授权")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.textSecondary)
        } footer: {
            Text("请使用 ima 的 Agent 接口个人凭据。验证后保存到本机钥匙串。连接只读取列表，确认写入前不会发送收藏内容。")
        }
        .listRowBackground(AppTheme.card)
    }

    private func destination(_ client: IMAClient) -> some View {
        Section {
            if libraries.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.warning)
                        .accessibilityHidden(true)
                    Text("没有可写知识库，请在 ima 检查权限。")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
            }
            Menu {
                ForEach(libraries) { item in
                    Button {
                        resetTarget()
                        library = item
                    } label: {
                        if library?.id == item.id {
                            Label(item.label, systemImage: "checkmark")
                        } else {
                            Text(item.label)
                        }
                    }
                }
            } label: {
                menuFieldLabel(title: "个人知识库", value: library?.label ?? "选择可写个人知识库", placeholder: library == nil)
            }
            .buttonStyle(.plain)
            .menuOrder(.fixed)
            if let library {
                Picker("操作", selection: $append) {
                    Text("新建笔记").tag(false)
                    Text("追加到指定笔记").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: append) { _, _ in clearSelection() }
                if append {
                    Button {
                        clearSelection()
                        perform {
                            media = try await client.media(in: library.id)
                            if media.isEmpty { message = "没有可追加的笔记，可切换为新建。" }
                        }
                    } label: {
                        Label("读取库内笔记", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(AppTheme.primarySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.borderless)
                    if !media.isEmpty {
                        Text("部分条目需选中后核验笔记类型和本人权限。")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        Menu {
                            ForEach(media) { item in
                                Button {
                                    noteID = nil
                                    selected = nil
                                    preview = nil
                                    confirmed = false
                                    perform {
                                        guard let id = try await client.noteID(item.id) else { throw IMAError.notNote }
                                        _ = try await client.content(id)
                                        selected = item
                                        noteID = id
                                    }
                                } label: {
                                    if selected?.id == item.id {
                                        Label(item.label, systemImage: "checkmark")
                                    } else {
                                        Text(item.label)
                                    }
                                }
                            }
                        } label: {
                            menuFieldLabel(title: "目标笔记", value: selected?.label ?? "选择本人笔记", placeholder: selected == nil)
                        }
                        .buttonStyle(.plain)
                        .menuOrder(.fixed)
                    }
                } else {
                    TextField("笔记名称", text: $title)
                        .onChange(of: title) { _, _ in preview = nil; confirmed = false }
                }
            }
        } header: {
            Text("目标与方式")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.textSecondary)
        }
        .listRowBackground(AppTheme.card)
    }

    private func menuFieldLabel(title: String, value: String, placeholder: Bool) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize()
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(placeholder ? .regular : .medium))
                .foregroundStyle(placeholder ? AppTheme.textSecondary : AppTheme.textPrimary)
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(AppTheme.elevated, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                .strokeBorder(AppTheme.border, lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
    }

    private var targetTitle: String {
        append ? (selected?.name ?? "") : title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var authorization: some View {
        let canPreview = !targetTitle.isEmpty && permissions.count == batch.materials.count
        return Section {
            HStack(spacing: 8) {
                Text(batch.scope)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                AppTheme.statusPill("\(batch.entries.count) 条", foreground: AppTheme.primary, background: AppTheme.primarySoft)
                    .fixedSize()
            }
            ForEach(batch.materials) { material in
                Toggle("允许上传选文和上下文 · " + material.title, isOn: Binding(
                    get: { permissions[material.id] != nil },
                    set: { permissions[material.id] = $0 ? "" : nil }
                ))
                .font(.subheadline)
                if permissions[material.id] != nil {
                    TextField("必要的作者与出处", text: Binding(
                        get: { permissions[material.id] ?? "" }, set: { permissions[material.id] = $0 }
                    ))
                }
            }
            Button {
                perform {
                    try VocabularyExport.checkSensitive([targetTitle])
                    let snapshot = batch, grants = permissions
                    preview = try await Task.detached { try snapshot.imaPreview(permissions: grants) }.value
                }
            } label: {
                Label("预览上传内容", systemImage: "doc.text.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(canPreview ? AppTheme.primary : AppTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        canPreview ? AppTheme.primarySoft : AppTheme.pillBackground,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
            .buttonStyle(.borderless)
            .disabled(!canPreview)
            .accessibilityLabel("预览上传内容")
        } header: {
            HStack(spacing: 6) {
                Text("上传范围与授权")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                if !batch.materials.isEmpty {
                    Spacer(minLength: 4)
                    let ready = permissions.count == batch.materials.count
                    AppTheme.statusPill(
                        "\(permissions.count)/\(batch.materials.count)",
                        foreground: ready ? AppTheme.secondary : AppTheme.warning,
                        background: ready ? AppTheme.secondarySoft : AppTheme.warningSoft
                    )
                    .fixedSize()
                }
            }
        } footer: {
            Text("上传授权与文件导出分开确认。请先核对课程、手填内容和备注的权限。")
        }
        .listRowBackground(AppTheme.card)
        .onChange(of: permissions) { _, _ in preview = nil; confirmed = false }
    }

    private func review(_ preview: IMAPreview) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    AppTheme.statusPill(append ? "追加" : "新建",
                                        foreground: append ? AppTheme.secondary : AppTheme.primary,
                                        background: append ? AppTheme.secondarySoft : AppTheme.primarySoft)
                        .fixedSize()
                    Text(selected?.label ?? targetTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)
                }
                Text(library?.label ?? "")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                Text("本次不上传音频、源文件和内部定位数据。正文附有唯一批次标识，用于回读防重。")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .padding(.vertical, 2)

            if !preview.omitted.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.warning)
                        .padding(.top, 1)
                        .accessibilityHidden(true)
                    Text("许可待核，已排除 " + preview.omitted.joined(separator: "、"))
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
            }

            DisclosureGroup("查看完整正文") {
                Text(verbatim: preview.body)
                    .font(.footnote)
                    .foregroundStyle(AppTheme.textSecondary)
                    .textSelection(.enabled)
            }
            .font(.footnote)

            Toggle("我确认这是本人的私人库，并有权上传以上内容", isOn: $confirmed)
                .font(.subheadline)

            Button {
                confirmWrite = true
            } label: {
                Label(append ? "追加到指定笔记" : "新建笔记并入库",
                      systemImage: append ? "doc.badge.plus" : "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(confirmed ? Color.white : AppTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        confirmed ? AnyShapeStyle(AppTheme.primaryGradient) : AnyShapeStyle(AppTheme.pillBackground),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
            .buttonStyle(.borderless)
            .disabled(!confirmed)
            .accessibilityLabel(append ? "追加到指定笔记" : "新建笔记并入库")
        } header: {
            Text("提交前核对")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.textSecondary)
        }
        .listRowBackground(AppTheme.card)
    }

    private func recovery(_ record: IMAReceipt, client: IMAClient) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.warning)
                        .accessibilityHidden(true)
                    Text(record.library.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                Text(record.title)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textPrimary)
                Text(record.marker)
                    .font(.caption.monospaced())
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppTheme.pillBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .textSelection(.enabled)
            }
            .padding(.vertical, 2)

            if record.phase == .readyToAdd {
                Text("笔记已创建，尚未加入知识库。请确认上述目标仍是本人的私人库。")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.textSecondary)
                Button {
                    resume(record, client: client, add: true)
                } label: {
                    Label("仅将已有笔记加入该库", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AppTheme.primaryGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("仅将已有笔记加入该库")
            } else {
                Text("请先回读核对。未能确认时请在 ima 搜索批次标识，切勿重复写入。")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.textSecondary)
                Button {
                    resume(record, client: client, add: false)
                } label: {
                    Label("只回读，不重新写入", systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AppTheme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("只回读，不重新写入")
            }
        } header: {
            Text("上次写入尚未核实")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.warning)
        }
        .listRowBackground(AppTheme.card)
    }

    private func resetTarget() {
        library = nil
        append = false
        clearSelection()
    }

    private func clearSelection() {
        media = []
        selected = nil
        noteID = nil
        preview = nil
        confirmed = false
        message = nil
    }

    private func submit() {
        guard confirmed, let client, let library, let preview else { return }
        perform {
            try await IMAWriter(client: client).submit(snapshot: batch.id, library: library,
                                                       title: targetTitle, media: selected, note: noteID,
                                                       body: preview.body)
            message = "已核对知识库、笔记和本批正文。"
        }
    }

    private func resume(_ record: IMAReceipt, client: IMAClient, add: Bool) {
        perform {
            try await IMAWriter(client: client).resume(marker: record.marker, allowAdd: add)
            message = "上次写入已回读核实。"
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        message = nil
        Task { @MainActor in
            defer { busy = false }
            do { try await operation() }
            catch let error as IMAError { message = error.localizedDescription }
            catch let error as VocabularyExport.Failure { message = error.localizedDescription }
            catch { message = "请求未能完成，请检查网络。若有待核实回执，请先回读。" }
            if client != nil {
                do { receipt = try IMAReceipt.load(account) }
                catch { client = nil; message = IMAError.storage.localizedDescription }
            }
        }
    }
}
