import AVFoundation
import CallKit
import Flutter
import PushKit
import UIKit
import UserNotifications
import WebRTC

/// Rings the iPhone for incoming calls, whether or not the app is open.
///
/// iOS shuts down an app that receives a VoIP push and does not report a call
/// straight away, so reporting happens here and never waits for Dart. Dart
/// connects the call and is told what the person did through `callkit`
/// events, which are kept until it is listening.
final class CallKitManager: NSObject {
  static let shared = CallKitManager()

  private struct Call {
    let uuid: UUID
    let video: Bool
    var answered = false
  }

  /// Slightly longer than the caller's 45 second ring, which normally ends it.
  private static let ringSeconds: TimeInterval = 50

  private let provider: CXProvider
  private let registry = PKPushRegistry(queue: .main)
  private var channel: FlutterMethodChannel?
  private var dartReady = false
  private var pendingEvents: [[String: Any]] = []
  private var calls: [String: Call] = [:]
  /// Calls already dealt with, so a late push cannot ring for them again.
  private var finished: Set<String> = []

  private override init() {
    let config = CXProviderConfiguration()
    config.supportsVideo = true
    config.maximumCallGroups = 1
    config.maximumCallsPerCallGroup = 1
    config.supportedHandleTypes = [.generic]
    config.includesCallsInRecents = false
    provider = CXProvider(configuration: config)
    super.init()
    provider.setDelegate(self, queue: nil)
  }

  func start() {
    registry.delegate = self
    registry.desiredPushTypes = [.voIP]
  }

  // MARK: - Dart

  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "familyline/callkit", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "ready":
      dartReady = true
      let events = pendingEvents
      pendingEvents = []
      result(["events": events, "token": tokenInfo() as Any? ?? NSNull()])
    case "report":
      guard let callId = args["callId"] as? String else {
        result(FlutterError(code: "bad-args", message: "callId is required", details: nil))
        return
      }
      if finished.contains(callId) {
        result("finished")
      } else if calls[callId] != nil {
        result("ringing")
      } else {
        ring(
          callId: callId,
          callerName: args["callerName"] as? String,
          video: args["video"] as? Bool ?? false,
          startedAtMs: args["startedAt"] as? Double
        ) { error in
          guard let error else {
            result("ringing")
            return
          }
          switch (error as? CXErrorCodeIncomingCallError)?.code {
          case .filteredByDoNotDisturb, .filteredByBlockList:
            result("silenced")
          default:
            result(FlutterError(code: "callkit", message: error.localizedDescription, details: nil))
          }
        }
      }
    case "end":
      if let callId = args["callId"] as? String {
        finish(callId, reason: args["failed"] as? Bool == true ? .failed : .remoteEnded)
      }
      result(nil)
    case "offerReply":
      offerReply(args)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func send(_ event: [String: Any]) {
    if dartReady, let channel {
      channel.invokeMethod("event", arguments: event)
    } else {
      pendingEvents.append(event)
    }
  }

  private func tokenInfo() -> [String: Any]? {
    guard let token = registry.pushToken(for: .voIP) else { return nil }
    return [
      "token": token.map { String(format: "%02x", $0) }.joined(),
      "environment": Bundle.main.object(forInfoDictionaryKey: "FLApsEnvironment") as? String
        ?? "production",
    ]
  }

  // MARK: - Calls

  /// Who is calling, in this phone's language.
  private func label(_ data: [AnyHashable: Any]) -> String? {
    // Only pushes for calls from outside the family have the name by itself.
    guard let outsider = data["outsiderName"] as? String else {
      return data["callerName"] as? String
    }
    let name = outsider.isEmpty
      ? NSLocalizedString("Someone", comment: "A caller with no name") : outsider
    return String(
      format: NSLocalizedString("%@ (not in your family)", comment: "A caller"), name)
  }

  private func ring(
    callId: String,
    callerName: String?,
    video: Bool,
    startedAtMs: Double?,
    completion: @escaping (Error?) -> Void
  ) {
    let uuid = UUID()
    calls[callId] = Call(uuid: uuid, video: video)

    provider.reportNewIncomingCall(with: uuid, update: update(callerName, video: video)) {
      [weak self] error in
      if error != nil { self?.calls[callId] = nil }
      completion(error)
    }

    let age = startedAtMs.map { Date().timeIntervalSince1970 - $0 / 1000 } ?? 0
    let remaining = min(max(Self.ringSeconds - age, 5), Self.ringSeconds)
    DispatchQueue.main.asyncAfter(deadline: .now() + remaining) { [weak self] in
      guard let self, let call = self.calls[callId], !call.answered else { return }
      self.finish(callId, reason: .unanswered)
      self.send(["type": "missed", "callId": callId])
    }
  }

  private func update(_ callerName: String?, video: Bool) -> CXCallUpdate {
    let name = callerName.flatMap { $0.isEmpty ? nil : $0 } ?? NSLocalizedString("Family member", comment: "A caller with no name")
    let update = CXCallUpdate()
    update.remoteHandle = CXHandle(type: .generic, value: name)
    update.localizedCallerName = name
    update.hasVideo = video
    update.supportsHolding = false
    update.supportsGrouping = false
    update.supportsUngrouping = false
    update.supportsDTMF = false
    return update
  }

  private func finish(_ callId: String, reason: CXCallEndedReason) {
    finished.insert(callId)
    guard let call = calls.removeValue(forKey: callId) else { return }
    provider.reportCall(with: call.uuid, endedAt: nil, reason: reason)
    releaseAudioIfIdle()
  }

  // MARK: - Quick replies

  private static let replyCategory = "quickReply"

  /// CallKit's screen can't have more buttons, so "Coming" and "Later" are in a
  /// notification that follows a declined call. Dart sends the words.
  private func offerReply(_ args: [String: Any]) {
    guard let callId = args["callId"] as? String else { return }
    let actions = ["coming", "later"].map { reply in
      UNNotificationAction(
        identifier: reply, title: args[reply] as? String ?? reply, options: [])
    }
    let center = UNUserNotificationCenter.current()
    center.setNotificationCategories([
      UNNotificationCategory(
        identifier: Self.replyCategory, actions: actions, intentIdentifiers: [], options: [])
    ])
    let content = UNMutableNotificationContent()
    content.title = args["title"] as? String ?? ""
    content.body = args["body"] as? String ?? ""
    content.categoryIdentifier = Self.replyCategory
    content.userInfo = ["callId": callId]
    center.add(
      UNNotificationRequest(identifier: "reply-\(callId)", content: content, trigger: nil))
  }

  func isReplyOffer(_ notification: UNNotification) -> Bool {
    notification.request.content.categoryIdentifier == Self.replyCategory
  }

  /// The buttons work without opening the app or unlocking the phone. Tapping
  /// the notification itself opens the app, which asks which one to send.
  func handleReply(_ response: UNNotificationResponse) {
    guard let callId = response.notification.request.content.userInfo["callId"] as? String
    else { return }
    switch response.actionIdentifier {
    case "coming", "later":
      stayAwake()
      send(["type": "reply", "callId": callId, "reply": response.actionIdentifier])
    case UNNotificationDefaultActionIdentifier:
      send(["type": "askReply", "callId": callId])
    default:
      break
    }
  }

  private func callId(for uuid: UUID) -> String? {
    calls.first { $0.value.uuid == uuid }?.key
  }

  /// Gives Dart time to reach the server when the app is in the background.
  private func stayAwake() {
    var task = UIBackgroundTaskIdentifier.invalid
    let finish = {
      guard task != .invalid else { return }
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
    task = UIApplication.shared.beginBackgroundTask(withName: "call", expirationHandler: finish)
    DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: finish)
  }

  // MARK: - Audio

  /// CallKit owns the audio session of a call it answered: WebRTC must not
  /// open the microphone until CallKit activates the session. Calls placed
  /// from inside the app do not use CallKit and keep WebRTC's own handling.
  private func handAudioToCallKit(video: Bool) {
    let rtc = RTCAudioSession.sharedInstance()
    rtc.useManualAudio = true
    rtc.isAudioEnabled = false
    do {
      try AVAudioSession.sharedInstance().setCategory(
        .playAndRecord,
        mode: video ? .videoChat : .voiceChat,
        options: [.allowBluetooth, .allowBluetoothA2DP])
    } catch {
      NSLog("[CallKit] audio category failed: \(error)")
    }
  }

  private func releaseAudioIfIdle() {
    guard !calls.values.contains(where: { $0.answered }) else { return }
    RTCAudioSession.sharedInstance().useManualAudio = false
  }
}

// MARK: - PushKit

extension CallKitManager: PKPushRegistryDelegate {
  func pushRegistry(
    _ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType
  ) {
    // Before Dart is ready, "ready" returns the token instead.
    guard dartReady, let info = tokenInfo() else { return }
    send(["type": "token"].merging(info) { current, _ in current })
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    let data = payload.dictionaryPayload
    let callId = data["callId"] as? String
    let callerName = label(data)
    let video = data["type"] as? String == "video"
    stayAwake()

    guard let callId, !finished.contains(callId) else {
      // iOS requires a call for every push, even one with nothing to answer.
      let uuid = UUID()
      provider.reportNewIncomingCall(with: uuid, update: update(callerName, video: video)) {
        [weak self] _ in
        self?.provider.reportCall(with: uuid, endedAt: nil, reason: .remoteEnded)
        completion()
      }
      return
    }

    if let known = calls[callId] {
      // Already ringing because the open app saw the call first. Reporting the
      // same UUID satisfies iOS without ringing twice.
      provider.reportNewIncomingCall(
        with: known.uuid, update: update(callerName, video: video)
      ) { _ in completion() }
      return
    }

    ring(
      callId: callId,
      callerName: callerName,
      video: video,
      startedAtMs: (data["startedAt"] as? NSNumber)?.doubleValue
    ) { _ in completion() }
    send(["type": "incoming", "callId": callId])
  }
}

// MARK: - CallKit

extension CallKitManager: CXProviderDelegate {
  func providerDidReset(_ provider: CXProvider) {
    for callId in calls.keys {
      finished.insert(callId)
      send(["type": "end", "callId": callId])
    }
    calls = [:]
    releaseAudioIfIdle()
  }

  func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
    guard let callId = callId(for: action.callUUID), let call = calls[callId] else {
      action.fail()
      return
    }
    calls[callId]?.answered = true
    stayAwake()
    handAudioToCallKit(video: call.video)
    send(["type": "answer", "callId": callId])
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    if let callId = callId(for: action.callUUID) {
      stayAwake()
      finished.insert(callId)
      calls[callId] = nil
      send(["type": "end", "callId": callId])
      releaseAudioIfIdle()
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
    if let callId = callId(for: action.callUUID) {
      send(["type": "mute", "callId": callId, "muted": action.isMuted])
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
    let rtc = RTCAudioSession.sharedInstance()
    rtc.audioSessionDidActivate(audioSession)
    rtc.isAudioEnabled = true
  }

  func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
    let rtc = RTCAudioSession.sharedInstance()
    rtc.audioSessionDidDeactivate(audioSession)
    rtc.isAudioEnabled = false
  }
}
