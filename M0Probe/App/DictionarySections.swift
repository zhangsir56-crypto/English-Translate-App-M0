import SwiftUI

struct DictionarySections: View {
    let text: String
    @State private var started = false
    @State private var request: UUID?
    @State private var reply: DictionaryReply?
    @State private var failure: String?

    var body: some View {
        Section {
            if !started {
                Button("查词典", action: lookup)
                    .accessibilityIdentifier("lookupDictionary")
            } else if let entry = WiktionaryEntry.lookup(text) {
                ForEach(entry.senses.indices, id: \.self) { index in
                    Text(entry.senses[index])
                }
                Text("美式 IPA · " + (entry.usIPA ?? "暂未提供"))
                if let url = entry.url {
                    Link("Wiktionary 贡献者 · 词条原版", destination: url)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                    Link("中文节译与整理 · CC BY-SA 4.0", destination: license)
                }
            } else {
                Text(WiktionaryEntry.entries == nil ? "离线词包无法读取" : "本地词包未收录该选区")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(started ? "Wiktionary · 离线节选" : "词典")
        } footer: {
            if !started {
                Text("同时查询离线词包和 Azure。仅向 Azure 发送选文，可能消耗额度。")
            }
        }
        if started {
            Section {
                if request != nil {
                    ProgressView("正在查询 Azure…")
                } else if let reply, let senses = reply.senses, let source = reply.source {
                    if senses.isEmpty {
                        Text("Azure 词典未收录该选区")
                        if WiktionaryEntry.entries != nil && WiktionaryEntry.lookup(text) == nil {
                            Text("两个来源均未收录，可在下方翻译完整选区。")
                        }
                    } else {
                        ForEach(senses.indices, id: \.self) { index in
                            let sense = senses[index]
                            VStack(alignment: .leading, spacing: 6) {
                                Text(sense.meaning).font(.headline)
                                Text("词性 · " + (sense.pos ?? "暂未提供")).foregroundStyle(.secondary)
                                if let target = sense.target {
                                    DictionaryExamples(source: source, target: target)
                                } else {
                                    Text("例句暂未提供").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Text("美式 IPA · 暂未提供").foregroundStyle(.secondary)
                    }
                } else if let failure {
                    Text(failure).foregroundStyle(.secondary)
                    if text.utf16.count <= 100 {
                        Button("重试 Azure 查词", action: lookup)
                    }
                }
            } header: {
                Text("Azure Dictionary · 在线")
            } footer: {
                Text("点按查看例句才会将对应词形和译义发送至 Azure，可能消耗额度。")
            }
        }
    }

    private func lookup() {
        guard request == nil else { return }
        started = true
        guard text.utf16.count <= 100 else {
            failure = "Azure 查词最多支持 100 个 UTF-16 单元，请缩小选区或使用下方翻译。"
            return
        }
        let id = UUID()
        request = id
        failure = nil
        Task { @MainActor in
            guard request == id else { return }
            do {
                let result = try await CloudTranscription.shared.dictionary(text)
                guard request == id else { return }
                reply = result
            } catch {
                guard request == id else { return }
                failure = error.localizedDescription
            }
            request = nil
        }
    }
}

private struct DictionaryExamples: View {
    let source: String
    let target: String
    @State private var loading = false
    @State private var examples: [DictionaryReply.Example]?
    @State private var failure: String?

    var body: some View {
        if let examples {
            if examples.isEmpty { Text("暂未提供例句").foregroundStyle(.secondary) }
            ForEach(examples.indices, id: \.self) { i in
                Text(examples[i].source)
                Text(examples[i].target).foregroundStyle(.secondary)
            }
        } else if loading {
            ProgressView("正在查询例句…")
        } else {
            if let failure { Text(failure).foregroundStyle(.secondary) }
            Button(failure == nil ? "查看例句" : "重试例句") {
                guard !loading else { return }
                loading = true
                Task { @MainActor in
                    defer { loading = false }
                    do {
                        let result = try await CloudTranscription.shared.dictionary(source, translation: target)
                        examples = result.examples
                    } catch {
                        failure = error.localizedDescription
                    }
                }
            }
            .buttonStyle(.borderless)
        }
    }
}
