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
                if busy { ProgressView("正在处理…") }
                if let message { Text(message).foregroundStyle(.secondary) }
                if let client {
                    Section {
                        Text("已连接 · \(account.suffix(6))")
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
                    if let receipt, receipt.phase != .verified {
                        recovery(receipt, client: client)
                    } else if receipt?.snapshot == batch.id {
                        Section("已回读核对") {
                            Text(receipt?.library.label ?? "")
                            Text(receipt?.title ?? "")
                            Text("本批已写入一次。关闭后仍可使用同一快照导出文件。")
                        }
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
    }

    private var connection: some View {
        Section {
            TextField("ima Client ID", text: $account)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .onChange(of: account) { _, _ in key = "" }
            SecureField("API Key（已保存可留空）", text: $key)
            Button("连接并读取可写知识库") {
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
            }.disabled(account.isEmpty)
        } footer: {
            Text("请使用 ima 的 Agent 接口个人凭据。验证后保存到本机钥匙串。连接只读取列表，确认写入前不会发送收藏内容。")
        }
    }

    private func destination(_ client: IMAClient) -> some View {
        Section("目标与方式") {
            if libraries.isEmpty { Text("没有可写知识库，请在 ima 检查权限。") }
            Menu(library?.label ?? "选择可写个人知识库") {
                ForEach(libraries) { item in
                    Button(item.label) {
                        resetTarget()
                        library = item
                    }
                }
            }
            if let library {
                Picker("操作", selection: $append) {
                    Text("新建笔记").tag(false)
                    Text("追加到指定笔记").tag(true)
                }.pickerStyle(.segmented)
                    .onChange(of: append) { _, _ in clearSelection() }
                if append {
                    Button("读取库内笔记") {
                        clearSelection()
                        perform {
                            media = try await client.media(in: library.id)
                            if media.isEmpty { message = "没有可追加的笔记，可切换为新建。" }
                        }
                    }
                    if !media.isEmpty {
                        Text("部分条目需选中后核验笔记类型和本人权限。").font(.footnote)
                        Menu(selected?.label ?? "选择本人笔记") {
                            ForEach(media) { item in
                                Button(item.label) {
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
                                }
                            }
                        }
                    }
                } else {
                    TextField("笔记名称", text: $title)
                        .onChange(of: title) { _, _ in preview = nil; confirmed = false }
                }
            }
        }
    }

    private var targetTitle: String {
        append ? (selected?.name ?? "") : title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var authorization: some View {
        Section {
            LabeledContent("范围", value: "\(batch.scope) · \(batch.entries.count) 条")
            ForEach(batch.materials) { material in
                Toggle("允许上传选文和上下文 · " + material.title, isOn: Binding(
                    get: { permissions[material.id] != nil },
                    set: { permissions[material.id] = $0 ? "" : nil }
                ))
                if permissions[material.id] != nil {
                    TextField("必要的作者与出处", text: Binding(
                        get: { permissions[material.id] ?? "" }, set: { permissions[material.id] = $0 }
                    ))
                }
            }
            Button("预览上传内容") {
                perform {
                    try VocabularyExport.checkSensitive([targetTitle])
                    let snapshot = batch, grants = permissions
                    preview = try await Task.detached { try snapshot.imaPreview(permissions: grants) }.value
                }
            }.disabled(targetTitle.isEmpty || permissions.count != batch.materials.count)
        } footer: {
            Text("上传授权与文件导出分开确认。请先核对课程、手填内容和备注的权限。")
        }
        .onChange(of: permissions) { _, _ in preview = nil; confirmed = false }
    }

    private func review(_ preview: IMAPreview) -> some View {
        Section("提交前核对") {
            Text(library?.label ?? "")
            Text((append ? "追加 · " : "新建 · ") + (selected?.label ?? targetTitle))
            Text("本次不上传音频、源文件和内部定位数据。正文附有唯一批次标识，用于回读防重。")
            if !preview.omitted.isEmpty {
                Text("许可待核，已排除 " + preview.omitted.joined(separator: "、")).foregroundStyle(.orange)
            }
            DisclosureGroup("查看完整正文") {
                Text(verbatim: preview.body).font(.footnote).textSelection(.enabled)
            }
            Toggle("我确认这是本人的私人库，并有权上传以上内容", isOn: $confirmed)
            Button(append ? "追加到指定笔记" : "新建笔记并入库") { confirmWrite = true }
                .disabled(!confirmed)
        }
    }

    private func recovery(_ record: IMAReceipt, client: IMAClient) -> some View {
        Section("上次写入尚未核实") {
            Text(record.library.label)
            Text(record.title)
            Text(record.marker).font(.caption).textSelection(.enabled)
            if record.phase == .readyToAdd {
                Text("笔记已创建，尚未加入知识库。请确认上述目标仍是本人的私人库。")
                Button("仅将已有笔记加入该库") { resume(record, client: client, add: true) }
            } else {
                Text("请先回读核对。未能确认时请在 ima 搜索批次标识，切勿重复写入。")
                Button("只回读，不重新写入") { resume(record, client: client, add: false) }
            }
        }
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
