import SwiftUI
import SwiftData
import UserNotifications

@main
struct TableMateApp: App {
    @StateObject private var notificationManager = NotificationManager.shared

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Session.self,
            CheckIn.self,
            Hand.self,
        ])
        let modelConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false
        )

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .preferredColorScheme(.dark)
                .environmentObject(notificationManager)
        }
        .modelContainer(sharedModelContainer)
    }
}
