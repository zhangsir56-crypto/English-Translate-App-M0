import SwiftUI
import SwiftData

@main
struct M0ProbeApp: App {
    @UIApplicationDelegateAdaptor(TranscriptionAppDelegate.self) private var transcriptionDelegate
    private let container: Result<ModelContainer, Error>

    init() {
        container = Result { try ModelContainer(for: Lesson.self) }
    }

    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.arguments.contains("--m0-probe") {
                ProbeView()
            } else {
                switch container {
                case .success(let store):
                    MainTabView().modelContainer(store)
                case .failure(let error):
                    ContentUnavailableView("课程库暂时无法打开", systemImage: "externaldrive.badge.exclamationmark", description: Text(error.localizedDescription))
                }
            }
        }
    }
}

@MainActor
private struct MainTabView: View {
    @State private var selectedTab = 0
    private let notifications = TranscriptionNotifications.shared

    var body: some View {
        TabView(selection: $selectedTab) {
            LibraryView()
                .tabItem { Label("课程库", systemImage: "books.vertical") }
                .tag(0)

            VocabularyPlaceholderView()
                .tabItem { Label("生词本", systemImage: "bookmark") }
                .tag(1)

            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(2)
        }
        .onChange(of: notifications.pendingRoute, initial: true) { _, route in
            if route != nil { selectedTab = 0 }
        }
    }
}

private struct VocabularyPlaceholderView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("生词本即将上线", systemImage: "bookmark")
            } description: {
                Text("将在后续阶段支持长按查词收藏、语境回溯与多格式导出。")
            }
            .navigationTitle("生词本")
        }
    }
}
