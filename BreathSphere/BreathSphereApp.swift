import SwiftUI
import AppsFlyerLib
import FirebaseCore
import FirebaseMessaging
import AppTrackingTransparency

struct AppKeys {
    static let devkey = "ypf7Wm7WeQ3f7igHgZ6Gvj"
    static let appId = "6754022289"
}

@main
struct BreathSphereApp: App {
    
    @UIApplicationDelegateAdaptor(ApplicationDelegate.self) var applicationDel
    
    var body: some Scene {
        WindowGroup {
            AppLaunchView()
        }
    }
}

class ApplicationDelegate: UIResponder, UIApplicationDelegate, AppsFlyerLibDelegate, MessagingDelegate, UNUserNotificationCenterDelegate {
    
    private var conversionData: [AnyHashable: Any] = [:]
    
    func onConversionDataSuccess(_ data: [AnyHashable: Any]) {
        conversionData = data
        NotificationCenter.default.post(name: Notification.Name("ConversionDataReceived"), object: nil, userInfo: ["conversionData": conversionData])
    }
    
    
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        FirebaseApp.configure()
        
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self
        application.registerForRemoteNotifications()
        
        AppsFlyerLib.shared().appsFlyerDevKey = AppKeys.devkey
        AppsFlyerLib.shared().appleAppID = AppKeys.appId
        AppsFlyerLib.shared().delegate = self
        AppsFlyerLib.shared().start()
        
        if let notifPayload = launchOptions?[.remoteNotification] as? [AnyHashable: Any] {
            processNotifPayload(notifPayload)
        }
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(activateTracking),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        
        return true
    }
    
    @objc private func activateTracking() {
        AppsFlyerLib.shared().start()
        if #available(iOS 14, *) {
            ATTrackingManager.requestTrackingAuthorization { _ in
            }
        }
    }
    
    func onConversionDataFail(_ error: Error) {
        NotificationCenter.default.post(name: Notification.Name("ConversionDataReceived"), object: nil, userInfo: ["conversionData": [:]])
    }
    
    
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    }
    
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        processNotifPayload(response.notification.request.content.userInfo)
        completionHandler()
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let payload = notification.request.content.userInfo
        processNotifPayload(payload)
        completionHandler([.banner, .sound])
    }
    
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        messaging.token { token, err in
            if let _ = err {
            }
            UserDefaults.standard.set(token, forKey: "fcm_token")
            UserDefaults.standard.set(token, forKey: "push_token")
        }
    }
    
    
    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable : Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        processNotifPayload(userInfo)
        completionHandler(.newData)
    }
    
}

extension ApplicationDelegate {
    
    
    private func processNotifPayload(_ payload: [AnyHashable: Any]) {
        var dataPath: String?
        if let link = payload["url"] as? String {
            dataPath = link
        } else if let info = payload["data"] as? [String: Any], let link = info["url"] as? String {
            dataPath = link
        }
        
        if let dataPath = dataPath {
            UserDefaults.standard.set(dataPath, forKey: "temp_url")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                NotificationCenter.default.post(name: NSNotification.Name("LoadTempURL"), object: nil, userInfo: ["tempUrl": dataPath])
            }
        }
    }
    
    private func setUpAll() {
        var b = ""
        var a = 0
        for i in 0..<10 {
            a += i * Int.random(in: 1..<3)
            if a == 15 {
                b = "dsad"
            }
        }
        if b == "asap" {
            a *= Int.random(in: 1..<10)
        }
    }
    
}
