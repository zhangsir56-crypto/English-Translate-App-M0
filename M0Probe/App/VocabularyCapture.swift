import SwiftUI
import SwiftData

extension VocabularyKind {
    var title: String {
        switch self {
        case .word: return "单词"
        case .phrase: return "短语"
        case .sentence: return "句子"
        }
    }

    static func suggested(for text: String) -> Self {
        if let last = text.last, ".!?。！？".contains(last) { return .sentence }
        let count = text.split(whereSeparator: \.isWhitespace).count
        return count == 1 ? .word : (count > 7 ? .sentence : .phrase)
    }
}

// Only the current selection's local results can supply fields. Online replies stay in their views.
struct QueryLexicon: Sendable {
    let text: String
    let entry: WiktionaryEntry?
    let unavailable: Bool
    let pronunciation: LocalPronunciation?

    init(_ text: String) {
        self.text = text
        do {
            entry = try WiktionaryEntry.lookup(text)
            unavailable = false
        } catch {
            entry = nil
            unavailable = true
        }
        if text.utf16.count <= 256 && !text.contains(where: \.isWhitespace) {
            pronunciation = try? LocalPronunciation.lookup(text)
        } else {
            pronunciation = nil
        }
    }

    static func parse(_ raw: String) -> (pos: String?, body: String) {
        if let separator = raw.range(of: " · ") {
            let prefix = String(raw[..<separator.lowerBound])
            let body = String(raw[separator.upperBound...])
            if (1...8).contains(prefix.count), !prefix.contains(" "), !body.isEmpty {
                return (prefix, body)
            }
        }
        return (nil, raw)
    }

    private var credit: VocabularyCredit? {
        guard let entry, let url = entry.url else { return nil }
        return .wiktionary(headword: entry.headword, revision: entry.revision,
                           source: url.absoluteString, license: "CC BY-SA 4.0", changes: "中文节译、简化与整理")
    }

    var ipa: VocabularyField? {
        if let entry, entry.match == .exact, let value = entry.usIPA, !value.isEmpty, let credit {
            return VocabularyField(text: value, credit: credit)
        }
        guard let readings = pronunciation?.readings, !readings.isEmpty else { return nil }
        return VocabularyField(text: readings.map { "/\($0)/" }.joined(separator: "、"), credit: .cmudict)
    }

    enum Choice: Hashable {
        case original, pronunciation, definition(Int)
    }

    func apply(_ choice: Choice, to draft: inout VocabularyDraft) -> Bool {
        guard draft.selection.text == text else { return false }
        switch choice {
        case .original: return true
        case .pronunciation:
            guard let ipa else { return false }
            draft.usIPA = ipa
        case .definition(let index):
            guard let entry, entry.senses.indices.contains(index), let credit else { return false }
            let sense = Self.parse(entry.senses[index])
            draft.translation = VocabularyField(text: sense.body, credit: credit)
            if let pos = sense.pos, pos != "词性暂未提供" {
                draft.partOfSpeech = VocabularyField(text: pos, credit: credit)
            }
            draft.usIPA = ipa
        }
        return true
    }
}

struct VocabularyCaptureSection: View {
    let selection: QuerySelection
    let lessonID: UUID
    let lessonTitle: String
    let transcript: VocabularyTranscript?
    let lexicon: QueryLexicon?
    @Environment(\.modelContext) private var context
    @State private var overrideKind: VocabularyKind?
    @State private var choice = QueryLexicon.Choice.original
    @State private var skipped = false
    @State private var result: VocabularyStore.SaveResult?
    @State private var failure: String?

    private var kind: VocabularyKind { overrideKind ?? .suggested(for: selection.text) }

    var body: some View {
        Section {
            if let result {
                switch result {
                case .inserted: Label("已加入生词本", systemImage: "bookmark.fill")
                case .existing: Label("已收藏，保留原有内容", systemImage: "checkmark.circle")
                }
            } else if skipped {
                Button("加入生词本？") { skipped = false }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("加入生词本？", systemImage: "bookmark").font(.headline)
                        Spacer()
                        Picker("类型", selection: Binding(get: { kind }, set: { overrideKind = $0 })) {
                            ForEach(VocabularyKind.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                    }
                    options
                    Text("Azure 和有道的保存许可待确认，暂不收录其结果。可在生词本补译。")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                    if let failure { Text(failure).font(.footnote).foregroundStyle(AppTheme.warning) }
                    HStack {
                        Button("暂不保存") { skipped = true }.buttonStyle(.borderless)
                        Spacer()
                        Button("保存", action: save)
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("saveVocabulary")
                    }
                }
                .font(.subheadline)
            }
        }
        .listRowBackground(AppTheme.card)
    }

    @ViewBuilder private var options: some View {
        if let lexicon, lexicon.ipa != nil || lexicon.entry?.senses.isEmpty == false {
            Picker("保存内容", selection: $choice) {
                Text("仅存原文").tag(QueryLexicon.Choice.original)
                if let ipa = lexicon.ipa {
                    Text("原文与美式音标 \(ipa.text)").tag(QueryLexicon.Choice.pronunciation)
                }
                if let entry = lexicon.entry {
                    Section("Wiktionary · \(entry.headword)") {
                        ForEach(entry.senses.indices, id: \.self) { index in
                            Text(entry.senses[index]).tag(QueryLexicon.Choice.definition(index))
                        }
                    }
                }
            }
            .pickerStyle(.menu)
            .accessibilityHint("可选仅存原文、可用的离线释义或音标")
            if case .definition(let index) = choice, let entry = lexicon.entry, entry.senses.indices.contains(index) {
                Text("Wiktionary · \(entry.headword) · \(entry.senses[index])")
                if let hint = entry.match.explanation { Text(hint).font(.caption) }
            }
            if choice != .original, let ipa = lexicon.ipa {
                Text("美式音标 · \(ipa.credit == .cmudict ? "CMUdict" : "Wiktionary") \(ipa.text)")
                    .font(.caption)
            }
        } else {
            Text(lexicon == nil ? "可先存原文，正在读取离线词典…" : "仅存原文").font(.footnote)
        }
    }

    private func save() {
        guard var draft = VocabularyDraft(kind: kind, lessonID: lessonID, lessonTitle: lessonTitle,
                                          selection: selection, transcript: transcript) else {
            failure = "选文位置已失效，请重新选取。"
            return
        }
        guard choice == .original || lexicon?.apply(choice, to: &draft) == true else {
            failure = "离线释义已变化，请重新选择或仅存原文。"
            return
        }
        do {
            result = try VocabularyStore(container: context.container).save(draft)
        } catch {
            failure = "未能保存，请检查存储空间后重试。\(error.localizedDescription)"
        }
    }
}
