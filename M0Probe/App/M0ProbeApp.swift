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
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system.rawValue
    @State private var selectedTab = 0
    @State private var hidesTabBar = false

    private var currentAppearance: AppAppearance {
        AppAppearance(rawValue: appearance) ?? .system
    }

    var body: some View {
        ZStack {
            LibraryView(
                onOpenNotification: { selectedTab = 0 },
                isShowingLesson: $hidesTabBar
            )
            .opacity(selectedTab == 0 ? 1 : 0)
            .allowsHitTesting(selectedTab == 0)
            .accessibilityHidden(selectedTab != 0)

            VocabularyPlaceholderView()
                .opacity(selectedTab == 1 ? 1 : 0)
                .allowsHitTesting(selectedTab == 1)
                .accessibilityHidden(selectedTab != 1)

            SettingsView(isActive: selectedTab == 2)
                .opacity(selectedTab == 2 ? 1 : 0)
                .allowsHitTesting(selectedTab == 2)
                .accessibilityHidden(selectedTab != 2)
        }
        .background(AppTheme.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !hidesTabBar {
                floatingTabBar
            }
        }
        .tint(AppTheme.primary)
        .preferredColorScheme(currentAppearance.colorScheme)
        .onAppear { currentAppearance.applyToWindows() }
        .onChange(of: appearance) { _, _ in
            currentAppearance.applyToWindows()
        }
    }

    private var floatingTabBar: some View {
        HStack(spacing: 6) {
            tabButton(tag: 0, label: "课程库", icon: "books.vertical", selectedIcon: "books.vertical.fill")
            tabButton(tag: 1, label: "生词本", icon: "bookmark", selectedIcon: "bookmark.fill")
            tabButton(tag: 2, label: "设置", icon: "gearshape", selectedIcon: "gearshape.fill")
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .background(AppTheme.elevated.opacity(0.75), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(AppTheme.border, lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 14, y: 6)
        .padding(.horizontal, 28)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private func tabButton(tag: Int, label: String, icon: String, selectedIcon: String) -> some View {
        let active = selectedTab == tag
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                selectedTab = tag
            }
        } label: {
            Image(systemName: active ? selectedIcon : icon)
                .font(.system(size: 19, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? AppTheme.primary : AppTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(active ? AppTheme.primarySoft : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.canvas)
            .navigationTitle("生词本")
        }
    }
}
