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
                    LibraryView().modelContainer(store)
                case .failure(let error):
                    ContentUnavailableView("课程库暂时无法打开", systemImage: "externaldrive.badge.exclamationmark", description: Text(error.localizedDescription))
                }
            }
        }
    }
}
