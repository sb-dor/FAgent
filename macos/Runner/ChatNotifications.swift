import Cocoa
import FlutterMacOS
import UserNotifications

/// Notifications about chats (`lib/_core/notifications/`).
///
/// `show {id, title, body, sound}` on the `flutter_code_agent/notifications` method channel shows
/// one for the chat `id`, in the place of the chat's previous one. macOS asks the user for
/// permission at the first; when it refuses, the Dock icon bounces instead. `badge count` shows a
/// number on the Dock icon, nothing for 0. A click brings the
/// window to the front and sends the chat's id over `flutter_code_agent/notification_clicks`;
/// clicks from before Dart listens (the click started the app) wait for it.
final class ChatNotifications: NSObject, FlutterStreamHandler, UNUserNotificationCenterDelegate {
  private static let chatKey = "chat"

  private let center = UNUserNotificationCenter.current()
  private weak var window: NSWindow?
  private var sink: FlutterEventSink?
  private var waitingClicks: [Int] = []

  /// Opens the channels for the engine of [controller]. The caller keeps the result: the
  /// notification center holds its delegate weakly.
  static func install(on controller: FlutterViewController, window: NSWindow) -> ChatNotifications {
    let notifications = ChatNotifications(window: window)
    let messenger = controller.engine.binaryMessenger
    FlutterMethodChannel(name: "flutter_code_agent/notifications", binaryMessenger: messenger)
      .setMethodCallHandler { [weak notifications] call, result in
        if call.method == "badge" {
          let count = call.arguments as? Int ?? 0
          NSApp.dockTile.badgeLabel = count > 0 ? String(count) : nil
          result(nil)
          return
        }
        guard call.method == "show" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let arguments = call.arguments as? [String: Any],
          let id = arguments["id"] as? Int,
          let title = arguments["title"] as? String,
          let body = arguments["body"] as? String
        else {
          result(FlutterError(code: "arguments", message: "id, title and body needed", details: nil))
          return
        }
        notifications?.show(
          chat: id, title: title, body: body, sound: arguments["sound"] as? Bool ?? false)
        result(nil)
      }
    FlutterEventChannel(
      name: "flutter_code_agent/notification_clicks", binaryMessenger: messenger
    ).setStreamHandler(notifications)
    return notifications
  }

  private init(window: NSWindow) {
    self.window = window
    super.init()
    center.delegate = self
    NotificationCenter.default.addObserver(
      self, selector: #selector(appDidBecomeActive),
      name: NSApplication.didBecomeActiveNotification, object: nil)
  }

  private func show(chat: Int, title: String, body: String, sound: Bool) {
    center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
      guard let self = self, granted else {
        Self.bounce()
        return
      }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.userInfo = [Self.chatKey: chat]
      if sound { content.sound = .default }
      let request = UNNotificationRequest(
        identifier: "chat-\(chat)", content: content, trigger: nil)
      self.center.add(request) { error in
        if error != nil { Self.bounce() }
      }
    }
  }

  /// The Dock icon bounces once; nothing happens while the app is active.
  private static func bounce() {
    DispatchQueue.main.async { NSApp.requestUserAttention(.informationalRequest) }
  }

  /// The user is back: what the notifications said is on the screen.
  @objc private func appDidBecomeActive() {
    center.removeAllDeliveredNotifications()
  }

  // MARK: FlutterStreamHandler

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    waitingClicks.forEach { events($0) }
    waitingClicks.removeAll()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  // MARK: UNUserNotificationCenterDelegate

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let chat = response.notification.request.content.userInfo[Self.chatKey] as? Int
    let opened = response.actionIdentifier == UNNotificationDefaultActionIdentifier
    DispatchQueue.main.async {
      if opened, let chat = chat { self.open(chat: chat) }
      completionHandler()
    }
  }

  private func open(chat: Int) {
    NSApp.unhide(nil)
    window?.deminiaturize(nil)
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    if let sink = sink {
      sink(chat)
    } else {
      waitingClicks.append(chat)
    }
  }
}
