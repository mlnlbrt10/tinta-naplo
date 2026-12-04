import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var dynamicIconChannel: FlutterMethodChannel?
  private var notificationsChannel: FlutterMethodChannel?
  private var pendingNotificationPayload: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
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

    if let glassRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "TintaNativeLiquidGlassPlugin") {
      let messenger = glassRegistrar.messenger()
      glassRegistrar.register(
        NativeLiquidGlassViewFactory(messenger: messenger),
        withId: "tinta/native_liquid_glass"
      )
      glassRegistrar.register(
        NativeIosGlassTabBarFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_tab_bar"
      )
      glassRegistrar.register(
        NativeIosGlassSegmentedBarFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_segmented_bar"
      )
      glassRegistrar.register(
        NativeIosGlassButtonFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_button"
      )
      glassRegistrar.register(
        NativeIosGlassSwitchFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_switch"
      )
      glassRegistrar.register(
        NativeIosGlassSliderFactory(messenger: messenger),
        withId: "tinta/native_ios_glass_slider"
      )
    }

    if let notifRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "TintaNotificationsPlugin") {
      let channel = FlutterMethodChannel(
        name: "hu.mlnlbrt.tintanaplo/notifications",
        binaryMessenger: notifRegistrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        self?.handleNotificationsCall(call, result: result)
      }
      self.notificationsChannel = channel
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .list, .sound, .badge])
    } else {
      completionHandler([.alert, .sound, .badge])
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let userInfo = response.notification.request.content.userInfo
    if let payload = (userInfo["payloadJson"] as? String) ?? (userInfo["payload"] as? String),
       !payload.isEmpty {
      pendingNotificationPayload = payload
      DispatchQueue.main.async { [weak self] in
        self?.notificationsChannel?.invokeMethod("onNotificationTapped", arguments: payload)
      }
    }
    completionHandler()
  }

  private func handleNotificationsCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "hasNotificationPermissions", "hasPermissions":
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        let granted: Bool
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
          granted = true
        default:
          granted = false
        }
        DispatchQueue.main.async {
          result(granted)
        }
      }

    case "requestNotificationPermissions", "requestPermissions":
      UNUserNotificationCenter.current().requestAuthorization(
        options: [.alert, .badge, .sound]
      ) { granted, _ in
        DispatchQueue.main.async {
          result(granted)
        }
      }

    case "showNotification":
      guard let args = call.arguments as? [String: Any] else {
        result(false)
        return
      }
      let title = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Tinta Napló"
      let body = (args["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let payload = (args["payloadJson"] as? String) ?? (args["payload"] as? String)
      let rawId = (args["notificationId"] as? NSNumber) ?? (args["id"] as? NSNumber)
      let identifier = rawId != nil
          ? "tinta_notif_\(rawId!.intValue)"
          : "tinta_notif_\(UUID().uuidString)"

      let content = UNMutableNotificationContent()
      content.title = title.isEmpty ? "Tinta Napló" : title
      content.body = body
      content.sound = .default
      if let payload = payload, !payload.isEmpty {
        content.userInfo = ["payloadJson": payload]
      }

      let request = UNNotificationRequest(
        identifier: identifier,
        content: content,
        trigger: nil
      )
      UNUserNotificationCenter.current().add(request) { error in
        DispatchQueue.main.async {
          if let error = error {
            result(
              FlutterError(
                code: "IOS_NOTIFICATION_FAILED",
                message: error.localizedDescription,
                details: nil
              )
            )
          } else {
            result(true)
          }
        }
      }

    case "consumePendingNotificationPayload", "consumePendingPayload":
      let payload = pendingNotificationPayload
      pendingNotificationPayload = nil
      result(payload)

    case "configureBackgroundSync", "syncBackgroundSchedule":
      result(true)

    default:
      result(FlutterMethodNotImplemented)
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
      case "icon_christmas_cookies_oled", "christmas_cookies_oled", "icon_christmas_oled", "christmas_oled":
        targetIconName = "icon_christmas_cookies_oled"
      case "icon_christmas_cookies_red", "christmas_cookies_red", "icon_christmas", "christmas":
        targetIconName = "icon_christmas_cookies_red"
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
