import SwiftUI

struct DictionarySections: View {
    let text: String
    @State private var started = false
    @State private var localEntry: WiktionaryEntry?
    @State private var localLoading = false
    @State private var localUnavailable = false
    @State private var request: UUID?
    @State private var reply: DictionaryReply?
    @State private var failure: String?

    var body: some View {
        Section {
            if !started {
                Button("查词典", action: lookup)
                    .accessibilityIdentifier("lookupDictionary")
            } else if localLoading {
                ProgressView("正在查找离线词条…")
            } else if let entry = localEntry {
                OfflineEntryView(entry: entry)
                if text.lowercased() == "saw", entry.headword == "see" {
                    Text("注意，saw 也可以独立表示“锯子”或“用锯切割”。")
                        .font(.subheadline)
                }
            } else {
                Text(localUnavailable ? "离线词包无法读取" : (text.utf16.count > 256 ? "选文过长，请缩小选区。" : "离线词包未找到匹配项"))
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
            if text.utf16.count <= 256 && !text.contains(where: \.isWhitespace) {
                Section {
                    PronunciationContent(text: text)
                        .id(text)
                }
            }
            Section {
                if request != nil {
                    ProgressView("正在查询 Azure…")
                } else if let reply, let senses = reply.senses, let source = reply.source {
                    if senses.isEmpty {
                        Text("Azure 词典未收录该选区")
                        if !localUnavailable && !localLoading && localEntry == nil {
                            Text("两个来源均未找到匹配项，可在下方翻译完整选区。")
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
                Text("Azure Dictionary · 在线候选义")
            } footer: {
                Text("点按查看例句才会将对应词形和译义发送至 Azure，可能消耗额度。")
            }
        }
    }

    private func lookup() {
        guard request == nil else { return }
        if !started {
            started = true
            localLoading = true
            let original = text
            Task { @MainActor in
                defer { localLoading = false }
                do {
                    localEntry = try await Task.detached(priority: .userInitiated) {
                        try WiktionaryEntry.lookup(original)
                    }.value
                } catch {
                    localUnavailable = true
                }
            }
        }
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

private struct PronunciationContent: View {
    let text: String
    @State private var result: LocalPronunciation?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("本地音标 · CMUdict").font(.subheadline.bold())
            if let result {
                if result.readings.isEmpty {
                    Text("未收录该选词的读音。").foregroundStyle(.secondary)
                } else {
                    Text(text).font(.subheadline)
                    ForEach(result.readings, id: \.self) { reading in
                        Text("/\(reading)/").font(.title3).textSelection(.enabled)
                    }
                    if result.readings.count > 1 {
                        Text("多种可能读音，未按词性或语境排序。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("由美式发音数据换算。ˈ 表示主重音，ˌ 表示次重音，标记位置按规则估算。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                DisclosureGroup("CMUdict 来源与许可") {
                    Text(verbatim: result.license).font(.caption).textSelection(.enabled)
                }
            } else if failed {
                Text("本地音标库无法读取。").foregroundStyle(.secondary)
            } else {
                ProgressView("正在读取音标…")
            }
        }
        .task(id: text) {
            let word = text
            do {
                let entry = try await Task.detached(priority: .userInitiated) {
                    try LocalPronunciation.lookup(word)
                }.value
                guard !Task.isCancelled else { return }
                result = entry
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

private struct OfflineEntryView: View {
    let entry: WiktionaryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let explanation = entry.match.explanation {
                Label("相关词条 · " + entry.headword, systemImage: "arrow.triangle.branch")
                    .font(.headline).foregroundStyle(.orange)
                    .accessibilityIdentifier("relatedDictionaryEntry")
                Text(explanation).font(.subheadline)
            } else {
                Text(entry.headword).font(.headline)
            }
            Text("词典列出可能的含义。要了解本句意思，请使用选区翻译。")
                .font(.caption).foregroundStyle(.secondary)
        }
        ForEach(entry.senses.prefix(3).indices, id: \.self) { index in
            Text(entry.senses[index])
        }
        if entry.senses.count > 3 {
            DisclosureGroup("展开其他释义") {
                ForEach(entry.senses.dropFirst(3).indices, id: \.self) { index in
                    Text(entry.senses[index])
                }
            }
        }
        Text("词条美式 IPA · " + (entry.usIPA ?? "暂未提供"))
        DisclosureGroup("词条来源与许可") {
            if let url = entry.url {
                Link("Wiktionary 贡献者 · 查看原词条", destination: url)
            }
            if entry.revision == nil, let dataURL = URL(string: "https://kaikki.org/zhwiktionary/") {
                Link("Kaikki / Wiktextract · 2026-12-13 数据", destination: dataURL)
            }
            if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                Link("中文节译、简化与整理 · CC BY-SA 4.0", destination: license)
            }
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
