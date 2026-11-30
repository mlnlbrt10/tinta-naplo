import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var dynamicIconChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TintaDynamicIconPlugin") {
      let channel = FlutterMethodChannel(
        name: "hu.mlnlbrt.tintanaplo/dynamic_icon",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handleDynamicIconCall(call, result: result)
      }
      self.dynamicIconChannel = channel
    }
  }

  private func handleDynamicIconCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getAppIcon":
      DispatchQueue.main.async {
        let current = UIApplication.shared.alternateIconName ?? "default"
        result(current)
      }
    case "setAppIcon":
      let args = call.arguments as? [String: Any]
      let rawName = (args?["iconName"] as? String ?? "default").trimmingCharacters(in: .whitespacesAndNewlines)
      let targetIconName: String?
      switch rawName {
      case "icon_christmas", "christmas":
        targetIconName = "icon_christmas"
      case "icon_christmas_oled", "christmas_oled":
        targetIconName = "icon_christmas_oled"
      case "icon_christmas_cookies_oled", "christmas_cookies_oled":
        targetIconName = "icon_christmas_cookies_oled"
      case "icon_christmas_cookies_red", "christmas_cookies_red":
        targetIconName = "icon_christmas_cookies_red"
      case "icon_christmas_lights", "christmas_lights":
        targetIconName = "icon_christmas_lights"
      default:
        targetIconName = nil
      }
      DispatchQueue.main.async {
        guard UIApplication.shared.supportsAlternateIcons else {
          result(nil)
          return
        }
        if UIApplication.shared.alternateIconName == targetIconName {
          result(targetIconName ?? "default")
          return
        }
        UIApplication.shared.setAlternateIconName(targetIconName) { error in
          if let error = error {
            result(
              FlutterError(
                code: "ICON_SWITCH_FAILED",
                message: error.localizedDescription,
                details: nil
              )
            )
          } else {
            result(targetIconName ?? "default")
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
