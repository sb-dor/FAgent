/// Tells Dart (lib/_core/glass/glass_setting.dart) what decides between glass and opaque panels and what Flutter does
/// not pass on: Reduce Transparency, and whether the graphics chip is too weak. See docs/rules/liquid-glass.md.
final class GlassConditions: NSObject, FlutterStreamHandler {
  private var observer: NSObjectProtocol?

  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterEventChannel(name: "app/glass", binaryMessenger: messenger)
      .setStreamHandler(GlassConditions())
  }

  private static let isWeak: Bool = {
    #if targetEnvironment(simulator)
      // It always claims to be an old chip, and draws with the graphics of the Mac.
      return false
    #else
      return !(MTLCreateSystemDefaultDevice()?.supportsFamily(.apple5) ?? false)
    #endif
  }()

  func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    let tell = {
      events([
        "reducesTransparency": UIAccessibility.isReduceTransparencyEnabled,
        "isWeak": Self.isWeak,
      ])
    }
    tell()
    observer = NotificationCenter.default.addObserver(
      forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil, queue: .main
    ) { _ in tell() }
    return nil
  }

  func onCancel(withArguments _: Any?) -> FlutterError? {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    return nil
  }
}
