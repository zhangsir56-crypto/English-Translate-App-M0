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
        wiktionarySection
        if started {
            if text.utf16.count <= 256 && !text.contains(where: \.isWhitespace) {
                Section("本地音标 · CMUdict") {
                    PronunciationContent(text: text)
                        .id(text)
                }
                .listRowBackground(AppTheme.card)
            }
            azureSection
        }
    }

    private var wiktionarySection: some View {
        Section {
            if !started {
                Button(action: lookup) {
                    Label("查词典", systemImage: "character.book.closed")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(AppTheme.primaryGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: AppTheme.primaryShadow, radius: 6, y: 2)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("lookupDictionary")
            } else if localLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在查找离线词条…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .padding(.vertical, 4)
            } else if let entry = localEntry {
                OfflineEntryView(entry: entry)
                if text.lowercased() == "saw", entry.headword == "see" {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.warning)
                            .accessibilityHidden(true)
                        Text("注意，saw 也可以独立表示“锯子”或“用锯切割”。")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
                }
            } else if localUnavailable {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.warning)
                        .accessibilityHidden(true)
                    Text("离线词包无法读取")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
            } else {
                Label(text.utf16.count > 256 ? "选文过长，请缩小选区。" : "离线词包未找到匹配项",
                      systemImage: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        } header: {
            Text(started ? "Wiktionary · 离线节选" : "词典")
        } footer: {
            if !started {
                Text("同时查询离线词包和 Azure。仅向 Azure 发送选文，可能消耗额度。")
            }
        }
        .listRowBackground(AppTheme.card)
    }

    private var azureSection: some View {
        Section {
            if request != nil {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在查询 Azure…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else if let reply, let senses = reply.senses, let source = reply.source {
                if senses.isEmpty {
                    Label("Azure 词典未收录该选区", systemImage: "magnifyingglass")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !localUnavailable && !localLoading && localEntry == nil {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.primary)
                                .accessibilityHidden(true)
                            Text("两个来源均未找到匹配项，可在下方翻译完整选区。")
                                .font(.footnote)
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                        .padding(.vertical, 2)
                    }
                } else {
                    ForEach(senses.indices, id: \.self) { index in
                        AzureSenseRow(sense: senses[index], source: source)
                    }
                    Label("美式 IPA · 暂未提供", systemImage: "waveform")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else if let failure {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.warning)
                        .accessibilityHidden(true)
                    Text(failure)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
                if text.utf16.count <= 100 {
                    Button(action: lookup) {
                        Label("重试 Azure 查词", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.primary)
                    }
                    .buttonStyle(.bordered)
                }
            }
        } header: {
            Text("Azure Dictionary · 在线候选义")
        } footer: {
            Text("点按查看例句才会将对应词形和译义发送至 Azure，可能消耗额度。")
        }
        .listRowBackground(AppTheme.card)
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
            if let result {
                if result.readings.isEmpty {
                    Label("未收录该选词的读音。", systemImage: "speaker.slash")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text(text)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.textSecondary)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(result.readings, id: \.self) { reading in
                            AppTheme.ipaBadge("/\(reading)/", local: true)
                        }
                    }
                    if result.readings.count > 1 {
                        Text("多种可能读音，未按词性或语境排序。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("由美式发音数据换算。ˈ 表示主重音，ˌ 表示次重音，标记位置按规则估算。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                DisclosureGroup("CMUdict 来源与许可") {
                    Text(verbatim: result.license)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .font(.footnote)
            } else if failed {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("本地音标库无法读取。")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在读取音标…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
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
        VStack(alignment: .leading, spacing: 8) {
            if let explanation = entry.match.explanation {
                VStack(alignment: .leading, spacing: 4) {
                    Label("相关词条 · " + entry.headword, systemImage: "arrow.triangle.branch")
                        .font(.headline)
                        .foregroundStyle(AppTheme.warning)
                        .accessibilityIdentifier("relatedDictionaryEntry")
                    Text(explanation)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
            } else {
                Text(entry.headword)
                    .font(.headline)
                    .fontDesign(.rounded)
                    .foregroundStyle(AppTheme.textPrimary)
            }

            HStack(alignment: .center, spacing: 8) {
                Text("词条美式 IPA")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.textSecondary)
                if let ipa = entry.usIPA {
                    AppTheme.ipaBadge(ipa, local: false)
                } else {
                    Text("暂未提供")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }

            Text("词典列出可能的含义。要了解本句意思，请使用选区翻译。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)

        ForEach(entry.senses.prefix(3).indices, id: \.self) { index in
            OfflineSenseRow(number: index + 1, raw: entry.senses[index])
        }

        if entry.senses.count > 3 {
            DisclosureGroup("展开其他释义（余 \(entry.senses.count - 3) 条）") {
                ForEach(entry.senses.dropFirst(3).indices, id: \.self) { index in
                    OfflineSenseRow(number: index + 1, raw: entry.senses[index])
                }
            }
            .font(.footnote)
        }

        DisclosureGroup("词条来源与许可") {
            if let url = entry.url {
                Link("Wiktionary 贡献者 · 查看原词条", destination: url)
                    .font(.footnote)
            }
            if entry.revision == nil, let dataURL = URL(string: "https://kaikki.org/zhwiktionary/") {
                Link("Kaikki / Wiktextract · 2026-12-13 数据", destination: dataURL)
                    .font(.footnote)
            }
            if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                Link("中文节译、简化与整理 · CC BY-SA 4.0", destination: license)
                    .font(.footnote)
            }
        }
        .font(.footnote)
    }
}

private struct OfflineSenseRow: View {
    let number: Int
    let raw: String

    private var parsed: (pos: String?, body: String) {
        if let separator = raw.range(of: " · ") {
            let prefix = String(raw[..<separator.lowerBound])
            let body = String(raw[separator.upperBound...])
            if (1...8).contains(prefix.count), !prefix.contains(" "), !body.isEmpty {
                return (prefix, body)
            }
        }
        return (nil, raw)
    }

    var body: some View {
        let sense = parsed
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                if let pos = sense.pos {
                    let missing = pos == "词性暂未提供"
                    Text(pos)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(missing ? AppTheme.textSecondary : AppTheme.primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(missing ? AppTheme.pillBackground : AppTheme.primarySoft, in: Capsule())
                }
                Text(sense.body)
                    .font(.subheadline)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct AzureSenseRow: View {
    let sense: DictionaryReply.Sense
    let source: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(sense.meaning)
                    .font(.headline)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                Text(sense.pos ?? "词性暂未提供")
                    .font(.caption.weight(.medium))
                    .fixedSize()
                    .foregroundStyle(sense.pos == nil ? AppTheme.textSecondary : AppTheme.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(sense.pos == nil ? AppTheme.pillBackground : AppTheme.primarySoft, in: Capsule())
            }
            if let target = sense.target {
                DictionaryExamples(source: source, target: target)
            } else {
                Text("例句暂未提供")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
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
            if examples.isEmpty {
                Text("暂未提供例句")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(examples.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(examples[i].source)
                                .font(.subheadline)
                                .textSelection(.enabled)
                            Text(examples[i].target)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(AppTheme.primary.opacity(0.45))
                                .frame(width: 2)
                        }
                    }
                }
                .padding(.top, 2)
            }
        } else if loading {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在查询例句…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            if let failure {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(failure)
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
            }
            Button {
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
            } label: {
                Label(failure == nil ? "查看例句" : "重试例句",
                      systemImage: failure == nil ? "text.quote" : "arrow.clockwise")
                    .font(.footnote.weight(.medium))
            }
            .buttonStyle(.borderless)
        }
    }
}
