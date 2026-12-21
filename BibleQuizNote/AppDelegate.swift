import UIKit
import UserNotifications

/// 앱 위임 — 푸시(APNs 토큰·알림 누름)와 결제 거래 감시를 시작한다. 탭 구조 쪽에서 `@UIApplicationDelegateAdaptor(AppDelegate.self)` 로 붙인다.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in
            // 끝내지 못한 거래·갱신·다른 기기 구매를 서버로 — 앱이 닫혀 놓친 결제를 줍는다
            StoreTransactions.startListening()
            // 켜 둔 기기는 토큰을 다시 등록, 권한을 끈 기기는 서버에서 지운다
            await PushRefresh.onLaunch()
            // 알림 기본 켜짐(2026-12-08)의 첫 질문은 앱을 켜자마자 하지 않는다(2026-12-21 사용자 결정) —
            // 처음 맞히고 다른 창이 모두 닫힌 뒤 홈이 PushFirstRun.onLaunch() 를 부른다(FirstRun.swift)
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in PushRegistration.shared.didRegister(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in PushRegistration.shared.didFail() }
    }

    /// 앱을 보고 있을 때 온 알림도 배너로 보인다.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// 알림을 누르면 그 경로를 화면에 알린다 — 화면을 지우지 않고 해당 경로만 연다(안드로이드 F1-55 결함을 되풀이하지 않는다).
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let url = PushPath.url(from: response.notification.request.content.userInfo)
        Task { @MainActor in
            PushRouter.shared.open(url: url)
            completionHandler()
        }
    }
}
