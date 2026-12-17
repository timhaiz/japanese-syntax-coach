import SwiftUI

struct PracticeEntryView: View {
    @ObservedObject var store: LearningStore
    @State private var selectedID: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeVisualStyle.sectionSpacing) {
                if let course = store.textbook, let current = store.activeCurrentLesson() {
                    let available = course.lessons.filter { store.isLessonUnlocked($0.id, in: course) }
                    let scene = available.first { $0.id == selectedID } ?? current
                    let questions = LearningStore.orderedQuestions(for: scene.id, in: course)
                    let prompts = DictationPrompt.make(for: scene, textbookID: course.id)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("情境练习").font(.subheadline.bold()).foregroundStyle(HomeVisualStyle.accentInk)
                            Spacer()
                            if available.count > 1 {
                                Menu {
                                    ForEach(available, id: \.id) { option in
                                        Button {
                                            selectedID = option.id
                                        } label: {
                                            if option.id == scene.id {
                                                Label(option.title, systemImage: "checkmark")
                                            } else { Text(option.title) }
                                        }
                                    }
                                } label: {
                                    Label("切换情境", systemImage: "arrow.left.arrow.right")
                                        .font(.subheadline)
                                }
                            }
                        }
                        Text(scene.title).font(.title.bold())
                        Text(scene.goal)
                        NavigationLink {
                            LessonView(store: store, lesson: scene, questions: questions)
                        } label: {
                            Text("开始练习 · \(questions.count) 题")
                                .font(.headline).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("startScenePractice")
                    }
                    .homeCardStyle()

                    if !prompts.isEmpty {
                        NavigationLink {
                            DictationView(store: store, prompts: prompts)
                        } label: {
                            action("听写组句", detail: "听日语发音，把词语排成完整的句子", symbol: "headphones")
                        }
                        .buttonStyle(.plain)
                    }
                    NavigationLink {
                        LessonGrammarDetailView(store: store, textbook: course, lesson: scene)
                    } label: {
                        action("例句与用法", detail: "听例句，查看句型、译文和讲解", symbol: "waveform")
                    }
                    .buttonStyle(.plain)

                    let completed = store.textbookCompletedLessonCount(for: course)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("已完成 \(completed) / \(course.lessons.count) 个情境").font(.subheadline.bold())
                        SwiftUI.ProgressView(value: Double(completed), total: Double(course.lessons.count))
                        if completed < course.lessons.count {
                            Text("完成当前情境的练习后，就能进入下一个情境。")
                                .font(.footnote).foregroundStyle(HomeVisualStyle.secondaryInk)
                        }
                    }
                    .homeCardStyle()
                } else if let error = store.textbookError {
                    Text(error)
                    Button("重新加载") { Task { await store.loadStudyState() } }
                } else {
                    SwiftUI.ProgressView("正在读取练习内容…")
                }
            }
            .padding(HomeVisualStyle.screenPadding)
        }
        .homeScreenChrome()
        .navigationTitle("日语练习")
        .onChange(of: store.activeCurrentLesson()?.id) { _ in selectedID = nil }
    }

    private func action(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(HomeVisualStyle.accentInk)
                .frame(width: 48, height: 48).background(HomeVisualStyle.mint, in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(HomeVisualStyle.secondaryInk)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(HomeVisualStyle.secondaryInk)
        }
        .homeCardStyle()
    }
}
