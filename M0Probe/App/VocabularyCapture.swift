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
                savedStateView(result)
            } else if skipped {
                skippedStateView
            } else {
                captureCardView
            }
        }
        .listRowBackground(AppTheme.card)
    }

    private func savedStateView(_ result: VocabularyStore.SaveResult) -> some View {
        let inserted: Bool
        switch result {
        case .inserted: inserted = true
        case .existing: inserted = false
        }
        return HStack(spacing: 12) {
            Image(systemName: inserted ? "bookmark.fill" : "checkmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(inserted ? AppTheme.secondary : AppTheme.primary)
                .frame(width: 34, height: 34)
                .background(
                    inserted ? AppTheme.secondarySoft : AppTheme.primarySoft,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(inserted ? "已加入生词本" : "已收藏，保留原有内容")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text(inserted ? "已离线保存，可在生词本中查看、补译或回溯来源。" : "该语境下的同一选文已收藏，未覆盖原有译文与备注。")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private var skippedStateView: some View {
        Button {
            skipped = false
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "bookmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.primary)
                    .frame(width: 28, height: 28)
                    .background(AppTheme.primarySoft, in: Circle())
                    .accessibilityHidden(true)
                Text("加入生词本？")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("加入生词本？")
    }

    private var captureCardView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.primary)
                    .frame(width: 26, height: 26)
                    .background(AppTheme.primarySoft, in: Circle())
                    .accessibilityHidden(true)
                Text("加入生词本？")
                    .font(.headline)
                    .fontDesign(.rounded)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer(minLength: 8)
                kindMenu
            }

            options

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.top, 1)
                    .accessibilityHidden(true)
                Text("Azure 和有道的保存许可待确认，暂不收录其结果。可在生词本补译。")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }

            if let failure {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(AppTheme.warning)
                        .accessibilityHidden(true)
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
            }

            HStack(spacing: 10) {
                Button {
                    skipped = true
                } label: {
                    Text("暂不保存")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(AppTheme.pillBackground, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("暂不保存")

                Spacer(minLength: 8)

                Button(action: save) {
                    HStack(spacing: 6) {
                        Image(systemName: "bookmark.fill")
                            .font(.caption.weight(.semibold))
                            .accessibilityHidden(true)
                        Text("保存")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 38)
                    .background(AppTheme.primaryGradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .shadow(color: AppTheme.primaryShadow, radius: 6, y: 2)
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("保存")
                .accessibilityIdentifier("saveVocabulary")
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 2)
    }

    private var kindMenu: some View {
        Menu {
            ForEach(VocabularyKind.allCases, id: \.self) { option in
                Button {
                    overrideKind = option
                } label: {
                    if kind == option {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                ZStack {
                    Text("短语")
                        .hidden()
                        .accessibilityHidden(true)
                    Text(kind.title)
                }
                .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(AppTheme.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(AppTheme.primarySoft, in: Capsule())
            .clipShape(Capsule())
            .contentShape(Capsule())
            .contentShape(.contextMenuPreview, Capsule())
            .fixedSize()
        }
        .buttonStyle(.plain)
        .menuOrder(.fixed)
        .accessibilityLabel("类型")
        .accessibilityValue(kind.title)
    }

    @ViewBuilder private var options: some View {
        if let lexicon, lexicon.ipa != nil || lexicon.entry?.senses.isEmpty == false {
            Menu {
                Button {
                    choice = .original
                } label: {
                    menuChoiceLabel("仅存原文", selected: choice == .original)
                }
                if let ipa = lexicon.ipa {
                    Button {
                        choice = .pronunciation
                    } label: {
                        menuChoiceLabel("原文与美式音标 \(ipa.text)", selected: choice == .pronunciation)
                    }
                }
                if let entry = lexicon.entry, !entry.senses.isEmpty {
                    Section("Wiktionary · \(entry.headword)") {
                        ForEach(entry.senses.indices, id: \.self) { index in
                            Button {
                                choice = .definition(index)
                            } label: {
                                menuChoiceLabel(entry.senses[index], selected: choice == .definition(index))
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text("保存内容")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize()
                    Spacer(minLength: 8)
                    Text(choiceSummary(lexicon))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.textPrimary)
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
            .buttonStyle(.plain)
            .menuOrder(.fixed)
            .accessibilityLabel("保存内容")
            .accessibilityValue(choiceSummary(lexicon))
            .accessibilityHint("可选仅存原文、可用的离线释义或音标")

            choicePreview(lexicon)
        } else if lexicon == nil {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("可先存原文，正在读取离线词典…")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.elevated, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
        } else {
            HStack(spacing: 6) {
                Image(systemName: "text.quote")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .accessibilityHidden(true)
                Text("仅存原文")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.elevated, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
        }
    }

    @ViewBuilder
    private func choicePreview(_ lexicon: QueryLexicon) -> some View {
        let hasDefinition: Bool = {
            if case .definition(let index) = choice, let entry = lexicon.entry {
                return entry.senses.indices.contains(index)
            }
            return false
        }()
        let showsIPA = choice != .original && lexicon.ipa != nil

        if hasDefinition || showsIPA {
            VStack(alignment: .leading, spacing: 8) {
                if case .definition(let index) = choice, let entry = lexicon.entry, entry.senses.indices.contains(index) {
                    let sense = QueryLexicon.parse(entry.senses[index])
                    HStack(spacing: 6) {
                        Text("Wiktionary · \(entry.headword)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        if let pos = sense.pos, pos != "词性暂未提供" {
                            AppTheme.statusPill(pos, foreground: AppTheme.primary, background: AppTheme.primarySoft)
                        }
                    }
                    Text(sense.body)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let hint = entry.match.explanation {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.warning)
                                .padding(.top, 2)
                                .accessibilityHidden(true)
                            Text(hint)
                                .font(.caption)
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                if showsIPA, let ipa = lexicon.ipa {
                    let isLocal = ipa.credit == .cmudict
                    let sourceLabel = Text(isLocal ? "本地音标 · CMUdict" : "Wiktionary 美式 IPA")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .fixedSize()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            AppTheme.ipaBadge(ipa.text, local: isLocal)
                            sourceLabel
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            AppTheme.ipaBadge(ipa.text, local: isLocal)
                            sourceLabel
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.elevated, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                    .strokeBorder(AppTheme.border, lineWidth: 0.75)
            )
        }
    }

    @ViewBuilder
    private func menuChoiceLabel(_ title: String, selected: Bool) -> some View {
        if selected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    private func choiceSummary(_ lexicon: QueryLexicon) -> String {
        switch choice {
        case .original:
            return "仅存原文"
        case .pronunciation:
            return lexicon.ipa == nil ? "仅存原文" : "原文与美式音标"
        case .definition(let index):
            guard let entry = lexicon.entry, entry.senses.indices.contains(index) else { return "仅存原文" }
            let sense = QueryLexicon.parse(entry.senses[index])
            if let pos = sense.pos, pos != "词性暂未提供" {
                return "\(pos) · \(sense.body)"
            }
            return sense.body
        }
    }

    private func save() {
        failure = nil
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
