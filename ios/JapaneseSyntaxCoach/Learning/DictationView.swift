import SwiftUI

struct DictationPrompt: Identifiable {
    let id: Int
    let audioText: String
    let answer: String
    let candidates: [WordToken]

    @MainActor
    static func make(for lesson: TextbookLesson, textbookID: String?) -> [Self] {
        var seen = Set<String>()
        return lesson.grammar.enumerated().compactMap { index, point in
            guard JapaneseSpeechPlayer.bundledAudioURL(for: point.example, textbookID: textbookID) != nil else { return nil }
            let sentence = JapaneseSpeechPlayer.extractJapaneseSentence(from: point.example)
            let key = AnswerEvaluator.normalizeAnswer(sentence)
            let candidates = WordTokenizer.create(questionID: "dictation-\(lesson.id)-\(index)", answer: sentence)
            guard Set(candidates.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }).count > 1,
                  seen.insert(key).inserted else { return nil }
            return Self(id: index, audioText: point.example, answer: sentence, candidates: candidates)
        }
    }

    func matches(_ attempt: String) -> Bool {
        AnswerEvaluator.normalizeAnswer(attempt) == AnswerEvaluator.normalizeAnswer(answer)
    }
}

struct DictationView: View {
    @ObservedObject var store: LearningStore
    @ObservedObject private var player = JapaneseSpeechPlayer.shared
    @AppStorage("nihongo.kana.enabled") private var showKana = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var activePrompts: [DictationPrompt] = []
    @State private var wrongPrompts: [DictationPrompt] = []
    @State private var index = 0
    @State private var selection = WordTokenSelection()
    @State private var result: Bool?
    @State private var correctCount = 0
    let prompts: [DictationPrompt]

    private var currentPrompts: [DictationPrompt] {
        activePrompts.isEmpty ? prompts : activePrompts
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let prompt = currentPrompts.indices.contains(index) ? currentPrompts[index] : nil {
                    Text("第 \(index + 1) / \(currentPrompts.count) 题")
                        .font(.subheadline.weight(.semibold))
                    SwiftUI.ProgressView(value: Double(index), total: Double(currentPrompts.count))
                    exercise(prompt)
                } else {
                    completionCard
                }
            }
            .padding(HomeVisualStyle.screenPadding)
        }
        .homeScreenChrome()
        .navigationTitle("听写组句")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if activePrompts.isEmpty {
                activePrompts = prompts
            }
        }
        .onDisappear { player.stop() }
        .onChange(of: scenePhase) { if $0 != .active { player.stop() } }
    }

    private var completionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("听写完成", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(HomeVisualStyle.accent)
            Text("答对 \(correctCount) / \(currentPrompts.count) 题")
                .font(.title3.bold())
            if !wrongPrompts.isEmpty {
                Button("重练本轮错题（\(wrongPrompts.count) 题）") {
                    activePrompts = wrongPrompts
                    wrongPrompts = []
                    index = 0
                    correctCount = 0
                    selection.clear()
                    result = nil
                }
                .buttonStyle(.bordered)
                .tint(HomeVisualStyle.accent)
            }
            Button("完成") { dismiss() }
                .buttonStyle(.borderedProminent)
                .tint(HomeVisualStyle.accent)
        }
        .homeCardStyle()
    }

    private func exercise(_ prompt: DictationPrompt) -> some View {
        let isPlaying = player.speakingText == prompt.audioText
        return VStack(alignment: .leading, spacing: 16) {
            Button {
                player.speak(prompt.audioText, textbookID: store.textbook?.id ?? "builtin-japanese-syntax")
            } label: {
                Label(isPlaying ? "停止播放" : "播放音频", systemImage: isPlaying ? "stop.fill" : "speaker.wave.2.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(HomeVisualStyle.accent)

            WordTokenAnswerView(
                candidates: prompt.candidates,
                isSubmitted: result != nil,
                showKana: showKana,
                selection: $selection
            )

            if let result {
                Label(result ? "回答正确" : "词序有误", systemImage: result ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .font(.headline)
                    .foregroundStyle(result ? HomeVisualStyle.accentInk : .orange)
                Text("参考答案：\(WordTokenReadings.annotate(prompt.answer, enabled: showKana))")
                    .textSelection(.enabled)
                if showKana, let reading = JapaneseKanaHelper.readingHint(for: prompt.answer) {
                    Text("假名注音：\(reading)")
                        .font(.caption)
                        .foregroundStyle(HomeVisualStyle.secondaryInk)
                }
                if prompt.audioText != prompt.answer {
                    Text("完整例句：\(prompt.audioText)")
                        .font(.caption)
                        .foregroundStyle(HomeVisualStyle.secondaryInk)
                }
                Button(index + 1 == currentPrompts.count ? "查看结果" : "下一题") {
                    player.stop()
                    selection.clear()
                    self.result = nil
                    index += 1
                }
                .buttonStyle(.borderedProminent)
                .tint(HomeVisualStyle.accent)
            } else {
                Button("提交答案") {
                    guard result == nil, selection.selected.count == prompt.candidates.count else { return }
                    let matched = prompt.matches(selection.answer)
                    result = matched
                    if matched {
                        correctCount += 1
                    } else if !wrongPrompts.contains(where: { $0.id == prompt.id }) {
                        wrongPrompts.append(prompt)
                    }
                    store.recordDailyAnswer()
                }
                .buttonStyle(.borderedProminent)
                .tint(HomeVisualStyle.accent)
                .disabled(selection.selected.count != prompt.candidates.count)
            }
        }
        .homeCardStyle()
    }
}
