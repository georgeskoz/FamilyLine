import Flutter
import UIKit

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
    CallKitManager.shared.start()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
