import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // An incoming call launches the app in the background, where iOS creates
    // no scene and so no storyboard. Registering here starts Flutter anyway,
    // so a call answered from the lock screen can connect. The storyboard's
    // FlutterViewController adopts this same engine when the app is opened.
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "FamilyLineCallKit") {
      CallKitManager.shared.attach(messenger: registrar.messenger())
    }
    if let registrar = registrar(forPlugin: "FamilyLineLanguage") {
      let channel = FlutterMethodChannel(
        name: "familyline/language", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "get":
          // iOS already started the app in the chosen language.
          result(nil)
        case "set":
          // The same setting as the app's language in the Settings app. iOS
          // uses it for its own questions from the next start.
          UserDefaults.standard.set([call.arguments as? String ?? "en"], forKey: "AppleLanguages")
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    CallKitManager.shared.start()
    // Without this, iOS shows and sounds no notification while the app is open.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if CallKitManager.shared.isReplyOffer(notification) {
      completionHandler([.banner, .list])
    } else {
      super.userNotificationCenter(
        center, willPresent: notification, withCompletionHandler: completionHandler)
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if CallKitManager.shared.isReplyOffer(response.notification) {
      CallKitManager.shared.handleReply(response)
      completionHandler()
    } else {
      super.userNotificationCenter(
        center, didReceive: response, withCompletionHandler: completionHandler)
    }
  }
}
