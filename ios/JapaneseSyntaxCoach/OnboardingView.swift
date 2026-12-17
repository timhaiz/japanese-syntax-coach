import SwiftUI

enum PracticeIntroduction: String, CaseIterable, Identifiable {
    case structure, listen, practice, feedback
    var id: Self { self }
    var title: String {
        switch self {
        case .structure: return "从生活情境开始"
        case .listen: return "先听一句日语"
        case .practice: return "选词，再组句"
        case .feedback: return "对照答案，复习错题"
        }
    }
    var caption: String {
        switch self {
        case .structure: return "在社区电台报到时，怎么说明自己负责早上的广播？"
        case .listen: return "点扬声器听第一课的例句。进入课程后还可以听写组句。"
        case .practice: return "练习时选择合适的助词，或把词语排成一句完整的日语。"
        case .feedback: return "提交后查看标准答案和提示，再到错题本练习需要巩固的题目。"
        }
    }
    var symbol: String {
        switch self {
        case .structure: return "mic"
        case .listen: return "speaker.wave.2"
        case .practice: return "text.word.spacing"
        case .feedback: return "checkmark.circle"
        }
    }
}

struct OnboardingView: View {
    let onFinished: () -> Void
    @State private var page = PracticeIntroduction.structure
    @StateObject private var player = JapaneseSpeechPlayer()
    private let example = "私は朝の放送の係です。"

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("\((PracticeIntroduction.allCases.firstIndex(of: page) ?? 0) + 1) / 4")
                Spacer()
                Button("跳过", action: onFinished)
            }
            .font(.subheadline.weight(.semibold))
            TabView(selection: $page) {
                ForEach(PracticeIntroduction.allCases) { slide in
                    VStack(alignment: .leading, spacing: 22) {
                        Spacer()
                        Image(systemName: slide.symbol)
                            .font(.system(size: 45))
                            .foregroundStyle(HomeVisualStyle.accent)
                        Text(slide.title).font(.largeTitle.bold())
                        Text(slide.caption).font(.body)
                        VStack(alignment: .leading, spacing: 12) {
                            Text("社区电台报到").font(.subheadline.weight(.semibold))
                            Text(slide == .practice ? "私 ___ 朝の放送の係です。" : example)
                                .font(.title3)
                            if slide == .listen {
                                Button { player.speak(example, textbookID: "builtin-japanese-syntax") } label: {
                                    Label("朗读例句", systemImage: "speaker.wave.2")
                                }
                            } else {
                                Text(slide == .feedback ? "提示：用「は」把自己设为话题。" : "我负责早上的广播。")
                                    .foregroundStyle(HomeVisualStyle.secondaryInk)
                            }
                        }
                        .homeCardStyle()
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                    .tag(slide)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            Button(page == .feedback ? "开始学习" : "下一步") {
                let pages = PracticeIntroduction.allCases
                if let index = pages.firstIndex(of: page), index + 1 < pages.count {
                    withAnimation { page = pages[index + 1] }
                } else { onFinished() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(24)
        .tint(HomeVisualStyle.accent)
        .foregroundStyle(HomeVisualStyle.ink)
        .background(HomeVisualStyle.canvas.ignoresSafeArea())
        .preferredColorScheme(.light)
        .onDisappear { player.stop() }
    }
}
