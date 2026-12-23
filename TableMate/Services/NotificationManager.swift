import Foundation
import UserNotifications
import Combine
import UIKit

@MainActor
public final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    public static let shared = NotificationManager()

    @Published public var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published public var pendingCheckInIdToOpen: UUID?
    @Published public var pendingCheckInNumberToOpen: Int?
    @Published public var pendingBreakCheckInToOpen: Bool = false
    @Published public var showSettingsPrompt: Bool = false

    nonisolated public static let checkInActionIdentifier = "TABLE_MATE_CHECK_IN_ACTION"
    nonisolated public static let checkInCategoryIdentifier = "TABLE_MATE_CHECK_IN_CATEGORY"
    nonisolated public static let notificationSessionIdKey = "sessionId"
    nonisolated public static let notificationCheckInNumberKey = "checkInNumber"
    nonisolated public static let notificationCheckInIdKey = "checkInId"
    nonisolated public static let notificationIsBreakReminderKey = "isBreakReminder"

    override private init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        Task {
            await updateAuthorizationStatus()
        }
        setupNotificationCategories()
    }

    public func updateAuthorizationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        self.authorizationStatus = settings.authorizationStatus
    }

    public func requestAuthorization() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await updateAuthorizationStatus()
            return granted
        } catch {
            print("Failed to request notification permission: \(error)")
            await updateAuthorizationStatus()
            return false
        }
    }

    private func setupNotificationCategories() {
        let openAction = UNNotificationAction(
            identifier: Self.checkInActionIdentifier,
            title: "Log Hands Now",
            options: [.foreground]
        )
        let category = UNNotificationCategory(
            identifier: Self.checkInCategoryIdentifier,
            actions: [openAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// Schedule all session check-in notifications up front at start of session.
    /// No background timers are used. iOS handles firing notifications independently.
    public func scheduleSessionCheckIns(session: Session) {
        // First cancel any old notifications to avoid conflict
        cancelAllSessionNotifications()

        guard session.checkInIntervalMinutes > 0 else { return }

        let totalCheckIns = session.totalCheckInsPlanned
        guard totalCheckIns > 0 else { return }
        // iOS limits pending notifications to 64. A 6h session at 20m = 18 notifications.
        let clampedCount = min(totalCheckIns, 60)
        let intervalSeconds = TimeInterval(session.checkInIntervalMinutes * 60)
        let startDate = session.createdAt

        for i in 1...clampedCount {
            let fireDate = startDate.addingTimeInterval(Double(i) * intervalSeconds)
            guard fireDate > Date() else { continue }

            let content = UNMutableNotificationContent()
            content.title = "Table Mate Check-in #\(i)"
            content.body = "How are you feeling? Tap to log your mood & hands for \(session.venue) \(session.game)."
            content.sound = UNNotificationSound.default
            content.interruptionLevel = .timeSensitive
            content.categoryIdentifier = Self.checkInCategoryIdentifier
            content.userInfo = [
                Self.notificationSessionIdKey: session.id.uuidString,
                Self.notificationCheckInNumberKey: i
            ]

            let triggerInterval = fireDate.timeIntervalSince(Date())
            guard triggerInterval > 0 else { continue }

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: triggerInterval, repeats: false)
            let request = UNNotificationRequest(
                identifier: "table_mate_checkin_\(session.id.uuidString)_\(i)",
                content: content,
                trigger: trigger
            )

            UNUserNotificationCenter.current().add(request) { error in
                if let error = error {
                    print("Error scheduling notification #\(i): \(error)")
                }
            }
        }
    }

    /// On Pause: Cancel remaining scheduled prompts
    public func pauseSession() {
        cancelAllSessionNotifications()
    }

    /// Schedule a one-shot check-in notification when a timed break expires (asks before restarting clock)
    public func scheduleBreakCheckIn(session: Session, durationMinutes: Int) {
        cancelAllSessionNotifications()
        let clampedMinutes = max(1, min(durationMinutes, 240))
        let delaySeconds = TimeInterval(clampedMinutes * 60)

        let content = UNMutableNotificationContent()
        content.title = "Break Over? Restart Session Clock"
        content.body = "Your \(clampedMinutes)-minute break at \(session.venue) is up. Tap to check in before restarting the clock."
        content.sound = UNNotificationSound.default
        content.interruptionLevel = .timeSensitive
        content.userInfo = [
            Self.notificationSessionIdKey: session.id.uuidString,
            Self.notificationIsBreakReminderKey: true
        ]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delaySeconds, repeats: false)
        let request = UNNotificationRequest(
            identifier: "table_mate_break_reminder_\(session.id.uuidString)",
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("Error scheduling break reminder notification: \(error)")
            }
        }
    }

    /// On Resume: Reschedule remaining prompts restarting the clock from now
    public func resumeSession(session: Session, completedCheckInsCount: Int) {
        cancelAllSessionNotifications()

        guard session.checkInIntervalMinutes > 0 else { return }

        let totalCheckIns = session.totalCheckInsPlanned
        let remaining = max(0, totalCheckIns - completedCheckInsCount)
        guard remaining > 0 else { return }

        let clampedCount = min(remaining, 60)
        let intervalSeconds = TimeInterval(session.checkInIntervalMinutes * 60)

        for offset in 1...clampedCount {
            let checkInNumber = completedCheckInsCount + offset
            let fireDelay = Double(offset) * intervalSeconds

            let content = UNMutableNotificationContent()
            content.title = "Table Mate Check-in #\(checkInNumber)"
            content.body = "Break over! How are you feeling? Tap to check in for \(session.venue) \(session.game)."
            content.sound = UNNotificationSound.default
            content.interruptionLevel = .timeSensitive
            content.categoryIdentifier = Self.checkInCategoryIdentifier
            content.userInfo = [
                Self.notificationSessionIdKey: session.id.uuidString,
                Self.notificationCheckInNumberKey: checkInNumber
            ]

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: fireDelay, repeats: false)
            let request = UNNotificationRequest(
                identifier: "table_mate_checkin_\(session.id.uuidString)_\(checkInNumber)",
                content: content,
                trigger: trigger
            )

            UNUserNotificationCenter.current().add(request) { error in
                if let error = error {
                    print("Error scheduling resumed notification #\(checkInNumber): \(error)")
                }
            }
        }
    }

    /// On End Session: Cancel all remaining prompts
    public func endSession() {
        cancelAllSessionNotifications()
    }

    public func cancelAllSessionNotifications() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    // MARK: - UNUserNotificationCenterDelegate

    // Present notification while app is in foreground AND trigger in-app check-in prompt
    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        let isBreakReminder = userInfo[Self.notificationIsBreakReminderKey] as? Bool ?? false
        let checkInNum = userInfo[Self.notificationCheckInNumberKey] as? Int
        let sessionIdStr = userInfo[Self.notificationSessionIdKey] as? String
        let sessionId = sessionIdStr.flatMap { UUID(uuidString: $0) }

        if isBreakReminder {
            DispatchQueue.main.async {
                self.pendingBreakCheckInToOpen = true
            }
        } else if let checkInNum = checkInNum {
            DispatchQueue.main.async {
                self.pendingCheckInNumberToOpen = checkInNum
                self.pendingCheckInIdToOpen = sessionId
            }
        }
        completionHandler([.banner, .sound, .badge])
    }

    // Handle user tap on notification (from banner, lock screen, or notification center)
    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let isBreakReminder = userInfo[Self.notificationIsBreakReminderKey] as? Bool ?? false
        let checkInNum = userInfo[Self.notificationCheckInNumberKey] as? Int
        let sessionIdStr = userInfo[Self.notificationSessionIdKey] as? String
        let sessionId = sessionIdStr.flatMap { UUID(uuidString: $0) }

        DispatchQueue.main.async {
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
            if isBreakReminder {
                self.pendingBreakCheckInToOpen = true
            } else {
                self.pendingCheckInNumberToOpen = checkInNum
                self.pendingCheckInIdToOpen = sessionId
            }
            completionHandler()
        }
    }
}
